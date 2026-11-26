import Foundation

/// Executa uma pesquisa com duas fontes, como o Windows faz com e sem índice:
/// 1. Spotlight (índice do macOS): rápido, encontra pelo nome e pelo CONTEÚDO dos arquivos.
/// 2. Varredura do disco: encontra pelo nome em locais que o Spotlight não indexa (discos externos, pastas excluídas).
/// Os resultados chegam aos poucos, enquanto a pesquisa continua.
@MainActor
final class SearchEngine {
    nonisolated static let maxResults = 5000

    var onResults: (([FileItem]) -> Void)?
    var onFinished: (() -> Void)?

    private var metadataQuery: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var scanTask: Task<Void, Never>?
    private var processed = 0
    private var pending = 0
    /// Muda a cada pesquisa nova: resultados atrasados da pesquisa anterior são descartados.
    private var generation = 0
    /// Lotes do Spotlight sendo preparados fora da tela, em fila (para terminar na ordem).
    private var spotlightChain: Task<Void, Never>?

    private var query = SearchQuery()
    private var root = URL(fileURLWithPath: "/")
    private var includeSubfolders = true
    private var showHidden = false
    private var includeContents = true

    func start(_ query: SearchQuery, in root: URL, includeSubfolders: Bool, includeContents: Bool, showHidden: Bool) {
        stop()
        self.query = query
        self.root = root.standardizedFileURL
        self.includeSubfolders = includeSubfolders
        self.showHidden = showHidden
        self.includeContents = includeContents
        processed = 0
        pending = 0
        generation += 1
        spotlightChain = nil

        startSpotlight(includeContents: includeContents)
        startScan()
    }

    func stop() {
        generation += 1
        spotlightChain = nil
        metadataQuery?.stop()
        metadataQuery = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        scanTask?.cancel()
        scanTask = nil
        pending = 0
    }

    private func finishOne() {
        pending -= 1
        if pending <= 0 {
            pending = 0
            onFinished?()
        }
    }

    // MARK: - Spotlight

    private func startSpotlight(includeContents: Bool) {
        let text = query.spotlightQueryString(includeContents: includeContents)
        guard let predicate = NSPredicate(fromMetadataQueryString: text) else { return }
        let mq = NSMetadataQuery()
        mq.predicate = predicate
        mq.searchScopes = [root]
        mq.notificationBatchingInterval = 0.25

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .NSMetadataQueryGatheringProgress, object: mq, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.collectSpotlight(final: false) }
        })
        observers.append(nc.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: mq, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.collectSpotlight(final: true) }
        })

        metadataQuery = mq
        pending += 1
        if !mq.start() {
            metadataQuery = nil
            finishOne()
        }
    }

    /// Pega só os caminhos aqui (rápido); ler cada arquivo e filtrar acontece fora da thread da tela,
    /// para a animação e a lista não travarem com milhares de resultados.
    private func collectSpotlight(final: Bool) {
        guard let mq = metadataQuery else { return }
        mq.disableUpdates()
        let count = mq.resultCount
        var paths: [String] = []
        if processed < count {
            paths.reserveCapacity(count - processed)
            for i in processed..<count {
                if let result = mq.result(at: i) as? NSMetadataItem,
                   let path = result.value(forAttribute: NSMetadataItemPathKey) as? String {
                    paths.append(path)
                }
            }
            processed = count
        }
        mq.enableUpdates()
        let reachedLimit = processed >= Self.maxResults
        if final || reachedLimit {
            mq.stop()
            metadataQuery = nil
        }

        let gen = generation
        let query = query, root = root, sub = includeSubfolders, hidden = showHidden, contents = includeContents
        let previous = spotlightChain
        spotlightChain = Task.detached(priority: .userInitiated) { [weak self] in
            await previous?.value
            var batch: [FileItem] = []
            for path in paths {
                let url = URL(fileURLWithPath: path)
                guard Self.accepts(url, root: root, includeSubfolders: sub, showHidden: hidden),
                      query.acceptsSpotlightResult(name: url.lastPathComponent, includeContents: contents),
                      var item = FileItem(url: url), query.matchesFilters(item) else { continue }
                item.relevance = query.relevance(of: item.name)
                batch.append(item)
            }
            let ready = batch
            await MainActor.run {
                guard let self, self.generation == gen else { return }
                if !ready.isEmpty { self.onResults?(ready) }
                if final || reachedLimit { self.finishOne() }
            }
        }
    }

    /// Respeita "subpastas" e "itens ocultos" para resultados do Spotlight.
    nonisolated private static func accepts(_ url: URL, root: URL, includeSubfolders: Bool, showHidden: Bool) -> Bool {
        let url = url.standardizedFileURL
        if url == root { return false }
        if !includeSubfolders && url.deletingLastPathComponent() != root { return false }
        if !showHidden {
            let relative = url.path.dropFirst(root.path.count)
            if relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { return false }
        }
        return true
    }

    // MARK: - Varredura do disco

    private func startScan() {
        pending += 1
        let query = query, root = root, sub = includeSubfolders, hidden = showHidden
        let gen = generation
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            await Self.scan(root: root, query: query, includeSubfolders: sub, showHidden: hidden) { batch in
                await MainActor.run {
                    guard let self, self.generation == gen else { return }
                    self.onResults?(batch)
                }
            }
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self, self.generation == gen else { return }
                self.finishOne()
            }
        }
    }

    nonisolated private static func scan(root: URL, query: SearchQuery, includeSubfolders: Bool, showHidden: Bool,
                                         deliver: @escaping ([FileItem]) async -> Void) async {
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        if !includeSubfolders { options.insert(.skipsSubdirectoryDescendants) }
        guard let enumerator = FileManager.default.enumerator(at: root,
                                                              includingPropertiesForKeys: FileItem.resourceKeys,
                                                              options: options,
                                                              errorHandler: { _, _ in true }) else { return }
        // Evita varrer o mesmo disco duas vezes pelos atalhos internos do sistema.
        let skipped: Set<String> = ["/System/Volumes", "/Volumes", "/private/var/vm", "/dev"]

        var batch: [FileItem] = []
        var found = 0
        var lastDelivery = Date()
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return }
            if skipped.contains(url.path) { enumerator.skipDescendants(); continue }
            if query.hasTerms && !query.nameMatchesTerms(url.lastPathComponent) { continue }
            guard var item = FileItem(url: url), query.matchesFilters(item) else { continue }
            item.relevance = query.relevance(of: item.name)
            batch.append(item)
            found += 1
            if found >= maxResults { break }
            if batch.count >= 200 || Date().timeIntervalSince(lastDelivery) > 0.3 {
                await deliver(batch)
                batch = []
                lastDelivery = Date()
            }
        }
        if !batch.isEmpty && !Task.isCancelled { await deliver(batch) }
    }
}
