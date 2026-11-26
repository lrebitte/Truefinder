import Foundation

/// Preferências do app (janela Configurações, ⌘,).
enum StartPage: String, CaseIterable, Identifiable {
    case home, homeFolder, lastFolder
    var id: Self { self }
    var title: String {
        switch self {
        case .home: String(localized: "Mesa de trabalho")
        case .homeFolder: String(localized: "Pasta pessoal")
        case .lastFolder: String(localized: "Última pasta aberta")
        }
    }
}

enum AppSettings {
    static let startPageKey = "startPage"
    static let lastFolderKey = "lastFolder"
    static let showHiddenKey = "showHiddenByDefault"
    static let confirmTrashKey = "confirmTrash"
    static let defaultViewModeKey = "defaultViewMode"

    static var startPage: StartPage {
        StartPage(rawValue: UserDefaults.standard.string(forKey: startPageKey) ?? "") ?? .home
    }

    static var lastFolder: URL? {
        guard let path = UserDefaults.standard.string(forKey: lastFolderKey),
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    static func rememberFolder(_ url: URL) {
        UserDefaults.standard.set(url.path, forKey: lastFolderKey)
    }

    static var showHiddenByDefault: Bool { UserDefaults.standard.bool(forKey: showHiddenKey) }
    static var confirmTrash: Bool { UserDefaults.standard.bool(forKey: confirmTrashKey) }
}
