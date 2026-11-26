import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Categorias

/// Tipos usados no gráfico "Por tipo".
enum DiskCategory: String, CaseIterable, Identifiable {
    case videos, images, music, documents, apps, archives, developer, caches, trash, other

    var id: Self { self }

    var title: String {
        switch self {
        case .videos: String(localized: "Vídeos")
        case .images: String(localized: "Fotos e imagens")
        case .music: String(localized: "Músicas e áudio")
        case .documents: String(localized: "Documentos")
        case .apps: String(localized: "Apps")
        case .archives: String(localized: "Compactados e instaladores")
        case .developer: String(localized: "Desenvolvimento")
        case .caches: String(localized: "Caches e temporários")
        case .trash: String(localized: "Lixeira")
        case .other: String(localized: "Outros")
        }
    }

    var symbol: String {
        switch self {
        case .videos: "film.fill"
        case .images: "photo.fill"
        case .music: "music.note"
        case .documents: "doc.text.fill"
        case .apps: "app.fill"
        case .archives: "archivebox.fill"
        case .developer: "hammer.fill"
        case .caches: "clock.arrow.circlepath"
        case .trash: "trash.fill"
        case .other: "questionmark.folder.fill"
        }
    }

    var color: Color {
        switch self {
        case .videos: Color(red: 0.55, green: 0.36, blue: 0.96)
        case .images: Color(red: 0.98, green: 0.58, blue: 0.16)
        case .music: Color(red: 0.94, green: 0.30, blue: 0.45)
        case .documents: Color(red: 0.16, green: 0.55, blue: 0.98)
        case .apps: Color(red: 0.20, green: 0.75, blue: 0.45)
        case .archives: Color(red: 0.62, green: 0.48, blue: 0.32)
        case .developer: Color(red: 0.10, green: 0.70, blue: 0.75)
        case .caches: Color(red: 0.85, green: 0.75, blue: 0.20)
        case .trash: Color(red: 0.55, green: 0.55, blue: 0.58)
        case .other: Color(red: 0.72, green: 0.72, blue: 0.76)
        }
    }

    /// Pastas que definem a categoria de tudo o que está dentro delas.
    static func forFolder(named name: String, path: String) -> DiskCategory? {
        switch name {
        case "node_modules", "DerivedData", ".git", "Pods", ".gradle", ".npm", ".cargo", ".rustup",
             "CoreSimulator", ".pnpm-store", "__pycache__", ".venv", "venv", "build", ".build",
             "SourcePackages", "ModuleCache.noindex", "Index.noindex", ".next", ".expo", ".dart_tool",
             "Carthage", "target":
            return .developer
        case ".Trash":
            return .trash
        case "Caches", "tmp", ".cache":
            return .caches
        default:
            break
        }
        if path.hasPrefix("/private/var/folders") { return .caches }
        switch (name as NSString).pathExtension.lowercased() {
        case "app": return .apps
        case "photoslibrary": return .images
        case "musiclibrary", "tvlibrary": return .music
        case "xcarchive", "xcodeproj", "xcworkspace": return .developer
        default: return nil
        }
    }

    static func forExtension(_ ext: String) -> DiskCategory {
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .videos }
        if type.conforms(to: .image) { return .images }
        if type.conforms(to: .audio) { return .music }
        if type.conforms(to: .archive) || type.conforms(to: .diskImage) || ["pkg", "dmg", "iso", "xip"].contains(ext) {
            return .archives
        }
        if type.conforms(to: .pdf) || type.conforms(to: .text) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet) || type.conforms(to: .compositeContent)
            || ["doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "epub"].contains(ext) {
            return type.conforms(to: .sourceCode) ? .developer : .documents
        }
        if type.conforms(to: .sourceCode) { return .developer }
        return .other
    }
}

// MARK: - Árvore de tamanhos

