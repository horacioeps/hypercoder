import Foundation

/// Interface text in the app's language. The Spanish text is the key; English lives in
/// Resources/en.lproj/Localizable.strings. SwiftUI literals (`Text("…")`) use the same table on their own;
/// this is for text that travels as a plain String (alerts, labels built from parts…).
func tr(_ key: String.LocalizationValue) -> String { String(localized: key) }

/// Interface language: the system's, or one chosen in Settings. macOS reads it at launch from the
/// app's own AppleLanguages preference, so a change needs a restart.
enum AppLanguage: String, CaseIterable {
    case auto, es, en

    static let key = "language"

    /// Language chosen in Settings.
    static var saved: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            if newValue == .auto { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
            else { UserDefaults.standard.set([newValue.rawValue], forKey: "AppleLanguages") }
        }
    }

    /// Hypercoder was Spanish-only before: whoever already used it keeps Spanish until they choose otherwise;
    /// new installs follow the system. Runs before anything reads a text.
    static func prepare() {
        let d = UserDefaults.standard
        guard d.string(forKey: key) == nil else { return }
        saved = d.object(forKey: "projects") != nil ? .es : .auto
    }

    /// The language the interface is actually showing.
    static var isSpanish: Bool { !(Bundle.main.preferredLocalizations.first ?? "es").hasPrefix("en") }
}
