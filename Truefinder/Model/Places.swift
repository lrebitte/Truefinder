import Foundation

/// Um atalho do painel de navegação (Acesso rápido, discos).
struct Place: Identifiable, Hashable {
    let name: String
    let symbol: String
    let url: URL
    var id: String { symbol + url.path }
}

enum Places {
    static var quickAccess: [Place] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        func dir(_ d: FileManager.SearchPathDirectory) -> URL {
            fm.urls(for: d, in: .userDomainMask).first ?? home
        }
        var places: [Place] = [
            Place(name: String(localized: "Área de Trabalho"), symbol: "menubar.dock.rectangle", url: dir(.desktopDirectory)),
            Place(name: String(localized: "Downloads"), symbol: "arrow.down.circle", url: dir(.downloadsDirectory)),
            Place(name: String(localized: "Documentos"), symbol: "doc", url: dir(.documentDirectory)),
            Place(name: String(localized: "Imagens"), symbol: "photo", url: dir(.picturesDirectory)),
            Place(name: String(localized: "Músicas"), symbol: "music.note", url: dir(.musicDirectory)),
            Place(name: String(localized: "Filmes"), symbol: "film", url: dir(.moviesDirectory)),
        ]
        let iCloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if fm.fileExists(atPath: iCloud.path) {
            places.append(Place(name: "iCloud Drive", symbol: "icloud", url: iCloud))
        }
        return places
    }
}