/// Uma pasta (ou um dos maiores arquivos de uma pasta) com o espaço que ocupa no disco.
final class DiskNode: Identifiable, @unchecked Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    weak var parent: DiskNode?
    var size: Int64 = 0
    var fileCount = 0
    /// Subpastas + os maiores arquivos, do maior para o menor.
    var children: [DiskNode] = []
    /// Arquivos pequenos desta pasta, somados numa linha "Outros arquivos".
    var otherFilesSize: Int64 = 0
    var otherFilesCount = 0
    fileprivate var category: DiskCategory?
    fileprivate var pendingFiles: [(URL, Int64)] = []

    init(url: URL, isDirectory: Bool, isPackage: Bool = false, size: Int64 = 0) {
        self.url = url
        self.name = url.path == "/" ? FileManager.default.displayName(atPath: "/") : url.lastPathComponent
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.size = size
        if !isDirectory { fileCount = 1 }
    }

    var canDrill: Bool { isDirectory && (!children.isEmpty || otherFilesCount > 0) }

    /// Caminho dentro da análise (para a barra de navegação).
    var ancestors: [DiskNode] {
        var list: [DiskNode] = []
        var node: DiskNode? = self
        while let n = node { list.insert(n, at: 0); node = n.parent }
        return list
    }

    /// Tira o nó da árvore (foi para a Lixeira) e desconta o espaço das pastas acima.
    func detach() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        var node: DiskNode? = parent
        while let n = node {
            n.size -= size
            n.fileCount -= fileCount
            node = n.parent
        }
    }
}

struct LargeFile: Identifiable, Hashable {
    let url: URL
    let size: Int64
    var id: URL { url }
}

struct ScanResult: @unchecked Sendable {
    let root: DiskNode
    var largestFiles: [LargeFile]
    var categories: [DiskCategory: Int64]
    let unreadable: Int
    let duration: TimeInterval
    /// O app tinha Acesso Total ao Disco quando analisou?
    var fullDiskAccess = false
    /// Algumas das pastas que não puderam ser lidas.
    var unreadablePaths: [String] = []
}

struct ScanProgress: Sendable {
    var files = 0
    var bytes: Int64 = 0
    var currentPath = ""
}

// MARK: - Varredura

/// Contadores compartilhados entre as threads da varredura (para a barra de progresso).
private final class ScanShared: @unchecked Sendable {
    private let lock = NSLock()
    private var state = ScanProgress()
    private var lastReport = Date.distantPast
    private(set) var unreadable = 0
    let report: @Sendable (ScanProgress) -> Void

    init(report: @escaping @Sendable (ScanProgress) -> Void) { self.report = report }

    func add(files: Int, bytes: Int64, path: String?) {
        lock.lock()
        state.files += files
        state.bytes += bytes
        if let path { state.currentPath = path }
        let now = Date()
        let snapshot: ScanProgress? = now.timeIntervalSince(lastReport) > 0.15 ? state : nil
        if snapshot != nil { lastReport = now }
        lock.unlock()
        if let snapshot { report(snapshot) }
    }

    private(set) var unreadablePaths: [String] = []
    func addUnreadable(_ url: URL? = nil) {
        lock.lock()
        unreadable += 1
        if let url, unreadablePaths.count < 60 { unreadablePaths.append(url.path) }
        lock.unlock()
    }
    func flush() { lock.lock(); let s = state; lock.unlock(); report(s) }
}

/// O que cada thread junta enquanto percorre a sua parte.
private struct WorkerResult {
    var categories: [DiskCategory: Int64] = [:]
    var largest: [LargeFile] = []
}

enum DiskScanner {
    static let filesKeptPerFolder = 25
    static let largestFilesKept = 200
    /// Atalhos internos do sistema que apontam para o mesmo disco (evita contar duas vezes).
    static let skipped: Set<String> = ["/System/Volumes", "/Volumes", "/dev", "/net", "/home", "/cores"]

