import Foundation
import Network

enum ExitState: String, Codable {
    case us, foreign, offline, unknown

    var unsafe: Bool { self == .foreign || self == .offline }
    var title: String {
        switch self {
        case .us: return "US exit"
        case .foreign: return "Non-US exit"
        case .offline: return "Offline"
        case .unknown: return "Location unknown"
        }
    }
    var symbol: String {
        switch self {
        case .us: return "checkmark.circle.fill"
        case .foreign: return "exclamationmark.triangle.fill"
        case .offline: return "wifi.slash"
        case .unknown: return "questionmark.circle"
        }
    }
}

struct IPPureDetails: Codable, Equatable {
    let city: String?
    let riskScore: Int?
    let isResidential: Bool?
    let isBroadcast: Bool?
    var isDataCenter: Bool? = nil
    let checkedAt: Date

    var networkType: String? {
        if isDataCenter == true { return "Data center" }
        return isResidential.map { $0 ? "Residential" : "Non-residential" }
    }
}

struct Reading: Equatable, Codable {
    let state: ExitState
    var ip = ""
    var country = ""
    var source = ""
    var date = Date()
    var details: IPPureDetails?
    var clash: ClashStatus?
    var clashValidUntil: Date?

    static func located(ip: String?, country: String?, source: String) -> Self? {
        guard let ip, IPv4Address(ip) != nil || IPv6Address(ip) != nil,
              let code = country?.uppercased(), Locale.Region.isoRegions.contains(Locale.Region(code))
        else { return nil }
        return Reading(state: code == "US" ? .us : .foreign, ip: ip, country: code, source: source)
    }
}

/// Keep at most one IPPure observation, and retain its original sampling time.
struct IPPureDetailsCache {
    private static let key = "lastIPPureDetails"
    static let lifetime: TimeInterval = 24 * 3600
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func remember(_ sample: Reading) {
        if sample.details != nil, let encoded = try? JSONEncoder().encode(sample) {
            defaults.set(encoded, forKey: Self.key)
        }
    }

    func applying(to sample: Reading, at now: Date) -> Reading {
        if sample.source == "IPPure" {
            if sample.details == nil { defaults.removeObject(forKey: Self.key) }
            else { remember(sample) }
            return sample
        }
        guard !sample.ip.isEmpty,
              let data = defaults.data(forKey: Self.key),
              let cached = try? JSONDecoder().decode(Reading.self, from: data),
              let details = cached.details else { return sample }
        let age = now.timeIntervalSince(details.checkedAt)
        guard (0..<Self.lifetime).contains(age), cached.country == sample.country,
              Self.sameAddress(cached.ip, sample.ip) else {
            defaults.removeObject(forKey: Self.key)
            return sample
        }
        var result = sample
        result.details = details
        return result
    }

    private static func sameAddress(_ lhs: String, _ rhs: String) -> Bool {
        if let a = IPv4Address(lhs), let b = IPv4Address(rhs) { return a.rawValue == b.rawValue }
        if let a = IPv6Address(lhs), let b = IPv6Address(rhs) { return a.rawValue == b.rawValue }
        return false
    }
}

enum ProbeReply {
    case http(Int, Data, retryAfter: String? = nil), unavailable
}

/// Manual reads run in addition to scheduled reads; only a scheduled routine
/// sample advances the automatic clock. Keep each tap while a probe is in flight.
struct PollRequests {
    enum Kind { case scheduled, manual, widget }
    private var pending: [Kind] = []
    private(set) var lastRoutine: Date?

    mutating func enqueue(widget: Bool) { pending.append(widget ? .widget : .manual) }
    mutating func take(scheduledDue: Bool) -> Kind? {
        if !pending.isEmpty { return pending.removeFirst() }
        return scheduledDue ? .scheduled : nil
    }
    mutating func retry(_ kind: Kind) {
        if kind != .scheduled { pending.insert(kind, at: 0) }
    }
    mutating func finish(_ kind: Kind, routine: Bool, at date: Date) {
        if kind == .scheduled && routine { lastRoutine = date }
    }
}

/// Only the menu-bar monitor can reserve an IPPure request. Store the attempt before
/// starting I/O so path changes, failed requests and a relaunch all respect the interval.
struct PollSchedule {
    static let defaultMinutes = 60
    static let supportedMinutes = 1...1440
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var minutes: Int {
        get { Self.clamped(defaults.object(forKey: "pollMinutes") as? Int ?? Self.defaultMinutes) }
        nonmutating set { defaults.set(Self.clamped(newValue), forKey: "pollMinutes") }
    }
    private static func clamped(_ minutes: Int) -> Int {
        min(supportedMinutes.upperBound, max(supportedMinutes.lowerBound, minutes))
    }
    private var interval: TimeInterval { TimeInterval(minutes * 60) }
    var retryAfter: Date? { defaults.object(forKey: "ippureRetryAfter") as? Date }
    private var cooldown: Date { retryAfter ?? .distantPast }
    private var primaryDue: Date {
        let last = defaults.object(forKey: "lastIPPureAttempt") as? Date ?? .distantPast
        return max(last.addingTimeInterval(interval), cooldown)
    }

