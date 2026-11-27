import AppKit
import Combine
import SwiftUI

enum ViewMode: String, CaseIterable, Identifiable {
    case details, extraLargeIcons, largeIcons, mediumIcons
    var id: Self { self }

    var iconSize: CGFloat {
        switch self {
        case .details: 16
        case .extraLargeIcons: 160
        case .largeIcons: 88
        case .mediumIcons: 48
        }
    }

    var title: String {
        switch self {
        case .details: String(localized: "Detalhes")
        case .extraLargeIcons: String(localized: "Ícones extra grandes")
        case .largeIcons: String(localized: "Ícones grandes")
        case .mediumIcons: String(localized: "Ícones médios")
        }
    }

    var symbol: String {
        switch self {
        case .details: "list.bullet"
        case .extraLargeIcons: "rectangle.grid.1x2"
        case .largeIcons: "square.grid.2x2"
        case .mediumIcons: "square.grid.3x3"
        }
    }
}

enum SortField: String, CaseIterable, Identifiable {
    case relevance, name, modified, kind, size
    var id: Self { self }

    var title: String {
        switch self {
        case .relevance: String(localized: "Relevância")
        case .name: String(localized: "Nome")
        case .modified: String(localized: "Data de modificação")
        case .kind: String(localized: "Tipo")
        case .size: String(localized: "Tamanho")
        }
    }

    var keyPath: PartialKeyPath<FileItem> {
        switch self {
        case .relevance: \FileItem.relevance
        case .name: \FileItem.name
        case .modified: \FileItem.modifiedSortKey
        case .kind: \FileItem.kind
        case .size: \FileItem.sizeSortKey
        }
    }

    func comparator(_ order: SortOrder) -> KeyPathComparator<FileItem> {
        switch self {
        case .relevance: KeyPathComparator(\FileItem.relevance, order: order)
        case .name: KeyPathComparator(\FileItem.name, comparator: .localizedStandard, order: order)
        case .modified: KeyPathComparator(\FileItem.modifiedSortKey, order: order)
        case .kind: KeyPathComparator(\FileItem.kind, comparator: .localizedStandard, order: order)
        case .size: KeyPathComparator(\FileItem.sizeSortKey, order: order)
        }
    }
}

/// Estado de uma aba do Truefinder: pasta atual, histórico, seleção, pesquisa e operações de arquivo.
@MainActor
final class ExplorerModel: ObservableObject, Identifiable {
    let id = UUID()
    /// Definido pelo TabsModel: abre uma pasta numa nova aba.
    var openInNewTab: ((URL) -> Void)?

    @Published private(set) var currentURL: URL
    @Published private(set) var items: [FileItem] = [] { didSet { displayVersion &+= 1 } }
    @Published private(set) var loadError: String?
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []

    @Published var selection = Set<URL>()
    @Published var viewMode: ViewMode = .details
    @Published var sortOrder: [KeyPathComparator<FileItem>] = [SortField.name.comparator(.forward)] { didSet { displayVersion &+= 1 } }
    @Published var showHidden = false {
        didSet {
            reload()
            if isSearchActive { runSearch() }
        }
    }

    // Pesquisa
    @Published var searchText = "" {
        didSet { if searchText != oldValue { displayVersion &+= 1; scheduleSearch() } }
    }
    @Published var searchSubfolders = true { didSet { if isSearchActive { runSearch() } } }
    @Published var searchContents = true { didSet { if isSearchActive { runSearch() } } }
    @Published private(set) var searchResults: [FileItem] = [] { didSet { displayVersion &+= 1 } }
    @Published private(set) var isSearchActive = false { didSet { displayVersion &+= 1 } }
    @Published private(set) var isSearching = false
    private var resultURLs = Set<URL>()
    /// Resultados que chegaram e ainda não foram para a tela (entram em lotes, ~4x por segundo).
    private var pendingResults: [FileItem] = []
    private var flushScheduled = false
    /// Lista ordenada guardada: só é refeita quando algo muda (evita reordenar a cada redesenho).
    private var displayVersion = 0
    private var displayCache: (version: Int, items: [FileItem])?
    /// Ordenação da pasta, restaurada ao sair da pesquisa.
    private var folderSortOrder: [KeyPathComparator<FileItem>]?
    private var searchDebounce: Task<Void, Never>?
    private let engine = SearchEngine()

    // Pedidos de foco vindos de atalhos (⌘F, ⌘L)
    @Published var focusSearchRequest = 0
    @Published var focusAddressRequest = 0

    // Visualização Rápida
    @Published var quickLookURL: URL?