    static let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey,
                                         .linkCountKey, .fileResourceIdentifierKey]

    /// Percorre a pasta inteira somando o espaço ocupado no disco (tamanho alocado, como o Finder).
    /// As subpastas de primeiro nível são lidas em paralelo. Não segue atalhos (links simbólicos).
    static func scan(_ rootURL: URL, cancel: CancelFlag, progress: @escaping @Sendable (ScanProgress) -> Void) -> ScanResult? {
        let start = Date()
        let shared = ScanShared(report: progress)
        let root = DiskNode(url: rootURL, isDirectory: true)
        root.category = DiskCategory.forFolder(named: rootURL.lastPathComponent, path: rootURL.path)

        let keySet = Set(keys)
        var topDirs: [DiskNode] = []
        var rootWork = WorkerResult()
        var extCategory: [String: DiskCategory] = [:]
        let entries = (try? FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: keys, options: [])) ?? []
        for url in entries where !skipped.contains(url.path) {
            guard let v = try? url.resourceValues(forKeys: keySet), v.isSymbolicLink != true else { continue }
            if v.isDirectory == true {
                let node = DiskNode(url: url, isDirectory: true, isPackage: v.isPackage ?? false)
                node.parent = root
                node.category = root.category ?? DiskCategory.forFolder(named: url.lastPathComponent, path: url.path)
                topDirs.append(node)
            } else {
                addFile(url, values: v, to: root, work: &rootWork, extCategory: &extCategory, shared: shared)
            }
        }

        // Cada subpasta do primeiro nível em uma thread.
        let lock = NSLock()
        var results: [WorkerResult] = []
        DispatchQueue.concurrentPerform(iterations: topDirs.count) { i in
            let result = scanSubtree(topDirs[i], cancel: cancel, shared: shared)
            lock.lock(); results.append(result); lock.unlock()
        }
        if cancel.isCancelled { return nil }

        // Junta tudo.
        root.children.append(contentsOf: topDirs)
        for dir in topDirs {
            root.size += dir.size
            root.fileCount += dir.fileCount
        }
        finalizeFiles(of: root)
        var categories = rootWork.categories
        var largest = rootWork.largest
        for r in results {
            categories.merge(r.categories, uniquingKeysWith: +)
            largest += r.largest
        }
        largest.sort { $0.size > $1.size }
        if largest.count > largestFilesKept { largest.removeLast(largest.count - largestFilesKept) }
        shared.flush()
        return ScanResult(root: root, largestFiles: largest, categories: categories,
                          unreadable: shared.unreadable, duration: Date().timeIntervalSince(start),
                          fullDiskAccess: PermissionsManager.checkFullDiskAccess(),
                          unreadablePaths: shared.unreadablePaths)
    }

    /// Varre uma pasta (sequencialmente), montando a árvore embaixo de `top`.
    private static func scanSubtree(_ top: DiskNode, cancel: CancelFlag, shared: ScanShared) -> WorkerResult {
        var work = WorkerResult()
        var extCategory: [String: DiskCategory] = [:]
        var seenLinks = Set<AnyHashable>()
        let keySet = Set(keys)
        var stack = [top]

        func pop() {
            let node = stack.removeLast()
            finalizeFiles(of: node)
            if let parent = stack.last {
                parent.size += node.size
                parent.fileCount += node.fileCount
            }
        }

        guard let enumerator = FileManager.default.enumerator(at: top.url, includingPropertiesForKeys: keys, options: [],
                                                              errorHandler: { url, _ in shared.addUnreadable(url); return true }) else {
            return work
        }
        var files = 0
        var bytes: Int64 = 0
        while let url = enumerator.nextObject() as? URL {
            if cancel.isCancelled { return work }
            while stack.count > enumerator.level { pop() }
            if skipped.contains(url.path) { enumerator.skipDescendants(); continue }
            guard let v = try? url.resourceValues(forKeys: keySet), v.isSymbolicLink != true else { continue }
            let parent = stack[stack.count - 1]

            if v.isDirectory == true {
                let node = DiskNode(url: url, isDirectory: true, isPackage: v.isPackage ?? false)
                node.parent = parent
                node.category = parent.category ?? DiskCategory.forFolder(named: url.lastPathComponent, path: url.path)
                parent.children.append(node)
                stack.append(node)
            } else {
                if (v.linkCount ?? 1) > 1, let id = v.fileResourceIdentifier as? AnyHashable {
                    if !seenLinks.insert(id).inserted { continue } // mesmo arquivo com dois nomes
                }
                let size = addFile(url, values: v, to: parent, work: &work, extCategory: &extCategory, shared: nil)
                files += 1
                bytes += size
                if files >= 500 {
                    shared.add(files: files, bytes: bytes, path: parent.url.path)
                    files = 0
                    bytes = 0
                }
            }
        }
        shared.add(files: files, bytes: bytes, path: nil)
        while stack.count > 1 { pop() }
        finalizeFiles(of: top)
        return work
    }

    @discardableResult
    private static func addFile(_ url: URL, values v: URLResourceValues, to parent: DiskNode, work: inout WorkerResult,
                                extCategory: inout [String: DiskCategory], shared: ScanShared?) -> Int64 {
        let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? v.fileSize ?? 0)
        parent.size += size
        parent.fileCount += 1
        parent.pendingFiles.append((url, size))

        let category: DiskCategory
        if let forced = parent.category {
            category = forced
        } else {
            let ext = url.pathExtension.lowercased()
            if let cached = extCategory[ext] { category = cached } else {
                category = DiskCategory.forExtension(ext)
                extCategory[ext] = category
            }
        }
        work.categories[category, default: 0] += size

        // Mantém só os maiores arquivos (com folga, ordena de vez em quando).
        let threshold = work.largest.count >= largestFilesKept ? work.largest[largestFilesKept - 1].size : 0
        if size > threshold {
            work.largest.append(LargeFile(url: url, size: size))
            if work.largest.count >= largestFilesKept * 2 {
                work.largest.sort { $0.size > $1.size }
                work.largest.removeLast(work.largest.count - largestFilesKept)
            }
        }
        shared?.add(files: 1, bytes: size, path: nil)
        return size
    }

    /// Guarda só os maiores arquivos da pasta; o resto vira a linha "Outros arquivos".
    private static func finalizeFiles(of node: DiskNode) {
        if !node.pendingFiles.isEmpty {
            node.pendingFiles.sort { $0.1 > $1.1 }
            for (url, size) in node.pendingFiles.prefix(filesKeptPerFolder) {
                let file = DiskNode(url: url, isDirectory: false, size: size)
                file.parent = node
                node.children.append(file)
            }
            for (_, size) in node.pendingFiles.dropFirst(filesKeptPerFolder) {
                node.otherFilesSize += size
                node.otherFilesCount += 1
            }
            node.pendingFiles = []
        }
        node.children.sort { $0.size > $1.size }
    }
}

