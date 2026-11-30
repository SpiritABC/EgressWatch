import Foundation
import Network

enum ExitState: Equatable {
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

struct Reading: Equatable {
    let state: ExitState
    var ip = ""
    var country = ""
    var source = ""
    var date = Date()

    static func located(ip: String?, country: String?, source: String) -> Self? {
        guard let ip, IPv4Address(ip) != nil || IPv6Address(ip) != nil,
              let code = country?.uppercased(), Locale.Region.isoRegions.contains(Locale.Region(code))
        else { return nil }
        return Reading(state: code == "US" ? .us : .foreign, ip: ip, country: code, source: source)
    }
}

enum ProbeReply {
    case http(Int, Data), unavailable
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
            return .http(response.statusCode, data)
        } catch { return .unavailable }
    }

    func check() async -> Reading {
        let first = await fetch(Self.primary)
        if case let .http(200, data) = first,
           let body = try? JSONDecoder().decode(IPInfo.self, from: data),
           let reading = Reading.located(ip: body.ip, country: body.countryCode, source: "IPPure") {
            return reading
        }
        let second = await fetch(Self.backup)
        if case let .http(200, data) = second, let trace = String(data: data, encoding: .utf8) {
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
            return Reading(state: .offline, source: "All three HTTPS checks failed")
        }
        return Reading(state: .unknown, source: "The IP checks returned no usable location")
    }

    private struct IPInfo: Decodable {
        let ip: String
        let countryCode: String
    }
}