    // Renomear
    @Published var renameText = ""
    /// Item sendo renomeado direto na lista (F2).
    @Published var inlineRenameURL: URL?
    private var renameTarget: URL?
    /// "Renomear vários itens" (F2 com vários selecionados).
    @Published var batchRename: BatchRenameTarget?
    /// Confirmação antes de mandar para a Lixeira (se ativada nas Configurações).
    @Published var confirmTrashURLs: Set<URL>?
    // Página "Mesa de trabalho"
    @Published var showHome = false
    /// Janela "Detalhes do disco"
    @Published var diskInfoTarget: DiskInfoTarget?
    /// Janela "Conectar a servidor…" (⌘K)
    @Published var showConnectServer = false

    // Mensagem de erro
    @Published var alertMessage: String?

    /// Itens marcados com "Recortar": ao colar, eles são movidos em vez de copiados.
    private var cutURLs = Set<URL>()

    // Janela "Propriedades"
    @Published var propertiesTarget: PropertiesTarget?

    // Tela "Uso do disco" (quando aberta, substitui a lista de arquivos nesta aba)
    @Published var diskUsage: DiskUsageModel?
    // Tela "Monitor" (CPU, memória, disco, rede, processos)
    @Published var showMonitor = false
    /// Alguma tela especial (Uso do disco, Monitor) está no lugar da lista de arquivos.
    var isSpecialPage: Bool { diskUsage != nil || showMonitor || showHome }

    // Lixeira
    static let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").standardizedFileURL
    var isTrash: Bool { currentURL == Self.trashURL }
    @Published var confirmEmptyTrash = false
    @Published var confirmPermanentDelete: Set<URL>?
    @Published private(set) var loadErrorIsPermission = false
    /// A Lixeira está sendo lida pelo Finder (sem Acesso Total ao Disco).
    @Published private(set) var trashViaFinder = false
    /// A Lixeira precisa que o usuário permita o controle do Finder (aviso na tela).
    @Published private(set) var trashNeedsFinder = false

    // Visualizador interno de fotos e vídeos
    @Published var viewerURL: URL?
    @AppStorage("openMediaInViewer") var openMediaInViewer = true

    private let fm = FileManager.default
    private let watcher = FolderWatcher()
    private var watchedURL: URL?
    private var cancellables = Set<AnyCancellable>()

    init(start: URL = FileManager.default.homeDirectoryForCurrentUser) {
        currentURL = start.standardizedFileURL
        showHidden = AppSettings.showHiddenByDefault
        if let raw = UserDefaults.standard.string(forKey: AppSettings.defaultViewModeKey), let mode = ViewMode(rawValue: raw) {
            viewMode = mode
        }
        engine.onResults = { [weak self] batch in self?.appendResults(batch) }
        engine.onFinished = { [weak self] in
            self?.flushResults()
            self?.isSearching = false
        }
        // Outra aba/janela mexeu em arquivos (ou ⌘Z): atualiza esta também.
        NotificationCenter.default.publisher(for: .truefinderFilesChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshAfterChange() }
            .store(in: &cancellables)
        reload()
    }

    // MARK: - Exibição

    var title: String { displayName(for: currentURL) }

    var tabTitle: String {
        if diskUsage != nil { return String(localized: "Uso do disco") }
        if showMonitor { return String(localized: "Monitor") }
        if showHome { return String(localized: "Mesa de trabalho") }
        return isSearchActive ? String(localized: "Resultados da pesquisa em \(title)") : title
    }

    /// Itens da pasta ou resultados da pesquisa.
    var visibleItems: [FileItem] { isSearchActive ? searchResults : items }

    /// Itens ordenados: pastas primeiro (como no Windows); por data, arquivos primeiro.
    var displayItems: [FileItem] {
        if let cache = displayCache, cache.version == displayVersion { return cache.items }
        let result = computeDisplayItems()
        displayCache = (displayVersion, result)
        return result
    }

    private func computeDisplayItems() -> [FileItem] {
        var list = visibleItems
        // Enquanto a pesquisa não começa, filtra a pasta atual para dar resposta imediata.
        let text = searchText.trimmingCharacters(in: .whitespaces)
        if !isSearchActive && !text.isEmpty {
            list = list.filter { $0.name.localizedStandardContains(text) }
        }
        // Desempate por nome, para a ordem não "pular" enquanto os resultados chegam.
        let sorted = list.sorted(using: sortOrder + [SortField.name.comparator(.forward)])
        // Fora da pesquisa, pastas primeiro (como no Windows). Na pesquisa, vale a relevância.
        if isSearchActive { return sorted }
        // Por data, os arquivos vêm antes: quem ordena por data quer ver o que mudou por último.
        if sortField == .modified { return sorted.filter { !$0.isDirectory } + sorted.filter(\.isDirectory) }
        return sorted.filter(\.isDirectory) + sorted.filter { !$0.isDirectory }
    }

