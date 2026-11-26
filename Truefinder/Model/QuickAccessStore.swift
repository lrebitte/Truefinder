import Foundation

/// Pastas fixadas no Acesso rápido. Fica salvo entre aberturas do app.
@MainActor
final class QuickAccessStore: ObservableObject {
    static let shared = QuickAccessStore()

    private static let key = "quickAccessPinned"
    @Published private(set) var pinned: [URL] {
        didSet { UserDefaults.standard.set(pinned.map(\.path), forKey: Self.key) }
    }

    // Favoritos: arquivos fixados na página Mesa de trabalho.
    private static let favoritesKey = "favoriteFiles"
    @Published private(set) var favorites: [URL] = UserDefaults.standard.stringArray(forKey: "favoriteFiles")?
        .map { URL(fileURLWithPath: $0) } ?? [] {
        didSet { UserDefaults.standard.set(favorites.map(\.path), forKey: Self.favoritesKey) }
    }

    // Apps na Mesa de trabalho (atalhos de aplicativos).
    private static let appsKey = "desktopApps"
    @Published private(set) var apps: [URL] = UserDefaults.standard.stringArray(forKey: "desktopApps")?
        .map { URL(fileURLWithPath: $0) } ?? [] {
        didSet { UserDefaults.standard.set(apps.map(\.path), forKey: Self.appsKey) }
    }

    func addApp(_ url: URL) {
        let url = url.standardizedFileURL
        if !apps.contains(url) { apps.append(url) }
    }

    func removeApp(_ url: URL) { apps.removeAll { $0 == url.standardizedFileURL } }

    func moveApps(from offsets: IndexSet, to destination: Int) {
        apps.move(fromOffsets: offsets, toOffset: destination)
    }

    // MARK: Seções da Mesa de trabalho (ordem, nomes e seções criadas pelo usuário)

    struct CustomSection: Codable, Identifiable, Equatable {
        var id = UUID()
        var title: String
        var items: [String] = []      // caminhos (arquivos, pastas e apps)
        var key: String { "custom:\(id.uuidString)" }
        var urls: [URL] { items.map { URL(fileURLWithPath: $0) } }
    }

    private static let customSectionsKey = "deskCustomSections"
    private static let sectionTitlesKey = "deskSectionTitles"
    private static let sectionOrderKey = "deskSectionOrder"
    private static let builtInKeys = ["quickAccess", "apps", "disks", "favorites", "recents"]

