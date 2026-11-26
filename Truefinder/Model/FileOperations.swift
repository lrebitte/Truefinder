import AppKit
import Darwin

extension Notification.Name {
    /// Avisado depois de copiar, mover, excluir ou desfazer, para as abas recarregarem.
    static let truefinderFilesChanged = Notification.Name("TruefinderFilesChanged")
}

// MARK: - Conflitos de nome

enum ConflictChoice {
    case replace, skip, keepBoth, cancel
}

/// Pergunta mostrada quando já existe um item com o mesmo nome no destino (como no Windows).
struct ConflictRequest: Identifiable {
    let id = UUID()
    /// Aba que pediu a operação: só ela mostra a pergunta.
    let ownerID: UUID
    let names: [String]
    let folderName: String
    let resolve: (ConflictChoice) -> Void

    var message: String {
        let list = names.prefix(5).map { "• \($0)" }.joined(separator: "\n")
        let more = names.count > 5 ? "\n" + String(localized: "… e mais \(names.count - 5)") : ""
        let head = names.count == 1
            ? String(localized: "O destino “\(folderName)” já tem um item chamado:")
            : String(localized: "O destino “\(folderName)” já tem \(names.count) itens com estes nomes:")
        return "\(head)\n\n\(list)\(more)"
    }
}

// MARK: - Cancelamento e progresso

/// Sinal de cancelamento lido pela thread de cópia.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func cancel() { lock.lock(); value = true; lock.unlock() }
}

/// Uma operação em andamento (janela de progresso, como "Copiando 3 itens" do Windows).
@MainActor
final class FileJob: ObservableObject, Identifiable {
    let id = UUID()
    let title: String
    let totalBytes: Int64
    let startDate = Date()
    let cancelFlag = CancelFlag()
    @Published var completedBytes: Int64 = 0
    @Published var currentName = ""
    @Published var isVisible = false

    init(title: String, totalBytes: Int64) {
        self.title = title
        self.totalBytes = totalBytes
    }

    var fraction: Double {
        totalBytes > 0 ? min(1, Double(completedBytes) / Double(totalBytes)) : 0
    }

    var detail: String {
        let elapsed = Date().timeIntervalSince(startDate)
        let done = Formatters.size(completedBytes)
        let total = Formatters.size(totalBytes)
        var parts = [String(localized: "\(done) de \(total)")]
        if elapsed > 1, completedBytes > 0 {
            let speed = Double(completedBytes) / elapsed
            let speedText = Formatters.size(Int64(speed))
            parts.append(String(localized: "\(speedText)/s"))
            let remaining = Double(totalBytes - completedBytes) / speed
            if remaining.isFinite, remaining > 1 {
                let durationText = Self.duration(remaining)
                parts.append(String(localized: "restam \(durationText)"))
            }
        }
        return parts.joined(separator: " — ")
    }

    private static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        if s < 60 { return String(localized: "\(s) s") }
        if s < 3600 { return String(localized: "\(s / 60) min \(s % 60) s") }
        return String(localized: "\(s / 3600) h \((s % 3600) / 60) min")
    }

    func cancel() { cancelFlag.cancel() }
}

/// Contexto passado ao callback em C do copyfile.
private final class CopyProgress: @unchecked Sendable {
    let flag: CancelFlag
    let report: @Sendable (Int64, String) -> Void
    var itemBase: Int64 = 0      // bytes dos itens de nível superior já terminados
    var finishedInItem: Int64 = 0 // arquivos já terminados dentro do item atual (pastas)
    var currentFileSize: Int64 = 0
    var current: Int64 = 0
    var currentName = ""
    private var lastReport = Date.distantPast

    init(flag: CancelFlag, report: @escaping @Sendable (Int64, String) -> Void) {
        self.flag = flag
        self.report = report
    }