    var sortField: SortField {
        get {
            guard let first = sortOrder.first else { return .name }
            return SortField.allCases.first { $0.keyPath == first.keyPath } ?? .name
        }
        set { sortOrder = [newValue.comparator(sortAscending ? .forward : .reverse)] }
    }

    var sortAscending: Bool {
        get { (sortOrder.first?.order ?? .forward) == .forward }
        set { sortOrder = [sortField.comparator(newValue ? .forward : .reverse)] }
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { currentURL.path != "/" }

    /// Caminho da pasta atual, da raiz até ela, para a barra de endereço.
    var breadcrumbs: [URL] {
        var result: [URL] = []
        var url = currentURL
        while true {
            result.insert(url, at: 0)
            let parent = url.deletingLastPathComponent()
            if url.path == "/" || parent.path == url.path { break }
            url = parent
        }
        return result
    }

    func displayName(for url: URL) -> String {
        if url == Self.trashURL { return String(localized: "Lixeira") }
        return fm.displayName(atPath: url.path)
    }

    var selectedItems: [FileItem] {
        visibleItems.filter { selection.contains($0.id) }
    }

    // MARK: - Navegação

    func navigate(to url: URL) {
        let url = url.standardizedFileURL
        guard url != currentURL || isSearchActive || isSpecialPage else { return }
        closeDiskUsage()
        showMonitor = false
        showHome = false
        if url != currentURL {
            backStack.append(currentURL)
            forwardStack.removeAll()
        }
        currentURL = url
        clearSearch()
        reload()
        AppSettings.rememberFolder(url)
    }

    func goBack() {
        if diskUsage != nil { closeDiskUsage(); return }
        if showMonitor { showMonitor = false; return }
        if showHome { showHome = false; return }
        if isSearchActive { clearSearch(); return }
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(currentURL)
        currentURL = previous
        reload()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentURL)
        currentURL = next
        clearSearch()
        reload()
    }

    func goUp() {
        guard canGoUp else { return }
        let child = currentURL
        navigate(to: currentURL.deletingLastPathComponent())
        selection = [child]
    }

    /// Navega para um caminho digitado na barra de endereço.
    func go(toPath text: String) {
        let path = (text.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard !path.isEmpty, fm.fileExists(atPath: path, isDirectory: &isDir) else {
            alertMessage = String(localized: "O Truefinder não encontrou “\(text)”. Verifique o caminho e tente novamente.")
            return
        }
        let url = URL(fileURLWithPath: path)
        if isDir.boolValue { navigate(to: url) } else { NSWorkspace.shared.open(url) }
    }

    func reload() {
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        do {
            let urls = try fm.contentsOfDirectory(at: currentURL,
                                                  includingPropertiesForKeys: FileItem.resourceKeys,
                                                  options: options)
            items = urls.compactMap(FileItem.init(url:))
            loadError = nil
        } catch {
            items = []
            loadError = error.localizedDescription
        }
        // Lixeira sem Acesso Total ao Disco: lê pelo Finder (permissão dada direto na tela).
        trashViaFinder = false
        trashNeedsFinder = false
        if isTrash, loadError != nil {
            switch FinderTrash.list() {
            case .success(let list):
                items = showHidden ? list : list.filter { !$0.name.hasPrefix(".") }
                loadError = nil
                trashViaFinder = true
            case .failure(.notAllowed):
                trashNeedsFinder = true
            case .failure(.other):
                break
            }
        }
        if let error = loadError, !error.isEmpty {
            let path = currentURL.path
            loadErrorIsPermission = !fm.isReadableFile(atPath: path) || error.localizedCaseInsensitiveContains("permiss")
        } else {
            loadErrorIsPermission = false
        }
        if !isSearchActive {
            selection = selection.intersection(Set(items.map(\.id)))
        }
        if watchedURL != currentURL {
            watchedURL = currentURL
            watcher.watch(currentURL) { [weak self] in
                MainActor.assumeIsolated { self?.reload() }
            }
        }
    }

    /// Recarrega após criar, mover ou excluir: atualiza a pasta e, se houver, a pesquisa.
    private func refreshAfterChange() {
        reload()
        if isSearchActive {
            let existing = searchResults.filter { fm.fileExists(atPath: $0.url.path) }
            searchResults = existing
            resultURLs = Set(existing.map(\.id))
        }
    }

    // MARK: - Pesquisa

    private func scheduleSearch() {
        searchDebounce?.cancel()
        let text = searchText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty {
            engine.stop()
            restoreFolderSort()
            isSearchActive = false
            isSearching = false
            searchResults = []
            resultURLs = []
            return
        }
        // Pesquisando a partir da Mesa de trabalho, Uso do disco ou Monitor: vai na hora para os resultados.
        leaveSpecialPageForSearch()
        searchDebounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.runSearch()
        }
    }