    @Published private(set) var customSections: [CustomSection] = {
        guard let data = UserDefaults.standard.data(forKey: "deskCustomSections") else { return [] }
        return (try? JSONDecoder().decode([CustomSection].self, from: data)) ?? []
    }() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(customSections), forKey: Self.customSectionsKey) }
    }

    /// Nomes escolhidos pelo usuário para as seções (inclusive as de fábrica).
    @Published private(set) var sectionTitles: [String: String] =
        UserDefaults.standard.dictionary(forKey: "deskSectionTitles") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(sectionTitles, forKey: Self.sectionTitlesKey) }
    }

    @Published private(set) var storedOrder: [String] =
        (UserDefaults.standard.string(forKey: "deskSectionOrder") ?? "").split(separator: ",").map(String.init) {
        didSet { UserDefaults.standard.set(storedOrder.joined(separator: ","), forKey: Self.sectionOrderKey) }
    }

    /// Seção recém-criada que deve abrir já no modo "renomear".
    @Published var renamingKey: String?

    /// Ordem final das seções: a do usuário + as que faltarem (sem as excluídas).
    var sectionOrder: [String] {
        let valid = Set(Self.builtInKeys + customSections.map(\.key))
        var list = storedOrder.filter { valid.contains($0) }
        for key in Self.builtInKeys + customSections.map(\.key) where !list.contains(key) { list.append(key) }
        return list
    }

    func title(for key: String, default fallback: String) -> String {
        if let custom = sectionTitles[key], !custom.isEmpty { return custom }
        return customSections.first { $0.key == key }?.title ?? fallback
    }

    func renameSection(_ key: String, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = customSections.firstIndex(where: { $0.key == key }) {
            customSections[i].title = clean.isEmpty ? String(localized: "Nova seção") : clean
            sectionTitles.removeValue(forKey: key)
        } else {
            sectionTitles[key] = clean.isEmpty ? nil : clean   // vazio = volta ao nome original
        }
    }

    func isCustom(_ key: String) -> Bool { key.hasPrefix("custom:") }
    func isRenamed(_ key: String) -> Bool { sectionTitles[key] != nil }

    /// Cria uma seção (logo depois de `key`, ou no topo) e já deixa no modo renomear.
    @discardableResult
    func createSection(after key: String? = nil) -> String {
        let section = CustomSection(title: String(localized: "Nova seção"))
        customSections.append(section)
        var list = sectionOrder.filter { $0 != section.key }
        if let key, let i = list.firstIndex(of: key) { list.insert(section.key, at: i + 1) } else { list.insert(section.key, at: 0) }
        storedOrder = list
        renamingKey = section.key
        return section.key
    }

    func deleteSection(_ key: String) {
        customSections.removeAll { $0.key == key }
        storedOrder.removeAll { $0 == key }
    }

    func moveSection(_ moving: String, onto target: String) {
        guard moving != target else { return }
        var list = sectionOrder
        guard let from = list.firstIndex(of: moving), let original = list.firstIndex(of: target) else { return }
        list.remove(at: from)
        let t = list.firstIndex(of: target)!
        list.insert(moving, at: from < original ? t + 1 : t)   // descendo: fica depois; subindo: antes
        storedOrder = list
    }

    func customSection(_ key: String) -> CustomSection? { customSections.first { $0.key == key } }

    func addItem(_ url: URL, toSection key: String) {
        guard let i = customSections.firstIndex(where: { $0.key == key }) else { return }
        let path = url.standardizedFileURL.path
        if !customSections[i].items.contains(path) { customSections[i].items.append(path) }
    }

    func removeItem(_ url: URL, fromSection key: String) {
        guard let i = customSections.firstIndex(where: { $0.key == key }) else { return }
        customSections[i].items.removeAll { $0 == url.standardizedFileURL.path }
    }

    func reorderItem(_ url: URL, onto target: URL?, inSection key: String) {
        guard let i = customSections.firstIndex(where: { $0.key == key }) else { return }
        var items = customSections[i].items
        let path = url.standardizedFileURL.path
        guard let from = items.firstIndex(of: path) else { return }
        guard let target, let original = items.firstIndex(of: target.standardizedFileURL.path), from != original else {
            if target == nil { items.remove(at: from); items.append(path); customSections[i].items = items }
            return
        }
        items.remove(at: from)
        let t = items.firstIndex(of: target.standardizedFileURL.path)!
        items.insert(path, at: from < original ? t + 1 : t)
        customSections[i].items = items
    }

    // MARK: Reorganizar a Mesa de trabalho arrastando

    enum DeskList { case pinned, apps, favorites }

    /// Move `url` para a posição de `target` (descendo fica depois dele; subindo, antes).
    func reorder(_ list: DeskList, moving url: URL, onto target: URL) {
        func apply(_ array: inout [URL]) {
            let url = url.standardizedFileURL, target = target.standardizedFileURL
            guard url != target, let from = array.firstIndex(of: url), let original = array.firstIndex(of: target) else { return }
            array.remove(at: from)
            let t = array.firstIndex(of: target)!
            array.insert(url, at: from < original ? t + 1 : t)
        }
        switch list {
        case .pinned: apply(&pinned)
        case .apps: apply(&apps)
        case .favorites: apply(&favorites)
        }
    }

    /// Soltou no espaço vazio da seção: vai para o fim.
    func moveToEnd(_ list: DeskList, _ url: URL) {
        func apply(_ array: inout [URL]) {
            let url = url.standardizedFileURL
            guard let from = array.firstIndex(of: url) else { return }
            array.remove(at: from)
            array.append(url)
        }
        switch list {
        case .pinned: apply(&pinned)
        case .apps: apply(&apps)
        case .favorites: apply(&favorites)
        }
    }

    /// Coloca um item na Mesa de trabalho: apps → Apps, pastas → Acesso rápido, arquivos → Favoritos.
    /// Não exige ler o arquivo (pode estar numa pasta protegida antes de as permissões serem dadas).
    func addToDesk(_ url: URL) {
        if url.pathExtension.lowercased() == "app" {
            addApp(url)
            return
        }
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        let isFolder = (values?.isDirectory ?? url.hasDirectoryPath) && !(values?.isPackage ?? false)
        if isFolder {
            pin(url)
        } else if !isFavorite(url) {
            toggleFavorite(url)
        }
    }

    func isFavorite(_ url: URL) -> Bool { favorites.contains(url.standardizedFileURL) }
    func toggleFavorite(_ url: URL) {
        let url = url.standardizedFileURL
        if let i = favorites.firstIndex(of: url) { favorites.remove(at: i) } else { favorites.append(url) }
    }

    private init() {
        if let paths = UserDefaults.standard.stringArray(forKey: Self.key) {
            pinned = paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
            pinned = [home] + Places.quickAccess.map(\.url.standardizedFileURL)
        }
    }

    func isPinned(_ url: URL) -> Bool { pinned.contains(url.standardizedFileURL) }

    func pin(_ url: URL) {
        let url = url.standardizedFileURL
        if !pinned.contains(url) { pinned.append(url) }
    }

    func unpin(_ url: URL) {
        pinned.removeAll { $0 == url.standardizedFileURL }
    }

    func move(from offsets: IndexSet, to destination: Int) {
        pinned.move(fromOffsets: offsets, toOffset: destination)
    }

    /// Nome e ícone: as pastas conhecidas ganham nome em português e ícone próprio.
    func appearance(for url: URL) -> (name: String, symbol: String) {
        if url == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL {
            return (url.lastPathComponent, "house.fill")
        }
        if let place = Places.quickAccess.first(where: { $0.url.standardizedFileURL == url }) {
            return (place.name, place.symbol)
        }
        return (FileManager.default.displayName(atPath: url.path), "folder.fill")
    }
}
