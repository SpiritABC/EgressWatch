import Foundation
import SwiftUI

extension Notification.Name {
    static let egressWatchShowUpdates = Notification.Name("EgressWatch.showUpdates")
}

struct ReleaseVersion: Comparable {
    private let components: [Int]

    init?(_ tag: String) {
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? tag.dropFirst() : tag[...]
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var parsed = [Int]()
        for part in parts {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int(part) else { return nil }
            parsed.append(value)
        }
        components = parsed + Array(repeating: 0, count: 3 - parsed.count)
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

struct PublicRelease: Decodable {
    static let releasesPage = URL(string: "https://github.com/SpiritABC/EgressWatch/releases")!
    private static let archive = "EgressWatch-arm64.zip"

    struct Asset: Decodable { let name: String; let state: String }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var release: ReleaseInfo? {
        guard !draft, !prerelease, ReleaseVersion(tag_name) != nil else { return nil }
        return ReleaseInfo(tag: tag_name, hasArchive: assets.contains { $0.name == Self.archive && $0.state == "uploaded" })
    }

    struct ReleaseInfo: Codable, Equatable {
        let tag: String
        let hasArchive: Bool

        var versionLabel: String { String(tag.drop(while: { $0 == "v" || $0 == "V" })) }
        var page: URL { releasesPage.appendingPathComponent("tag").appendingPathComponent(tag) }
        var download: URL? {
            guard hasArchive else { return nil }
            return releasesPage.appendingPathComponent("download").appendingPathComponent(tag).appendingPathComponent(archive)
        }
    }
}

@MainActor final class UpdateCenter: ObservableObject {
    enum Status: Equatable {
        case idle, checking, empty, current, available(PublicRelease.ReleaseInfo), failed(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var availableVersion: String?
    @Published var automatic = UserDefaults.standard.bool(forKey: "checkForUpdatesDaily") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "checkForUpdatesDaily")
            schedule()
        }
    }
    let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    private let lastCheckKey = "lastAutomaticUpdateCheck"
    private let releaseKey = "cachedPublicRelease"
    private var timer: Timer?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        if automatic, let data = UserDefaults.standard.data(forKey: releaseKey),
           let release = try? JSONDecoder().decode(PublicRelease.ReleaseInfo.self, from: data) {
            apply(release)
        }
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard started, automatic else { return }
        let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date ?? .distantPast
        let delay = min(86_400, max(1, last.addingTimeInterval(86_400).timeIntervalSinceNow))
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.automatic else { return }
                self.check()
            }
        }
    }

    func check() {
        guard status != .checking else { return }
        status = .checking
        if automatic { UserDefaults.standard.set(Date(), forKey: lastCheckKey) }
        Task {
            defer { schedule() }
            do {
                let endpoint = URL(string: "https://api.github.com/repos/SpiritABC/EgressWatch/releases/latest")!
                var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("EgressWatch/\(installedVersion)", forHTTPHeaderField: "User-Agent")
                let config = URLSessionConfiguration.ephemeral
                config.timeoutIntervalForResource = 20
                config.httpCookieStorage = nil
                config.urlCredentialStorage = nil
                let session = URLSession(configuration: config)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, http.url?.host == endpoint.host else {
                    throw UpdateError.invalidResponse
                }
                switch http.statusCode {
                case 200:
                    let metadata = try JSONDecoder().decode(PublicRelease.self, from: data)
                    guard let release = metadata.release else { throw UpdateError.invalidRelease }
                    apply(release)
                    if automatic, let cache = try? JSONEncoder().encode(release) {
                        UserDefaults.standard.set(cache, forKey: releaseKey)
                    }
                case 404:
                    status = .empty
                    availableVersion = nil
                    if automatic { UserDefaults.standard.removeObject(forKey: releaseKey) }
                case 403, 429:
                    throw UpdateError.limited
                default:
                    throw UpdateError.server(http.statusCode)
                }
            } catch is DecodingError {
                status = .failed(UpdateError.invalidRelease.localizedDescription)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    private func apply(_ release: PublicRelease.ReleaseInfo) {
        guard let current = ReleaseVersion(installedVersion), let latest = ReleaseVersion(release.tag) else {
            status = .failed("The installed version or release tag could not be read.")
            return
        }
        if latest > current {
            status = .available(release)
            availableVersion = release.versionLabel
        } else {
            status = .current
            availableVersion = nil
        }
    }

    private enum UpdateError: LocalizedError {
        case invalidResponse, invalidRelease, limited, server(Int)
        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "GitHub returned an unexpected response."
            case .invalidRelease: return "The latest release has an unrecognized version or format."
            case .limited: return "GitHub limited this request. Try again later."
            case .server(let code): return "GitHub returned HTTP \(code). Try again later."
            }
        }
    }
}

struct UpdatesView: View {
    @ObservedObject var center: UpdateCenter

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text("EgressWatch").font(.title2.bold())
                    Text("Version \(center.installedVersion) · Apple Silicon").foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 10) {
                if center.status == .checking {
                    ProgressView().controlSize(.small).frame(width: 20)
                } else {
                    Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 20)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    if case .failed(let detail) = center.status {
                        Text(detail).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if case .available(let release) = center.status {
                        if let download = release.download {
                            Link("Download for Apple Silicon", destination: download)
                        } else {
                            Link("View this release", destination: release.page)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
            Toggle("Check for updates daily", isOn: $center.automatic).toggleStyle(.switch)
            Divider()
            HStack {
                Link("GitHub Releases", destination: PublicRelease.releasesPage)
                Spacer()
                Button("Check Now", action: center.check).disabled(center.status == .checking)
            }
        }
        .padding(22)
        .frame(width: 390)
    }

    private var title: String {
        switch center.status {
        case .idle: return "Ready to check for updates"
        case .checking: return "Checking GitHub…"
        case .empty: return "No public release found"
        case .current: return "You’re up to date"
        case .available(let release): return "Version \(release.versionLabel) is available"
        case .failed: return "Couldn’t check for updates"
        }
    }

    private var symbol: String {
        switch center.status {
        case .available: return "arrow.down.circle.fill"
        case .current: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle"
        default: return "arrow.triangle.2.circlepath"
        }
    }
}
