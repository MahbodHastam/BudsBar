import Foundation

/// Carries settings over from releases named "CMF Buds Bar", which used another bundle identifier.
enum SettingsMigration {
    static let oldDomain = "local.cmfbudsbar"

    /// Copies the old settings on the first launch only, so it never overwrites newer ones.
    /// The old settings are left in place.
    static func run(from oldDomain: String = oldDomain, to newDomain: String? = Bundle.main.bundleIdentifier) {
        let defaults = UserDefaults.standard
        guard let newDomain, newDomain != oldDomain,
              defaults.persistentDomain(forName: newDomain)?.isEmpty ?? true,
              let settings = defaults.persistentDomain(forName: oldDomain) else { return }
        settings.forEach { defaults.set($0.value, forKey: $0.key) }
    }
}
