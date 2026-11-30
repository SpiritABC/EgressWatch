import Foundation

/// The app publishes one snapshot in a dedicated domain. The widget has read-only access.
struct WidgetFeed: Codable {
    let reading: Reading
    let minutes: Int
    var retryAfter: Date? = nil

    private static let domain = "io.github.spiritabc.EgressWatch.WidgetFeed" as CFString
    private static let key = "snapshot" as CFString

    static func store(_ reading: Reading, minutes: Int, retryAfter: Date? = nil) {
        let snapshot = Self(reading: reading, minutes: minutes, retryAfter: retryAfter)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        CFPreferencesSetValue(key, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    static func load() -> WidgetFeed? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let data = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