    func usesPrimary(for request: PollRequests.Kind, routine: Bool, at now: Date) -> Bool {
        switch request {
        case .scheduled: return routine && reservePrimary(at: now)
        case .manual, .widget: return now >= cooldown
        }
    }

    func reservePrimary(at now: Date) -> Bool {
        guard now >= primaryDue else { return false }
        defaults.set(now, forKey: "lastIPPureAttempt")
        return true
    }

    func rateLimited(until: Date?, at now: Date) {
        // A missing or expired Retry-After uses a one-hour cooldown, even if the
        // user subsequently chooses a shorter interval.
        let end = until.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(3600)
        defaults.set(end, forKey: "ippureRetryAfter")
    }

    func routineDelay(after sample: Date, at now: Date, networkAvailable: Bool) -> TimeInterval {
        let regular = sample.addingTimeInterval(interval)
        let due = networkAvailable ? min(primaryDue, regular) : regular
        return max(0, due.timeIntervalSince(now))
    }
}

struct EgressProbe {
    typealias Fetch = (URL) async -> ProbeReply
    let fetch: Fetch
    static let primary = URL(string: "https://my.ippure.com/v1/info")!
    static let backup = URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!
    static let control = URL(string: "https://www.apple.com/library/test/success.html")!

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 4
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config)
    }()

    init(fetch: @escaping Fetch = EgressProbe.request) { self.fetch = fetch }

    static func request(_ url: URL) async -> ProbeReply {
        do {
            var request = URLRequest(url: url)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { return .unavailable }
            guard response.url?.host == url.host else { return .http(302, Data()) }
            return .http(response.statusCode, data, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
        } catch { return .unavailable }
    }

    static func retryDate(_ header: String?, at now: Date) -> Date? {
        guard let value = header?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        if value.utf8.allSatisfy({ (48...57).contains($0) }), let seconds = Double(value), seconds.isFinite {
            return min(now.addingTimeInterval(seconds), .distantFuture)
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss zzz"
        return format.date(from: value)
    }

    func check(usingPrimary: Bool, onRateLimit: (Date?) async -> Void = { _ in }) async -> Reading {
        let first: ProbeReply = usingPrimary ? await fetch(Self.primary) : .unavailable
        if case let .http(429, _, header) = first {
            await onRateLimit(Self.retryDate(header, at: .now))
        }
        if case let .http(200, data, _) = first,
           let body = try? JSONDecoder().decode(IPInfo.self, from: data),
           var reading = Reading.located(ip: body.ip, country: body.countryCode, source: "IPPure") {
            reading.details = body.details(at: reading.date)
            return reading
        }
        let second = await fetch(Self.backup)
        if case let .http(200, data, _) = second, let trace = String(data: data, encoding: .utf8) {
            var fields: [Substring: String] = [:]
            for line in trace.split(whereSeparator: \.isNewline) {
                let pair = line.split(separator: "=", maxSplits: 1)
                if pair.count == 2 { fields[pair[0]] = String(pair[1]) }
            }
            if let reading = Reading.located(ip: fields["ip"], country: fields["loc"], source: "Cloudflare") {
                return reading
            }
        }
        // An HTTP error, rate limit, or bad payload still proves an endpoint responded.
        if case .unavailable = first, case .unavailable = second, case .unavailable = await fetch(Self.control) {
            return Reading(state: .offline, source: usingPrimary ? "All three HTTPS checks failed" : "Cloudflare and Apple are unreachable")
        }
        return Reading(state: .unknown, source: "The IP checks returned no usable location")
    }

    private struct IPInfo: Decodable {
        let ip: String
        let countryCode: String
        let city: String?
        let isResidential: Bool?
        let isBroadcast: Bool?
        let isDataCenter: Bool?
        let fraudScore: Int?

        private enum CodingKeys: String, CodingKey { case ip, countryCode, city, isResidential, isBroadcast, isDataCenter, fraudScore }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            ip = try fields.decode(String.self, forKey: .ip)
            countryCode = try fields.decode(String.self, forKey: .countryCode)
            // A malformed optional profile field must not discard a usable exit.
            let name = try? fields.decode(String.self, forKey: .city).trimmingCharacters(in: .whitespacesAndNewlines)
            city = name.flatMap { $0.isEmpty ? nil : $0 }
            isResidential = try? fields.decode(Bool.self, forKey: .isResidential)
            isBroadcast = try? fields.decode(Bool.self, forKey: .isBroadcast)
            isDataCenter = try? fields.decode(Bool.self, forKey: .isDataCenter)
            let score = try? fields.decode(Int.self, forKey: .fraudScore)
            // IPPure documents its risk score for IPv4; IPv6 may carry a placeholder.
            fraudScore = IPv4Address(ip) == nil ? nil : score.flatMap { $0 >= 0 ? $0 : nil }
        }

        func details(at date: Date) -> IPPureDetails? {
            guard city != nil || fraudScore != nil || isResidential != nil || isBroadcast != nil || isDataCenter != nil else { return nil }
            return IPPureDetails(city: city, riskScore: fraudScore, isResidential: isResidential,
                                 isBroadcast: isBroadcast, isDataCenter: isDataCenter, checkedAt: date)
        }
    }
}