    func maybeReport(force: Bool = false) {
        let now = Date()
        guard force || now.timeIntervalSince(lastReport) > 0.1 else { return }
        lastReport = now
        report(itemBase + finishedInItem + current, currentName)
    }
}

/// Recebe o andamento do copyfile: tamanho de cada arquivo e bytes copiados.
private let copyCallback: copyfile_callback_t = { what, stage, state, src, _, ctx in
    guard let ctx else { return Int32(COPYFILE_CONTINUE) }
    let p = Unmanaged<CopyProgress>.fromOpaque(ctx).takeUnretainedValue()
    if p.flag.isCancelled { return Int32(COPYFILE_QUIT) }

    if what == Int32(COPYFILE_RECURSE_FILE) {
        if stage == Int32(COPYFILE_START), let src {
            var st = stat()
            p.currentFileSize = lstat(src, &st) == 0 ? Int64(st.st_size) : 0
            p.current = 0
            p.currentName = (String(cString: src) as NSString).lastPathComponent
        } else if stage == Int32(COPYFILE_FINISH) {
            p.finishedInItem += p.currentFileSize
            p.current = 0
            p.currentFileSize = 0
            p.maybeReport()
        }
    } else if what == Int32(COPYFILE_COPY_DATA), stage == Int32(COPYFILE_PROGRESS), let state {
        var copied: off_t = 0
        copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
        p.current = Int64(copied)
        p.maybeReport()
    }
    return Int32(COPYFILE_CONTINUE)
}

// MARK: - Desfazer

enum UndoStep {
    /// Um item foi de `from` para `to` (mover, renomear, mandar para a Lixeira). Desfazer: volta.
    case moved(from: URL, to: URL)
    /// Um item foi criado (nova pasta, cópia, ZIP). Desfazer: vai para a Lixeira.
    case created(URL)
}

struct UndoAction {
    let title: String
    let steps: [UndoStep]
}

// MARK: - Operações de arquivo

/// Cópias, movimentações com progresso, conflitos de nome e o histórico do Desfazer (⌘Z).
@MainActor
final class FileOperations: ObservableObject {
    static let shared = FileOperations()

    @Published private(set) var jobs: [FileJob] = []
    @Published var conflict: ConflictRequest?
    @Published private(set) var undoStack: [UndoAction] = []

    private let fm = FileManager.default

    var undoTitle: String {
        undoStack.last.map { String(localized: "Desfazer \($0.title)") } ?? String(localized: "Desfazer")
    }

    // MARK: Copiar e mover

    private struct Plan {
        let source: URL
        var destination: URL
        var replace = false
        let conflict: Bool
    }

