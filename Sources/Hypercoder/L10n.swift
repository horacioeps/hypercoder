import Foundation

/// Interface text in the app's language. The English text is the key; Spanish lives in
/// Resources/es.lproj/Localizable.strings. SwiftUI literals (`Text("…")`) use the same table on their own;
/// this is for text that travels as a plain String (alerts, labels built from parts…).
func tr(_ key: String.LocalizationValue) -> String { String(localized: key) }

/// Interface language: English unless another is chosen in Settings (Spanish, or the system's). macOS reads it at launch from the
/// app's own AppleLanguages preference, so a change needs a restart.
enum AppLanguage: String, CaseIterable {
    case auto, es, en

    static let key = "language"

    /// Language chosen in Settings.
    static var saved: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .en }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            if newValue == .auto { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
            else { UserDefaults.standard.set([newValue.rawValue], forKey: "AppleLanguages") }
        }
    }

    /// English until another language is chosen, whatever the system's is. Runs before anything reads a text.
    static func prepare() {
        if UserDefaults.standard.string(forKey: key) == nil { saved = .en }
    }

    /// The language the interface is actually showing.
    static var isSpanish: Bool { (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("es") }
}