    /// Pesquisa a pasta atual e (por padrão) todas as subpastas, como o Windows Explorer.
    /// Fecha a tela especial e já mostra a área de resultados ("Pesquisando…").
    private func leaveSpecialPageForSearch() {
        guard isSpecialPage else { return }
        closeDiskUsage()
        showMonitor = false
        showHome = false
        viewerURL = nil
        selection = []
        searchResults = []
        resultURLs = []
        if !isSearchActive {
            folderSortOrder = sortOrder
            sortOrder = [SortField.relevance.comparator(.reverse)]
        }
        isSearchActive = true
        isSearching = true
    }

    func runSearch() {
        let query = SearchQuery.parse(searchText)
        guard !query.isEmpty else { return }
        leaveSpecialPageForSearch()
        searchResults = []
        resultURLs = []
        pendingResults = []
        selection = []
        if !isSearchActive {
            folderSortOrder = sortOrder
            sortOrder = [SortField.relevance.comparator(.reverse)]
        }
        isSearchActive = true
        isSearching = true
        engine.start(query, in: currentURL,
                     includeSubfolders: searchSubfolders,
                     includeContents: searchContents,
                     showHidden: showHidden)
    }

    func clearSearch() {
        searchDebounce?.cancel()
        engine.stop()
        pendingResults = []
        if !searchText.isEmpty { searchText = "" }
        restoreFolderSort()
        isSearchActive = false
        isSearching = false
        searchResults = []
        resultURLs = []
    }

    private func restoreFolderSort() {
        if let saved = folderSortOrder { sortOrder = saved }
        folderSortOrder = nil
    }

    func stopSearch() {
        engine.stop()
        isSearching = false
    }

    /// Acrescenta um filtro ao texto da pesquisa (menu "Opções de pesquisa").
    private static func englishFilter(_ f: String) -> String {
        let map: [String: String] = [
            "data:ontem": "date:yesterday", "data:hoje": "date:today", "data:semana": "date:thisweek",
            "data:\"semana passada\"": "date:lastweek", "data:mês": "date:thismonth",
            "data:\"mês passado\"": "date:lastmonth", "data:ano": "date:thisyear",
            "data:\"ano passado\"": "date:lastyear",
            "tipo:pasta": "type:folder", "tipo:documento": "type:document", "tipo:pdf": "type:pdf",
            "tipo:imagem": "type:image", "tipo:vídeo": "type:video", "tipo:música": "type:music",
            "tipo:zip": "type:zip", "tipo:app": "type:app", "tipo:código": "type:code",
            "tamanho:vazio": "size:empty", "tamanho:minúsculo": "size:tiny", "tamanho:pequeno": "size:small",
            "tamanho:médio": "size:medium", "tamanho:grande": "size:large", "tamanho:enorme": "size:huge",
            "tamanho:gigantesco": "size:gigantic",
        ]
        if let e = map[f] { return e }
        for (pt, en) in [("tipo:", "type:"), ("data:", "date:"), ("tamanho:", "size:")] where f.hasPrefix(pt) {
            return en + f.dropFirst(pt.count)
        }
        return f
    }

    func addSearchFilter(_ ptFilter: String) {
        // Fora do português, os filtros vão com as palavras em inglês (a busca aceita as duas).
        let filter = AppLanguage.current.hasPrefix("pt") ? ptFilter : Self.englishFilter(ptFilter)
        // Troca um filtro do mesmo tipo que já esteja no texto (ex.: data:hoje → data:semana).
        let key = filter.split(separator: ":").first.map(String.init) ?? filter
        let pattern = "(^|\\s)" + NSRegularExpression.escapedPattern(for: key) + ":(\"[^\"]*\"|\\S+)"
        var text = searchText
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        text = text.trimmingCharacters(in: .whitespaces)
        searchText = text.isEmpty ? filter : text + " " + filter
    }