    /// Copia ou move itens para uma pasta. Pergunta o que fazer quando o nome já existe,
    /// mostra o progresso nas operações demoradas e registra o Desfazer.
    func transfer(_ sources: [URL], into folder: URL, move: Bool, owner: UUID) async -> (done: Set<URL>, errors: [String]) {
        let folder = folder.standardizedFileURL
        var plans: [Plan] = []
        for source in sources.map(\.standardizedFileURL) {
            let sameFolder = source.deletingLastPathComponent() == folder
            if sameFolder {
                if move { continue } // já está aqui
                plans.append(Plan(source: source, destination: Self.copyName(in: folder, for: source.lastPathComponent), conflict: false))
            } else {
                let destination = folder.appendingPathComponent(source.lastPathComponent)
                plans.append(Plan(source: source, destination: destination, conflict: fm.fileExists(atPath: destination.path)))
            }
        }

        let conflicting = plans.filter(\.conflict)
        if !conflicting.isEmpty {
            let choice = await ask(ConflictRequest(ownerID: owner,
                                                   names: conflicting.map { $0.source.lastPathComponent },
                                                   folderName: fm.displayName(atPath: folder.path),
                                                   resolve: { _ in }))
            switch choice {
            case .cancel: return ([], [])
            case .skip: plans.removeAll(where: \.conflict)
            case .replace:
                for i in plans.indices where plans[i].conflict { plans[i].replace = true }
            case .keepBoth:
                for i in plans.indices where plans[i].conflict {
                    plans[i].destination = Self.numberedName(in: folder, for: plans[i].source.lastPathComponent)
                }
            }
        }
        guard !plans.isEmpty else { return ([], []) }

        var steps: [UndoStep] = []
        var done = Set<URL>()
        var errors: [String] = []

        // Mover no mesmo disco é instantâneo: só renomeia.
        var slow: [Plan] = []
        for plan in plans {
            if move && Self.sameVolume(plan.source, folder) {
                do {
                    if plan.replace { try trashExisting(plan.destination, steps: &steps) }
                    try fm.moveItem(at: plan.source, to: plan.destination)
                    steps.append(.moved(from: plan.source, to: plan.destination))
                    done.insert(plan.destination)
                } catch {
                    errors.append(error.localizedDescription)
                }
            } else {
                slow.append(plan)
            }
        }

        if !slow.isEmpty {
            // Itens substituídos vão para a Lixeira antes de copiar (dá para desfazer).
            for plan in slow where plan.replace {
                do { try trashExisting(plan.destination, steps: &steps) } catch { errors.append(error.localizedDescription) }
            }
            let result = await runCopy(slow, into: folder, move: move)
            for (plan, error) in result {
                if let error {
                    errors.append(error)
                } else {
                    done.insert(plan.destination)
                    steps.append(move ? .moved(from: plan.source, to: plan.destination) : .created(plan.destination))
                }
            }
        }

        registerUndo(move ? String(localized: "Mover") : String(localized: "Copiar"), steps)
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
        return (done, errors)
    }

    private func ask(_ request: ConflictRequest) async -> ConflictChoice {
        await withCheckedContinuation { continuation in
            conflict = ConflictRequest(ownerID: request.ownerID, names: request.names, folderName: request.folderName) { [weak self] choice in
                self?.conflict = nil
                continuation.resume(returning: choice)
            }
        }
    }

    private func trashExisting(_ url: URL, steps: inout [UndoStep]) throws {
        var trashed: NSURL?
        try fm.trashItem(at: url, resultingItemURL: &trashed)
        if let trashed { steps.append(.moved(from: url, to: trashed as URL)) }
    }

    /// Copia (ou move entre discos) em segundo plano, com progresso e cancelamento.
    private func runCopy(_ plans: [Plan], into folder: URL, move: Bool) async -> [(Plan, String?)] {
        let sizes = await Task.detached { plans.map { Self.totalSize(of: $0.source) } }.value
        let total = sizes.reduce(0, +)
        let destinationName = fm.displayName(atPath: folder.path)
        let title: String
        if plans.count == 1 {
            let name = plans[0].source.lastPathComponent
            title = move ? String(localized: "Movendo “\(name)” para \(destinationName)")
                         : String(localized: "Copiando “\(name)” para \(destinationName)")
        } else {
            title = move ? String(localized: "Movendo \(plans.count) itens para \(destinationName)")
                         : String(localized: "Copiando \(plans.count) itens para \(destinationName)")
        }
        let job = FileJob(title: title, totalBytes: total)
        jobs.append(job)
        // Só mostra a janela de progresso se demorar mais que meio segundo.
        Task { [weak job] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            job?.isVisible = true
        }

        let flag = job.cancelFlag
        let pairs = plans.map { ($0.source, $0.destination) }
        let results: [String?] = await Task.detached(priority: .userInitiated) {
            let progress = CopyProgress(flag: flag) { [weak job] bytes, name in
                Task { @MainActor in
                    job?.completedBytes = bytes
                    job?.currentName = name
                }
            }
            var results: [String?] = []
            for (index, (source, destination)) in pairs.enumerated() {
                if flag.isCancelled { results.append(String(localized: "Operação cancelada.")); continue }
                progress.finishedInItem = 0
                progress.current = 0
                progress.currentName = source.lastPathComponent
                let error = Self.copyItem(source, to: destination, progress: progress)
                if error == nil && move {
                    try? FileManager().removeItem(at: source)
                }
                if error != nil {
                    // Remove o que ficou pela metade, como o Windows faz ao cancelar.
                    try? FileManager().removeItem(at: destination)
                }
                results.append(error)
                progress.itemBase += sizes[index]
                progress.maybeReport(force: true)
            }
            return results
        }.value

        jobs.removeAll { $0.id == job.id }
        return Array(zip(plans, results))
    }

