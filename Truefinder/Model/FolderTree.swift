import AppKit

/// Uma pasta na árvore do painel de navegação. Os filhos são carregados só quando a pasta é expandida.
@MainActor
final class FolderNode: ObservableObject, Identifiable {
    let url: URL
    let name: String
    let symbol: String
    @Published private(set) var children: [FolderNode]?
    @Published var isExpanded = false {
        didSet { if isExpanded && children == nil { loadChildren() } }
    }

    var id: URL { url }

    init(url: URL, name: String? = nil, symbol: String = "folder.fill") {
        self.url = url.standardizedFileURL
        self.name = name ?? FileManager.default.displayName(atPath: url.path)
        self.symbol = symbol
    }

    /// Só subpastas (sem pacotes como .app), sem ocultos, em ordem alfabética.
    func loadChildren(showHidden: Bool = false) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let urls = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: options)) ?? []
        let folders = urls.filter {
            let v = try? $0.resourceValues(forKeys: Set(keys))
            return (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
        }
        let sorted = folders.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        // Mantém os nós já existentes (e o que estiver expandido dentro deles).
        let existing = Dictionary(uniqueKeysWithValues: (children ?? []).map { ($0.url, $0) })
        children = sorted.map { existing[$0.standardizedFileURL] ?? FolderNode(url: $0) }
    }

    func child(named name: String) -> FolderNode? {
        children?.first { $0.url.lastPathComponent == name }
    }
}

/// Árvore "Este Mac": a raiz do disco (como o C:\ do Windows) e os outros discos.
@MainActor
final class FolderTree: ObservableObject {
    @Published private(set) var roots: [FolderNode] = []

    init() { reloadVolumes() }

    func reloadVolumes() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey]
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        let existing = Dictionary(uniqueKeysWithValues: roots.map { ($0.url, $0) })
        roots = volumes.map { url in
            let url = url.standardizedFileURL
            if let node = existing[url] { return node }
            let v = try? url.resourceValues(forKeys: Set(keys))
            let name = v?.volumeLocalizedName ?? url.lastPathComponent
            let external = (v?.volumeIsRemovable ?? false) || !(v?.volumeIsInternal ?? true)
            let network = v?.volumeIsLocal == false
            return FolderNode(url: url, name: name,
                              symbol: network ? "server.rack" : external ? "externaldrive.fill" : "internaldrive.fill")
        }
    }

    /// Expande a árvore até a pasta aberta, como o painel de navegação do Windows.
    /// Retorna o nó encontrado (ou o mais próximo), para rolar até ele.
    @discardableResult
    func reveal(_ url: URL) -> FolderNode? {
        let url = url.standardizedFileURL
        // O disco mais específico que contém a pasta (ex.: /Volumes/Pendrive antes de /).
        guard let root = roots
            .filter({ url.path == $0.url.path || url.path.hasPrefix($0.url.path == "/" ? "/" : $0.url.path + "/") })
            .max(by: { $0.url.path.count < $1.url.path.count }) else { return nil }

        var node = root
        let relative = url.path.dropFirst(root.url.path.count)
        for component in relative.split(separator: "/") {
            if node.children == nil { node.loadChildren() }
            guard let next = node.child(named: String(component)) else { break } // pasta oculta: para aqui
            if !node.isExpanded { node.isExpanded = true }
            node = next
        }
        return node
    }
}