    private func appendResults(_ batch: [FileItem]) {
        guard isSearchActive else { return }
        pendingResults.append(contentsOf: batch)
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            MainActor.assumeIsolated { self?.flushResults() }
        }
    }

    private func flushResults() {
        flushScheduled = false
        guard isSearchActive, !pendingResults.isEmpty else { pendingResults = []; return }
        let room = SearchEngine.maxResults - searchResults.count
        guard room > 0 else { pendingResults = []; return }
        let new = pendingResults.filter { resultURLs.insert($0.id).inserted }.prefix(room)
        pendingResults = []
        if !new.isEmpty { searchResults.append(contentsOf: new) }
    }

    /// Caminho da pasta que contém o item, para a coluna "Pasta" dos resultados.
    func folderDescription(for item: FileItem) -> String {
        let parent = item.url.deletingLastPathComponent()
        if parent == currentURL { return title }
        let relative = parent.path.hasPrefix(currentURL.path + "/")
            ? String(parent.path.dropFirst(currentURL.path.count + 1))
            : (parent.path as NSString).abbreviatingWithTildeInPath
        return currentURL.path == "/" ? "/" + relative : relative
    }

    /// "Abrir local do arquivo": vai até a pasta e seleciona o item.
    func openLocation(_ url: URL) {
        navigate(to: url.deletingLastPathComponent())
        selection = [url.standardizedFileURL]
    }

    // MARK: - Abrir

    func open(_ urls: Set<URL>) {
        let targets = visibleItems.filter { urls.contains($0.id) }
        if targets.count == 1, let only = targets.first, only.isDirectory {
            navigate(to: only.url)
            return
        }
        // Fotos e vídeos abrem no visualizador do Truefinder.
        if openMediaInViewer, targets.count == 1, let only = targets.first, Media.isMedia(only.url) {
            openViewer(only.url)
            return
        }
        for item in targets {
            if item.isDirectory {
                openInNewTab?(item.url)
            } else {
                RecentFiles.shared.record(item.url)
                NSWorkspace.shared.open(item.url)
            }
        }
    }

    func open(_ item: FileItem) { open([item.id]) }

    // MARK: - Uso do disco e Lixeira

    func openDiskUsage(_ root: URL? = nil) {
        quickLookURL = nil
        viewerURL = nil
        if isSearchActive { clearSearch() }
        showMonitor = false
        showHome = false
        // Mesma análise para o app todo: reabrir a tela mostra o último resultado na hora.
        let usage = DiskUsageModel.shared
        usage.show(root ?? usage.root)
        diskUsage = usage
    }

    func openMonitor() {
        quickLookURL = nil
        viewerURL = nil
        if isSearchActive { clearSearch() }
        closeDiskUsage()
        showHome = false
        showMonitor = true
    }

    func openHome() {
        quickLookURL = nil
        viewerURL = nil
        if isSearchActive { clearSearch() }
        closeDiskUsage()
        showMonitor = false
        showHome = true
    }

    /// Sai da tela sem cancelar: a análise continua em segundo plano.
    func closeDiskUsage() {
        diskUsage = nil
    }

    /// Esvazia a Lixeira pelo Finder (todos os discos). Só depois da confirmação na tela.
    func emptyTrash() {
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            alertMessage = code == -1743
                ? String(localized: "O Truefinder não tem permissão para pedir ao Finder que esvazie a Lixeira. Libere em Ajustes do Sistema → Privacidade e Segurança → Automação → Truefinder → Finder.")
                : String(localized: "Não foi possível esvaziar a Lixeira: \(error[NSAppleScript.errorMessage] as? String ?? String(localized: "erro \(code)"))")
        }
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
    }

    /// "Permitir" na tela da Lixeira: mostra o aviso do macOS para controlar o Finder.
    func allowTrashViaFinder() {
        Task {
            _ = await PermissionsManager.shared.requestFinderAndWait()
            reload()
        }
    }

    /// Tira itens da Lixeira (pelo Finder quando não há Acesso Total ao Disco).
    func restoreFromTrash(_ urls: Set<URL>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = fm.urls(for: .desktopDirectory, in: .userDomainMask).first
        panel.prompt = String(localized: "Mover para cá")
        panel.message = urls.count == 1
            ? String(localized: "Para onde tirar “\(urls.first!.lastPathComponent)” da Lixeira?")
            : String(localized: "Para onde tirar \(urls.count) itens da Lixeira?")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        if trashViaFinder {
            if let error = FinderTrash.move(Array(urls), to: folder) { alertMessage = error }
        } else {
            for url in urls {
                do { try fm.moveItem(at: url, to: FileOperations.numberedName(in: folder, for: url.lastPathComponent)) }
                catch { alertMessage = error.localizedDescription }
            }
        }
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
    }

    /// Excluir de vez (itens que já estão na Lixeira). Só depois da confirmação na tela.
    func deletePermanently(_ urls: Set<URL>) {
        if trashViaFinder {
            alertMessage = String(localized: "Sem o Acesso Total ao Disco, o macOS só deixa apagar de vez esvaziando a Lixeira inteira. Para apagar itens um a um, ative o Acesso Total ao Disco (Ajuda → Permissões do Truefinder).")
            return
        }
        for url in urls {
            do { try fm.removeItem(at: url) } catch { alertMessage = error.localizedDescription }
        }
        selection.subtract(urls)
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
    }

    // MARK: - Visualizador, Propriedades, Abrir com, ZIP

    /// Fotos e vídeos da pasta (ou da pesquisa), na ordem exibida, para passar com ← →.
    var viewerItems: [URL] {
        displayItems.filter { !$0.isDirectory && Media.isMedia($0.url) }.map(\.url)
    }

    func openViewer(_ url: URL) {
        RecentFiles.shared.record(url)
        quickLookURL = nil
        viewerURL = url.standardizedFileURL
    }

    func closeViewer() {
        if let url = viewerURL { selection = [url] }
        viewerURL = nil
    }

    func showProperties(_ urls: Set<URL>) {
        let list = urls.isEmpty ? [currentURL] : Array(urls).sorted { $0.path < $1.path }
        propertiesTarget = PropertiesTarget(urls: list)
    }

    func open(_ url: URL, with app: URL) {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// "Abrir com…": escolher qualquer app.
    func chooseAppToOpen(_ url: URL) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Escolha o app para abrir “\(url.lastPathComponent)”")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application, .applicationBundle]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let app = panel.url { open(url, with: app) }
    }

    /// "Compactar para arquivo ZIP", como no Windows.
    func compress(_ urls: Set<URL>) {
        let sources = Array(urls).sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard let first = sources.first else { return }
        let folder = first.deletingLastPathComponent()
        let baseName = sources.count == 1 ? first.lastPathComponent : first.deletingPathExtension().lastPathComponent
        let zipURL = FileOperations.numberedName(in: folder, for: baseName + ".zip")
        let process = Process()
        if sources.count == 1 {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, zipURL.path]
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            process.currentDirectoryURL = folder
            process.arguments = ["-r", "-y", "-q", zipURL.path] + sources.map(\.lastPathComponent) + ["-x", "*.DS_Store"]
        }
        runTool(process, result: zipURL, undoTitle: String(localized: "Compactar"), failure: String(localized: "Não foi possível criar o arquivo ZIP."))
    }

    /// "Extrair tudo": descompacta o ZIP numa pasta com o mesmo nome.
    func extract(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        let target = FileOperations.numberedName(in: folder, for: url.deletingPathExtension().lastPathComponent)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", url.path, target.path]
        runTool(process, result: target, undoTitle: String(localized: "Extrair"), failure: String(localized: "Não foi possível extrair “\(url.lastPathComponent)”."))
    }

    private func runTool(_ process: Process, result: URL, undoTitle: String, failure: String) {
        Task {
            let ok: Bool = await Task.detached {
                do {
                    try process.run()
                    process.waitUntilExit()
                    return process.terminationStatus == 0
                } catch {
                    return false
                }
            }.value
            if ok {
                FileOperations.shared.registerUndo(undoTitle, [.created(result)])
                NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
                if result.deletingLastPathComponent().standardizedFileURL == currentURL {
                    selection = [result.standardizedFileURL]
                }
            } else {
                alertMessage = failure
            }
        }
    }

    func revealInFinder(_ urls: Set<URL>) {
        NSWorkspace.shared.activateFileViewerSelecting(Array(urls))
    }

    /// Abre o Terminal já na pasta. Para um arquivo, abre na pasta dele com o nome do arquivo
    /// já digitado no prompt (sem executar), pronto para completar o comando.
    /// Sem argumento: o item selecionado (se houver só um) ou a pasta atual.
    func openInTerminal(_ target: URL? = nil) {
        let url = target ?? (selection.count == 1 ? selection.first! : currentURL)
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        guard exists, !isDir.boolValue else {
            NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        if let error = TerminalLauncher.open(folder: url.deletingLastPathComponent(), prefill: url) {
            // Sem permissão para controlar o Terminal: abre só a pasta e explica como liberar.
            NSWorkspace.shared.open([url.deletingLastPathComponent()], withApplicationAt: terminal,
                                    configuration: NSWorkspace.OpenConfiguration())
            alertMessage = error
        }
    }

    func copyPath(_ urls: Set<URL>) {
        let paths = (urls.isEmpty ? [currentURL] : Array(urls)).map(\.path).sorted()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(paths.joined(separator: "\n"), forType: .string)
    }

    /// Espaço ou ⌘Y: abre/fecha a Visualização Rápida do item selecionado.
    func toggleQuickLook() {
        if quickLookURL != nil {
            quickLookURL = nil
        } else if let first = displayItems.first(where: { selection.contains($0.id) }) {
            quickLookURL = first.url
        }
    }

    /// Itens que a Visualização Rápida percorre com as setas.
    var quickLookItems: [URL] {
        let selected = displayItems.filter { selection.contains($0.id) }.map(\.url)
        return selected.count > 1 ? selected : displayItems.map(\.url)
    }

    // MARK: - Área de transferência

    func copy(_ urls: Set<URL>) {
        guard !urls.isEmpty else { return }
        cutURLs = []
        writeToPasteboard(urls)
    }

    func cut(_ urls: Set<URL>) {
        guard !urls.isEmpty else { return }
        cutURLs = urls
        writeToPasteboard(urls)
    }

    /// Usado pelos atalhos ⌘C/⌘X, em que o SwiftUI grava a área de transferência.
    func markCopied() { cutURLs = [] }
    func markCut(_ urls: Set<URL>) { cutURLs = urls }

    func itemProviders(_ urls: Set<URL>) -> [NSItemProvider] {
        urls.map { NSItemProvider(object: $0 as NSURL) }
    }

    private func writeToPasteboard(_ urls: Set<URL>) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls.map { $0 as NSURL })
    }

    var canPaste: Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self],
                                           options: [.urlReadingFileURLsOnly: true])
    }

    func paste() {
        let sources = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                       options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !sources.isEmpty else { return }
        let isMove = !cutURLs.isEmpty && Set(sources) == cutURLs
        if isMove { cutURLs = [] }
        let folder = currentURL
        Task {
            let result = await FileOperations.shared.transfer(sources, into: folder, move: isMove, owner: id)
            finishTransfer(result, in: folder)
        }
    }

    private func finishTransfer(_ result: (done: Set<URL>, errors: [String]), in folder: URL) {
        refreshAfterChange()
        if folder == currentURL && !result.done.isEmpty && !isSearchActive { selection = result.done }
        if !result.errors.isEmpty { alertMessage = result.errors.joined(separator: "\n") }
    }

    // MARK: - Arrastar e soltar

    /// Solta arquivos numa pasta. Como no Windows: mesmo disco move, outro disco copia; ⌥ força cópia.
    @discardableResult
    func drop(_ urls: [URL], into folder: URL) -> Bool {
        let folder = folder.standardizedFileURL
        let forceCopy = NSEvent.modifierFlags.contains(.option)
        var moves: [URL] = []
        var copies: [URL] = []
        for source in urls where source.isFileURL {
            let source = source.standardizedFileURL
            if source == folder || folder.path.hasPrefix(source.path + "/") { continue } // pasta dentro dela mesma
            if source.deletingLastPathComponent() == folder && !forceCopy { continue }   // já está aqui
            if !forceCopy && FileOperations.sameVolume(source, folder) { moves.append(source) } else { copies.append(source) }
        }
        guard !moves.isEmpty || !copies.isEmpty else { return false }
        Task {
            if !moves.isEmpty {
                finishTransfer(await FileOperations.shared.transfer(moves, into: folder, move: true, owner: id), in: folder)
            }
            if !copies.isEmpty {
                finishTransfer(await FileOperations.shared.transfer(copies, into: folder, move: false, owner: id), in: folder)
            }
        }
        return true
    }

    // MARK: - Criar, renomear, excluir

    func newFolder() {
        createItem(baseName: String(localized: "Nova pasta"), ext: nil) { url in
            try self.fm.createDirectory(at: url, withIntermediateDirectories: false)
        }
    }

    func newTextFile() {
        createItem(baseName: String(localized: "Novo Documento de Texto"), ext: "txt") { url in
            try Data().write(to: url)
        }
    }

    private func createItem(baseName: String, ext: String?, create: (URL) throws -> Void) {
        if isSearchActive { clearSearch() }
        func name(_ n: Int) -> String {
            let b = n == 1 ? baseName : "\(baseName) (\(n))"
            return ext.map { "\(b).\($0)" } ?? b
        }
        var n = 1
        while fm.fileExists(atPath: currentURL.appendingPathComponent(name(n)).path) { n += 1 }
        let url = currentURL.appendingPathComponent(name(n)).standardizedFileURL
        do {
            try create(url)
            FileOperations.shared.registerUndo(String(localized: "Novo"), [.created(url)])
            reload()
            selection = [url]
            beginRename(url)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// F2.
    /// F2: um item → renomeia na lista; vários → "Renomear vários itens".
    func renameSelection() {
        guard !isSpecialPage else { return }
        if selection.count > 1 {
            batchRename = BatchRenameTarget(items: displayItems.filter { selection.contains($0.id) })
        } else if let url = selection.first {
            beginRename(url)
        }
    }

    func beginRename(_ url: URL) {
        renameTarget = url
        renameText = url.lastPathComponent
        selection = [url]
        inlineRenameURL = url
    }

    func cancelRename() {
        renameTarget = nil
        inlineRenameURL = nil
    }

    func commitRename() {
        inlineRenameURL = nil
        guard let source = renameTarget else { return }
        renameTarget = nil
        let newName = renameText.trimmingCharacters(in: .whitespaces)
        guard !newName.isEmpty, newName != source.lastPathComponent else { return }
        if newName.contains("/") || newName.contains(":") {
            alertMessage = String(localized: "O nome do arquivo não pode conter os caracteres / ou :")
            return
        }
        let destination = source.deletingLastPathComponent().appendingPathComponent(newName).standardizedFileURL
        do {
            try fm.moveItem(at: source, to: destination)
            FileOperations.shared.registerUndo(String(localized: "Renomear"), [.moved(from: source, to: destination)])
            if isSearchActive, let index = searchResults.firstIndex(where: { $0.id == source }),
               let renamed = FileItem(url: destination) {
                searchResults[index] = renamed
                resultURLs.remove(source)
                resultURLs.insert(destination)
            }
            reload()
            selection = [destination]
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// Renomeia vários itens de uma vez (em duas etapas, para permitir trocas e mudar só maiúsculas).
    func applyBatchRename(_ pairs: [(URL, String)]) {
        var temps: [(temp: URL, original: URL, final: URL)] = []
        var errors: [String] = []
        for (url, name) in pairs {
            let temp = url.deletingLastPathComponent().appendingPathComponent(".truefinder-\(UUID().uuidString)")
            do {
                try fm.moveItem(at: url, to: temp)
                temps.append((temp, url, url.deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL))
            } catch { errors.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        var steps: [UndoStep] = []
        var renamed = Set<URL>()
        for t in temps {
            do {
                try fm.moveItem(at: t.temp, to: t.final)
                steps.append(.moved(from: t.original, to: t.final))
                renamed.insert(t.final)
            } catch {
                try? fm.moveItem(at: t.temp, to: t.original) // devolve o nome original
                errors.append("\(t.original.lastPathComponent): \(error.localizedDescription)")
            }
        }
        FileOperations.shared.registerUndo(String(localized: "Renomear"), steps)
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
        reload()
        selection = renamed
        if !errors.isEmpty { alertMessage = errors.joined(separator: "\n") }
    }

    /// Move para a Lixeira (não exclui definitivamente).
    func trash(_ urls: Set<URL>, confirmed: Bool = false) {
        guard !urls.isEmpty else { return }
        if AppSettings.confirmTrash && !confirmed {
            confirmTrashURLs = urls
            return
        }
        if urls.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == Self.trashURL }) {
            confirmPermanentDelete = urls
            return
        }
        var steps: [UndoStep] = []
        for url in urls {
            do {
                var trashed: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &trashed)
                if let trashed { steps.append(.moved(from: url, to: trashed as URL)) }
            } catch {
                alertMessage = error.localizedDescription
            }
        }
        FileOperations.shared.registerUndo(String(localized: "Excluir"), steps)
        selection.subtract(urls)
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
    }

    func selectAll() {
        selection = Set(displayItems.map(\.id))
    }

    /// Clique num ícone: ⌘ alterna, sem modificador seleciona só ele.
    func click(_ url: URL) {
        if NSEvent.modifierFlags.contains(.command) {
            if selection.contains(url) { selection.remove(url) } else { selection.insert(url) }
        } else {
            selection = [url]
        }
    }
}

/// Itens mostrados na janela "Propriedades".
struct PropertiesTarget: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Itens do "Renomear vários".
struct BatchRenameTarget: Identifiable {
    let id = UUID()
    let items: [FileItem]
}
