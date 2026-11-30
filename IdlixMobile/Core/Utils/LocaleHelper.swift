import Foundation

public enum LocaleHelper {
    /// Returns "id" if system language is Indonesian, otherwise strictly defaults to "en" for all other languages.
    public static func getPreferredLanguage() -> String {
        if let first = Locale.preferredLanguages.first?.lowercased() {
            if first.hasPrefix("id") || first.hasPrefix("in") {
                return "id"
            }
            if first.hasPrefix("en") {
                return "en"
            }
        }

        if #available(iOS 16, macOS 13, *) {
            if let code = Locale.current.language.languageCode?.identifier.lowercased() {
                if code == "id" || code == "in" {
                    return "id"
                }
            }
        } else {
            if let code = Locale.current.languageCode?.lowercased() {
                if code == "id" || code == "in" {
                    return "id"
                }
            }
        }

        return "en"
    }

    public static func getLanguageLabel(code: String) -> String {
        switch code.lowercased() {
        case "id", "in", "ind":
            return getPreferredLanguage() == "id" ? "Bahasa Indonesia" : "Indonesian"
        case "en", "eng":
            return getPreferredLanguage() == "id" ? "Bahasa Inggris" : "English"
        default:
            return code.uppercased()
        }
    }
}
