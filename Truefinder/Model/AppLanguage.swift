import AppKit

/// Idioma do app: automático (segue o Mac) ou escolhido pelo usuário em Configurações.
/// A escolha é gravada em "AppleLanguages" só para o Truefinder e vale ao reabrir o app.
enum AppLanguage {
    /// Idiomas com tradução, com o nome no próprio idioma (como os apps da Apple mostram).
    static let supported: [(code: String, name: String)] = [
        ("pt-BR", "Português (Brasil)"),
        ("en", "English"),
        ("es", "Español"),
        ("fr", "Français"),
        ("de", "Deutsch"),
        ("it", "Italiano"),
        ("ja", "日本語"),
        ("ko", "한국어"),
        ("zh-Hans", "简体中文"),
        ("zh-Hant", "繁體中文"),
        ("ru", "Русский"),
        ("ar", "العربية"),
        ("hi", "हिन्दी"),
    ]

    private static let key = "AppleLanguages"
    private static let chosenKey = "truefinderChosenLanguage"

    /// nil = automático (idioma do sistema).
    static var chosen: String? {
        UserDefaults.standard.string(forKey: chosenKey)
    }

    static func choose(_ code: String?) {
        let defaults = UserDefaults.standard
        // Árabe escrito da direita para a esquerda: espelha a interface mesmo com o Mac em outro idioma.
        if let code, Locale.Language(identifier: code).characterDirection == .rightToLeft {
            defaults.set(true, forKey: "AppleTextDirection")
            defaults.set(true, forKey: "NSForceRightToLeftWritingDirection")
        } else {
            defaults.removeObject(forKey: "AppleTextDirection")
            defaults.removeObject(forKey: "NSForceRightToLeftWritingDirection")
        }
        if let code {
            defaults.set(code, forKey: chosenKey)
            defaults.set([code], forKey: key)
        } else {
            defaults.removeObject(forKey: chosenKey)
            defaults.removeObject(forKey: key)   // volta a seguir o idioma do Mac
        }
    }

    /// Idioma em uso agora (o que o macOS escolheu para o app).
    static var current: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    static func name(for code: String) -> String {
        supported.first { $0.code == code }?.name
            ?? Locale.current.localizedString(forIdentifier: code) ?? code
    }

    /// Idioma que o modo automático usaria (o do Mac, entre os traduzidos), ignorando a escolha do app.
    static var system: String {
        let global = CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication,
                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        let prefs = global ?? Locale.preferredLanguages
        return Bundle.preferredLocalizations(from: supported.map(\.code), forPreferences: prefs).first ?? "en"
    }

    /// Fecha e abre o Truefinder de novo para aplicar o idioma.
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