// MARK: - Discos

struct VolumeInfo: Identifiable {
    let url: URL
    let name: String
    let total: Int64
    /// Livre de verdade agora.
    let free: Int64
    /// Livre contando o que o macOS apaga sozinho quando precisa (caches, cópias do iCloud…).
    let freeWithPurgeable: Int64
    let isInternal: Bool
    var id: URL { url }

    var used: Int64 { max(0, total - freeWithPurgeable) }
    var purgeable: Int64 { max(0, freeWithPurgeable - free) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func all() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                                      .volumeAvailableCapacityForImportantUsageKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), let total = v.volumeTotalCapacity, total > 0 else { return nil }
            let free = Int64(v.volumeAvailableCapacity ?? 0)
            return VolumeInfo(url: url.standardizedFileURL,
                              name: v.volumeLocalizedName ?? url.lastPathComponent,
                              total: Int64(total),
                              free: free,
                              freeWithPurgeable: max(free, v.volumeAvailableCapacityForImportantUsage ?? free),
                              isInternal: v.volumeIsInternal ?? false)
        }
    }
}

// MARK: - Estado da tela "Uso do disco"

@MainActor
final class DiskUsageModel: ObservableObject {
    enum State { case idle, scanning, done, cancelled }

    /// Uma análise por vez no app: sair da tela não cancela, e voltar mostra o mesmo resultado.
    static let shared = DiskUsageModel(root: FileManager.default.homeDirectoryForCurrentUser)

