import AppKit

/// Um arquivo ou pasta exibido na lista.
struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?
    let created: Date?
    let kind: String
    /// Nota de relevância nos resultados da pesquisa (maior = melhor).
    var relevance = 0

    var id: URL { url }

    // Chaves usadas para ordenar na tabela.
    var sizeSortKey: Int64 { size ?? -1 }
    var modifiedSortKey: Date { modified ?? .distantPast }

    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .fileSizeKey,
        .contentModificationDateKey, .creationDateKey, .localizedTypeDescriptionKey,
    ]

    init?(url: URL) {
        guard let values = try? url.resourceValues(forKeys: Set(Self.resourceKeys)) else { return nil }
        let isPackage = values.isPackage ?? false
        self.url = url.standardizedFileURL
        self.name = url.lastPathComponent
        self.isDirectory = (values.isDirectory ?? false) && !isPackage
        self.size = isDirectory ? nil : values.fileSize.map(Int64.init)
        self.modified = values.contentModificationDate
        self.created = values.creationDate
        self.kind = isDirectory ? String(localized: "Pasta de arquivos") : (values.localizedTypeDescription ?? String(localized: "Arquivo"))
    }

    /// Item montado com dados vindos de fora (ex.: a Lixeira lida pelo Finder).
    init(url: URL, name: String, isDirectory: Bool, size: Int64?, modified: Date?, kind: String) {
        self.url = url.standardizedFileURL
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
        self.created = nil
        self.kind = kind
    }

    var formattedSize: String {
        guard let size else { return "" }
        return Formatters.size(size)
    }

    var formattedDate: String {
        guard let modified else { return "" }
        return Formatters.date.string(from: modified)
    }
}

enum Formatters {
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Cache dos ícones do sistema, para não recarregar a cada redesenho.
final class IconCache {
    static let shared = IconCache()
    private let cache = NSCache<NSURL, NSImage>()

    func icon(for url: URL) -> NSImage {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
