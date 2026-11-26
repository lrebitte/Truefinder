import AppKit

struct RecentItem: Identifiable, Hashable {
    let url: URL
    let date: Date
    var id: URL { url }
}

/// Arquivos usados recentemente: os abertos pelo Truefinder + os que o macOS registra
/// (Spotlight, "kMDItemLastUsedDate"), como a seção Recentes da Mesa de trabalho do Windows 11.
/// Enquanto a Mesa de trabalho está aberto, a consulta fica ao vivo: qualquer arquivo aberto em
/// qualquer app aparece na hora, e o que é apagado/movido some da lista.
@MainActor
final class RecentFiles: ObservableObject {
    static let shared = RecentFiles()

    @Published private(set) var items: [RecentItem] = []
    @Published private(set) var loading = false

    private static let key = "recentOpened"
    /// Privacidade: mostrar e registrar arquivos recentes (Configurações → Geral → Privacidade).
    static let enabledKey = "showRecents"
    /// "Limpar Recentes": tudo usado até este momento deixa de aparecer.
    private static let clearedAtKey = "recentsClearedAt"
    nonisolated static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    private var history: [String: Date]
    private var spotlight: [String: Date] = [:]
    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var viewers = 0
    private var pendingRebuild: DispatchWorkItem?

    private init() {
        history = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Date] ?? [:]
        let center = NotificationCenter.default
        // Arquivos copiados, movidos, renomeados ou excluídos pelo Truefinder.
        observers.append(center.addObserver(forName: .truefinderFilesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRebuild() }
        })
        // Voltou ao Truefinder vindo de outro app.
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRebuild() }
        })
    }

    // MARK: Ao vivo enquanto a Mesa de trabalho está visível

    func startWatching() {
        guard Self.isEnabled else { return }
        viewers += 1
        if query == nil { startQuery() } else { scheduleRebuild() }
    }

    func stopWatching() {
        viewers = max(0, viewers - 1)
        guard viewers == 0 else { return }
        query?.stop()
        query = nil
    }

    private func startQuery() {
        if items.isEmpty { loading = true }
        let q = NSMetadataQuery()
        q.predicate = NSPredicate(fromMetadataQueryString:
            "kMDItemLastUsedDate >= $time.today(-30) && kMDItemContentType != \"public.folder\"")
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        q.notificationBatchingInterval = 0.5
        let center = NotificationCenter.default
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(center.addObserver(forName: name, object: q, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.collect(q) }
            })
        }
        query = q
        if !q.start() {
            query = nil
            rebuild()
        }
    }

    private func collect(_ q: NSMetadataQuery) {
        guard q === query else { return }
        q.disableUpdates()
        var found: [String: Date] = [:]
        for i in 0..<min(q.resultCount, 300) {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let date = item.value(forAttribute: NSMetadataItemLastUsedDateKey) as? Date else { continue }
            found[path] = date
        }
        q.enableUpdates()
        spotlight = found
        rebuild()
    }

    // MARK: Registro e montagem da lista

    /// Chamado sempre que um arquivo é aberto pelo Truefinder: aparece no topo na hora.
    func record(_ url: URL) {
        guard Self.isEnabled else { return }   // com Recentes desligado, nada é registrado
        history[url.path] = Date()
        if history.count > 150 {
            for (path, _) in history.sorted(by: { $0.value < $1.value }).prefix(history.count - 150) {
                history.removeValue(forKey: path)
            }
        }
        UserDefaults.standard.set(history, forKey: Self.key)
        rebuild()
    }

    /// Apaga o histórico do Truefinder e esconde o que o macOS registrou até agora.
    func clearAll() {
        history = [:]
        spotlight = [:]
        UserDefaults.standard.set(history, forKey: Self.key)
        UserDefaults.standard.set(Date(), forKey: Self.clearedAtKey)
        items = []
    }

    /// Desliga os Recentes: para de registrar e de consultar o macOS.
    func disable() {
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        query?.stop()
        query = nil
        viewers = 0
        items = []
    }

    func remove(_ url: URL) {
        history.removeValue(forKey: url.path)
        spotlight.removeValue(forKey: url.path)
        UserDefaults.standard.set(history, forKey: Self.key)
        items.removeAll { $0.url == url }
    }

    /// Força uma nova leitura.
    func refresh() {
        if query == nil { startQuery() } else { rebuild() }
    }

    private func scheduleRebuild() {
        pendingRebuild?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.rebuild() } }
        pendingRebuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func rebuild() {
        var merged = spotlight
        for (path, date) in history { merged[path] = max(merged[path] ?? .distantPast, date) }
        if let clearedAt = UserDefaults.standard.object(forKey: Self.clearedAtKey) as? Date {
            merged = merged.filter { $0.value > clearedAt }
        }
        let fm = FileManager.default
        let list = merged
            .filter { path, _ in
                // Esconde arquivos internos (Biblioteca, ocultos, apps) e os que não existem mais.
                !path.contains("/Library/") && !path.contains("/.") && !path.hasSuffix(".app")
                    && fm.fileExists(atPath: path)
            }
            .map { RecentItem(url: URL(fileURLWithPath: $0.key), date: $0.value) }
            .sorted { $0.date > $1.date }
            .prefix(60)
        let newItems = Array(list)
        if newItems != items { items = newItems }
        loading = false
    }
}