    @Published private(set) var root: URL
    @Published private(set) var state: State = .idle
    @Published private(set) var progress = ScanProgress()
    @Published private(set) var result: ScanResult?
    @Published var current: DiskNode?
    @Published private(set) var volumes = VolumeInfo.all()
    /// Quando a análise exibida foi feita (vem do disco se for de outra abertura do app).
    @Published private(set) var scannedAt: Date?
    /// Muda quando a árvore é alterada (itens enviados para a Lixeira).
    @Published private(set) var revision = 0

    private var cancelFlag = CancelFlag()

    init(root: URL) {
        self.root = root.standardizedFileURL
        loadSaved()
    }

    /// Abre a análise de uma pasta: mostra na hora o último resultado guardado; só analisa
    /// de novo se não houver resultado ou se `refresh` for pedido.
    func show(_ url: URL, refresh: Bool = false) {
        let url = url.standardizedFileURL
        if url != root {
            cancelFlag.cancel()
            root = url
            result = nil
            current = nil
            scannedAt = nil
            state = .idle
            loadSaved()
        }
        volumes = VolumeInfo.all()
        if refresh || (result == nil && state != .scanning) { start() }
    }

    /// Compatibilidade com os botões "Analisar…" (sempre faz uma análise nova).
    func analyze(_ url: URL) { show(url, refresh: true) }

    func start() {
        cancelFlag.cancel()
        let flag = CancelFlag()
        cancelFlag = flag
        state = .scanning
        progress = ScanProgress()
        volumes = VolumeInfo.all()
        let root = root
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                DiskScanner.scan(root, cancel: flag) { p in
                    Task { @MainActor [weak self] in
                        guard let self, !flag.isCancelled else { return }
                        self.progress = p
                    }
                }
            }.value
            guard !flag.isCancelled else { return }
            if let result {
                self.result = result
                self.current = result.root
                self.scannedAt = Date()
                self.state = .done
                self.save()
            } else {
                self.state = self.result == nil ? .cancelled : .done
            }
        }
    }

    func cancel() {
        cancelFlag.cancel()
        state = result == nil ? .cancelled : .done
    }

    var volumeForRoot: VolumeInfo? {
        volumes
            .filter { root.path == $0.url.path || root.path.hasPrefix($0.url.path == "/" ? "/" : $0.url.path + "/") }
            .max { $0.url.path.count < $1.url.path.count }
    }

    /// Manda para a Lixeira e tira da análise, sem precisar analisar de novo.
    func trash(_ url: URL) -> String? {
        var trashed: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        } catch {
            return error.localizedDescription
        }
        if let trashed { FileOperations.shared.registerUndo(String(localized: "Excluir"), [.moved(from: url, to: trashed as URL)]) }
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)

        guard var result else { return nil }
        if let node = find(url, in: result.root) {
            if let category = node.isDirectory ? nil : DiskCategory.forExtension(url.pathExtension.lowercased()) {
                result.categories[category, default: 0] -= node.size
            }
            node.detach()
            if current === node { current = node.parent }
        }
        result.largestFiles.removeAll { $0.url == url || $0.url.path.hasPrefix(url.path + "/") }
        self.result = result
        volumes = VolumeInfo.all()
        revision += 1
        save()
        return nil
    }

    private func find(_ url: URL, in node: DiskNode) -> DiskNode? {
        if node.url == url { return node }
        for child in node.children where child.url == url || (child.isDirectory && url.path.hasPrefix(child.url.path + "/")) {
            if let found = find(url, in: child) { return found }
        }
        return nil
    }

    // MARK: Guardar entre aberturas do app

    private func save() {
        guard let result, let scannedAt else { return }
        let snapshot = DiskSnapshot(result: result, date: scannedAt)
        let file = DiskSnapshot.fileURL(for: root)
        Task.detached(priority: .utility) {
            if let data = try? PropertyListEncoder.binary.encode(snapshot) { try? data.write(to: file, options: .atomic) }
        }
    }

    private func loadSaved() {
        guard let data = try? Data(contentsOf: DiskSnapshot.fileURL(for: root)),
              let snapshot = try? PropertyListDecoder().decode(DiskSnapshot.self, from: data) else { return }
        let restored = snapshot.restore()
        result = restored
        current = restored.root
        scannedAt = snapshot.date
        state = .done
    }
}