    nonisolated private static func copyItem(_ source: URL, to destination: URL, progress: CopyProgress) -> String? {
        guard let state = copyfile_state_alloc() else { return String(localized: "Não foi possível iniciar a cópia.") }
        defer { copyfile_state_free(state) }
        let context = Unmanaged.passUnretained(progress).toOpaque()
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), context)
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW_SRC | COPYFILE_EXCL)
        let result = copyfile(source.path, destination.path, state, flags)
        if result == 0 { return nil }
        if progress.flag.isCancelled || errno == ECANCELED { return String(localized: "Operação cancelada.") }
        let message = String(cString: strerror(errno))
        return String(localized: "Não foi possível copiar “\(source.lastPathComponent)”: \(message)")
    }

    nonisolated private static func totalSize(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey]
        let values = try? url.resourceValues(forKeys: Set(keys))
        guard values?.isDirectory == true, values?.isSymbolicLink != true else {
            return Int64(values?.fileSize ?? 0)
        }
        var total: Int64 = 0
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [])
        while let child = enumerator?.nextObject() as? URL {
            total += Int64((try? child.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    nonisolated static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let va = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let vb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let va, let vb else { return false }
        return va.isEqual(vb)
    }

    /// Colar na mesma pasta: "arquivo - Cópia.txt", "arquivo - Cópia (2).txt"…
    nonisolated static func copyName(in folder: URL, for name: String) -> URL {
        uniqueName(in: folder, for: name) { $0 == 1 ? String(localized: " - Cópia") : String(localized: " - Cópia (\($0))") }
    }

    /// "Manter ambos": "arquivo (2).txt", "arquivo (3).txt"…
    nonisolated static func numberedName(in folder: URL, for name: String) -> URL {
        uniqueName(in: folder, for: name) { " (\($0 + 1))" }
    }

    nonisolated private static func uniqueName(in folder: URL, for name: String, suffix: (Int) -> String) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 1
        repeat {
            candidate = folder.appendingPathComponent(base + suffix(n) + (ext.isEmpty ? "" : ".\(ext)"))
            n += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }

    // MARK: Desfazer

    func registerUndo(_ title: String, _ steps: [UndoStep]) {
        guard !steps.isEmpty else { return }
        undoStack.append(UndoAction(title: title, steps: steps))
        if undoStack.count > 100 { undoStack.removeFirst() }
    }

    /// ⌘Z: desfaz a última operação de arquivo, em qualquer aba ou janela.
    func undo() {
        guard let action = undoStack.popLast() else { NSSound.beep(); return }
        var errors: [String] = []
        for step in action.steps.reversed() {
            do {
                switch step {
                case let .moved(from, to):
                    if fm.fileExists(atPath: from.path) {
                        throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: from.path])
                    }
                    try fm.moveItem(at: to, to: from)
                case let .created(url):
                    if fm.fileExists(atPath: url.path) { try fm.trashItem(at: url, resultingItemURL: nil) }
                }
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        NotificationCenter.default.post(name: .truefinderFilesChanged, object: nil)
        if !errors.isEmpty {
            let alert = NSAlert()
            alert.messageText = String(localized: "Não foi possível desfazer \(action.title.lowercased()) completamente.")
            alert.informativeText = errors.joined(separator: "\n")
            alert.runModal()
        }
    }
}