private extension PropertyListEncoder {
    static var binary: PropertyListEncoder {
        let e = PropertyListEncoder()
        e.outputFormat = .binary
        return e
    }
}

/// Resultado de uma análise guardado em disco (~/Library/Application Support/Truefinder/DiskUsage).
/// Para ficar pequeno, guarda as pastas maiores e os maiores arquivos de cada pasta;
/// o resto entra na linha "Outros itens menores" (os totais continuam exatos).
struct DiskSnapshot: Codable {
    struct Node: Codable {
        let p: String       // caminho
        let d: Bool         // pasta
        let k: Bool         // pacote (.app etc.)
        let s: Int64        // tamanho
        let f: Int          // arquivos
        let os: Int64       // outros (tamanho)
        let oc: Int         // outros (arquivos)
        let c: [Node]
    }

    let date: Date
    let duration: Double
    let unreadable: Int
    let categories: [String: Int64]
    let largest: [String: Int64]
    let tree: Node
    var fda: Bool?
    var unreadablePaths: [String]?

    init(result: ScanResult, date: Date) {
        self.date = date
        self.duration = result.duration
        self.unreadable = result.unreadable
        self.categories = Dictionary(uniqueKeysWithValues: result.categories.map { ($0.key.rawValue, $0.value) })
        self.largest = Dictionary(result.largestFiles.map { ($0.url.path, $0.size) }, uniquingKeysWith: { a, _ in a })
        self.tree = Self.encode(result.root, depth: 0)
        self.fda = result.fullDiskAccess
        self.unreadablePaths = result.unreadablePaths
    }

    private static func encode(_ node: DiskNode, depth: Int) -> Node {
        var kept: [Node] = []
        var otherSize = node.otherFilesSize
        var otherCount = node.otherFilesCount
        var files = 0
        for child in node.children {
            if child.isDirectory {
                if depth < 2 || child.size >= 5_000_000 {
                    kept.append(encode(child, depth: depth + 1))
                } else {
                    otherSize += child.size
                    otherCount += child.fileCount
                }
            } else if files < 15 && (depth < 2 || child.size >= 1_000_000) {
                files += 1
                kept.append(Node(p: child.url.path, d: false, k: false, s: child.size, f: 1, os: 0, oc: 0, c: []))
            } else {
                otherSize += child.size
                otherCount += 1
            }
        }
        return Node(p: node.url.path, d: node.isDirectory, k: node.isPackage, s: node.size, f: node.fileCount,
                    os: otherSize, oc: otherCount, c: kept)
    }

    func restore() -> ScanResult {
        func build(_ n: Node, parent: DiskNode?) -> DiskNode {
            let node = DiskNode(url: URL(fileURLWithPath: n.p), isDirectory: n.d, isPackage: n.k, size: n.s)
            node.fileCount = n.f
            node.otherFilesSize = n.os
            node.otherFilesCount = n.oc
            node.parent = parent
            node.children = n.c.map { build($0, parent: node) }
            return node
        }
        let root = build(tree, parent: nil)
        var cats: [DiskCategory: Int64] = [:]
        for (k, v) in categories { if let c = DiskCategory(rawValue: k) { cats[c] = v } }
        let files = largest.map { LargeFile(url: URL(fileURLWithPath: $0.key), size: $0.value) }.sorted { $0.size > $1.size }
        return ScanResult(root: root, largestFiles: files, categories: cats, unreadable: unreadable, duration: duration,
                          fullDiskAccess: fda ?? false, unreadablePaths: unreadablePaths ?? [])
    }

    static func fileURL(for root: URL) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Truefinder/DiskUsage", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let name = root.path == "/" ? "raiz" : root.path.replacingOccurrences(of: "/", with: "_")
        return base.appendingPathComponent(String(name.suffix(200)) + ".plist")
    }
}
