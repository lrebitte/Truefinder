import Charts
import SwiftUI

/// Tela "Uso do disco": quanto cada disco tem livre, quais pastas e arquivos ocupam mais e por tipo.
struct DiskUsageView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject var usage: DiskUsageModel
    @State private var confirmTrash: Set<URL>?
    @State private var errorMessage: String?
    /// Itens selecionados (clique seleciona, ⌘+clique soma) e o tamanho de cada um.
    @State private var selection: [URL: Int64] = [:]
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let result = usage.result {
                // Mostra o último resultado na hora; se estiver atualizando, avisa numa faixa.
                if usage.state == .scanning { refreshBanner }
                results(result)
            } else if usage.state == .scanning {
                scanning
            } else {
                idle
            }
        }
        .background(Theme.content)
        // Delete (⌫) ou ⌘⌫ manda a seleção para a Lixeira (com confirmação).
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onDeleteCommand { askTrash() }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard !selection.isEmpty else { return .ignored }
            askTrash()
            return .handled
        }
        .onKeyPress(.escape) { selection.removeAll(); return .handled }
        .confirmationDialog("Mover para a Lixeira?",
                            isPresented: Binding(get: { confirmTrash != nil }, set: { if !$0 { confirmTrash = nil } }),
                            presenting: confirmTrash) { urls in
            Button(urls.count == 1 ? String(localized: "Mover para a Lixeira") : String(localized: "Mover \(urls.count) itens para a Lixeira"), role: .destructive) {
                var errors: [String] = []
                for url in urls { if let e = usage.trash(url) { errors.append("\(url.lastPathComponent): \(e)") } }
                selection = selection.filter { !urls.contains($0.key) }
                errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
                confirmTrash = nil
            }
            Button("Cancelar", role: .cancel) { confirmTrash = nil }
        } message: { urls in
            let total = urls.compactMap { selection[$0] }.reduce(0, +)
            let what = urls.count == 1 ? String(localized: "“\(urls.first!.lastPathComponent)”") : String(localized: "\(urls.count) itens")
            Text(total > 0
                 ? String(localized: "\(what) (\(Formatters.size(total))) vão para a Lixeira. O espaço só é liberado de verdade quando a Lixeira for esvaziada. Dá para desfazer com ⌘Z.")
                 : String(localized: "\(what) vão para a Lixeira. O espaço só é liberado de verdade quando a Lixeira for esvaziada. Dá para desfazer com ⌘Z."))
        }
        .alert("Truefinder", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    // MARK: Cabeçalho: discos e o que analisar

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Uso do disco", systemImage: "chart.pie.fill")
                    .font(.title2.weight(.semibold))
                Spacer()
                Menu {
                    Button("Pasta pessoal") { usage.analyze(FileManager.default.homeDirectoryForCurrentUser) }
                    Button("Pasta atual (\(model.title))") { usage.analyze(model.currentURL) }
                    Divider()
                    ForEach(usage.volumes) { volume in
                        Button("Disco inteiro: \(volume.name)") { usage.analyze(volume.url) }
                    }
                    Divider()
                    Button("Escolher pasta…") { chooseFolder() }
                } label: {
                    Label("Analisar…", systemImage: "scope")
                }
                .fixedSize()
                if usage.state == .done, let date = usage.scannedAt {
                    TimelineView(.everyMinute) { _ in
                        Text("Analisado \(date.formatted(.relative(presentation: .named)))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .help(date.formatted(date: .abbreviated, time: .shortened))
                    Button { usage.start() } label: { Label("Analisar novamente", systemImage: "arrow.clockwise") }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(usage.volumes) { volume in
                        VolumeCard(volume: volume, selected: usage.volumeForRoot?.id == volume.id,
                                   onInfo: { model.diskInfoTarget = DiskInfoTarget(url: volume.url) })
                            .onTapGesture { usage.analyze(volume.url) }
                            .contextMenu {
                                Button("Analisar este disco") { usage.analyze(volume.url) }
                                Button("Detalhes do disco…") { model.diskInfoTarget = DiskInfoTarget(url: volume.url) }
                            }
                            .help("Clique para analisar o disco inteiro")
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.chrome)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = model.currentURL
        panel.prompt = String(localized: "Analisar")
        if panel.runModal() == .OK, let url = panel.url { usage.analyze(url) }
    }

    // MARK: Estados

    private var idle: some View {
        ContentUnavailableView {
            Label("Descubra o que ocupa espaço", systemImage: "chart.pie")
        } description: {
            Text("Escolha um disco acima ou uma pasta em “Analisar…”.")
        } actions: {
            Button("Analisar a pasta pessoal") { usage.analyze(FileManager.default.homeDirectoryForCurrentUser) }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Faixa "Atualizando…" sobre o resultado anterior.
    private var refreshBanner: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Atualizando a análise… \(usage.progress.files.formatted()) arquivos — \(Formatters.size(usage.progress.bytes))")
                .font(.system(size: 12))
                .monospacedDigit()
            Spacer()
            Button("Parar") { usage.cancel() }.controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.08))
    }

    private var scanning: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Analisando \(usage.root.path == "/" ? String(localized: "o disco inteiro") : String(localized: "“\(FileManager.default.displayName(atPath: usage.root.path))”"))…")
                .font(.headline)
            Text("\(usage.progress.files.formatted()) arquivos — \(Formatters.size(usage.progress.bytes))")
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(usage.progress.currentPath)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
            Button("Cancelar") { usage.cancel() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Seleção

    private func select(_ url: URL, size: Int64) {
        focused = true
        if NSEvent.modifierFlags.contains(.command) {
            if selection[url] != nil { selection.removeValue(forKey: url) } else { selection[url] = size }
        } else {
            selection = [url: size]
        }
    }

    private func askTrash(_ url: URL? = nil) {
        if let url, selection[url] == nil { confirmTrash = [url]; return }
        guard !selection.isEmpty else { return }
        confirmTrash = Set(selection.keys)
    }

    /// Barra que aparece com itens selecionados.
    private var actionBar: some View {
        let total = selection.values.reduce(0, +)
        let single = selection.count == 1 ? selection.keys.first : nil
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
            Text(single.map { String(localized: "“\($0.lastPathComponent)”") } ?? String(localized: "\(selection.count) itens selecionados"))
                .lineLimit(1).truncationMode(.middle)
            Text(Formatters.size(total)).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            if let single {
                Button("Abrir") {
                    var isDir: ObjCBool = false
                    if FileManager.default.fileExists(atPath: single.path, isDirectory: &isDir), isDir.boolValue,
                       single.pathExtension.lowercased() != "app" {
                        model.openInNewTab?(single)
                    } else {
                        NSWorkspace.shared.open(single)
                    }
                }
            }
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting(Array(selection.keys)) }
            Button(role: .destructive) { askTrash() } label: { Label("Mover para a Lixeira", systemImage: "trash") }
                .keyboardShortcut(.delete, modifiers: .command)
            Button { selection.removeAll() } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .help("Limpar seleção (Esc)")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Resultados

    private func results(_ result: ScanResult) -> some View {
        HSplitView {
            VStack(spacing: 0) {
                if result.unreadable > 0 { permissionBanner(result) }
                FolderBreakdown(usage: usage, model: model, selection: selection,
                                onSelect: select, onTrash: { askTrash($0) })
            }
            .frame(minWidth: 420)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    CategoryChart(categories: result.categories)
                    LargestFiles(files: result.largestFiles, model: model, selection: selection,
                                 onSelect: select, onTrash: { askTrash($0) })
                    Text("Análise em \(String(format: "%.1f", result.duration)) s. Tamanhos = espaço ocupado no disco.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
            }
            .frame(minWidth: 300, idealWidth: 360, maxWidth: 520)
        }
        .id(usage.revision)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !selection.isEmpty { actionBar }
        }
    }

    /// Aviso sobre pastas que não puderam ser lidas — diz o que fazer em cada situação.
    @ViewBuilder
    private func permissionBanner(_ result: ScanResult) -> some View {
        let hasAccessNow = PermissionsManager.checkFullDiskAccess()
        if !hasAccessNow {
            banner(color: .orange, symbol: "lock.fill",
                   text: String(localized: "\(result.unreadable) pasta(s) não puderam ser lidas por falta de permissão. Ative o Truefinder em Acesso Total ao Disco — se já ativou, reabra o app para valer.")) {
                Button("Abrir Ajustes") { PermissionsManager.shared.openFullDiskAccessSettings() }
                Button("Já ativei — reabrir") { PermissionsManager.shared.relaunch() }
                    .buttonStyle(.borderedProminent)
            }
        } else if !result.fullDiskAccess {
            banner(color: .accentColor, symbol: "arrow.clockwise.circle.fill",
                   text: String(localized: "O Acesso Total ao Disco está ativo, mas esta análise foi feita antes dele. Analise de novo para incluir as pastas protegidas.")) {
                Button("Analisar novamente") { usage.start() }.buttonStyle(.borderedProminent)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                banner(color: .secondary, symbol: "info.circle",
                       text: String(localized: "\(result.unreadable) pasta(s) são protegidas pelo próprio macOS mesmo com Acesso Total ao Disco (dados internos do sistema). Isso é normal e não afeta o total de forma relevante.")) { EmptyView() }
                if !result.unreadablePaths.isEmpty {
                    DisclosureGroup("Ver quais pastas") {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(result.unreadablePaths, id: \.self) { path in
                                Text((path as NSString).abbreviatingWithTildeInPath)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 11))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private func banner<Actions: View>(color: Color, symbol: String, text: String,
                                       @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            actions().controlSize(.small)
        }
        .padding(10)
        .background(color.opacity(0.1))
    }
}

// MARK: - Cartão de disco

private struct VolumeCard: View {
    let volume: VolumeInfo
    let selected: Bool
    var onInfo: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: volume.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                    .foregroundStyle(.secondary)
                Text(volume.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                Button(action: onInfo) { Image(systemName: "info.circle") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Detalhes do disco: marca, modelo, saúde, partições e swap")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(volume.usedFraction > 0.9 ? Color.red : Color.accentColor)
                        .frame(width: geo.size.width * volume.usedFraction)
                }
            }
            .frame(height: 8)
            Text("\(Formatters.size(volume.freeWithPurgeable)) livres de \(Formatters.size(volume.total))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if volume.purgeable > 1_000_000_000 {
                Text("inclui \(Formatters.size(volume.purgeable)) que o macOS libera sozinho")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .frame(width: 240, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.content))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
        .contentShape(Rectangle())
    }
}

// MARK: - Pastas que mais ocupam

private struct FolderBreakdown: View {
    @ObservedObject var usage: DiskUsageModel
    @ObservedObject var model: ExplorerModel
    let selection: [URL: Int64]
    let onSelect: (URL, Int64) -> Void
    let onTrash: (URL) -> Void

    var body: some View {
        if let node = usage.current {
            VStack(spacing: 0) {
                breadcrumb(node)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(node.children) { child in
                            row(child, total: node.size)
                        }
                        if node.otherFilesCount > 0 {
                            otherFilesRow(node)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func breadcrumb(_ node: DiskNode) -> some View {
        HStack(spacing: 2) {
            Button { if let parent = node.parent { usage.current = parent } } label: { Image(systemName: "arrow.up") }
                .buttonStyle(HoverButtonStyle(horizontalPadding: 6))
                .disabled(node.parent == nil)
                .help("Subir um nível")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(node.ancestors) { item in
                        if item !== node.ancestors.first {
                            Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        Button(item.name) { usage.current = item }
                            .buttonStyle(HoverButtonStyle(horizontalPadding: 5))
                    }
                }
            }
            Spacer()
            Text("\(Formatters.size(node.size)) — \(node.fileCount.formatted()) arquivos")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
    }

    private func row(_ node: DiskNode, total: Int64) -> some View {
        let fraction = total > 0 ? Double(node.size) / Double(total) : 0
        return HStack(spacing: 10) {
            Group {
                if node.isDirectory && !node.isPackage {
                    Image(systemName: "folder.fill").resizable().scaledToFit().foregroundStyle(Theme.folder)
                } else {
                    Image(nsImage: IconCache.shared.icon(for: node.url)).resizable()
                }
            }
            .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    if node.canDrill {
                        Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule().fill(barColor(fraction)).frame(width: max(2, geo.size.width * fraction))
                    }
                }
                .frame(height: 6)
            }
            Text(String(format: "%.1f%%", fraction * 100))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
            Text(Formatters.size(node.size))
                .font(.system(size: 12, weight: .medium))
                .frame(width: 80, alignment: .trailing)
            Text(node.isDirectory ? String(localized: "\(node.fileCount.formatted()) arq.") : "")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)
        }
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 5)
            .fill(selection[node.url] != nil ? Color.accentColor.opacity(0.2) : .clear))
        .contentShape(Rectangle())
        .gesture(
            TapGesture(count: 2).onEnded { if node.canDrill { usage.current = node } else { NSWorkspace.shared.open(node.url) } }
                .exclusively(before: TapGesture().onEnded { onSelect(node.url, node.size) })
        )
        .contextMenu { ItemActions(url: node.url, isFolder: node.isDirectory && !node.isPackage, model: model, onTrash: onTrash) }
        .padding(.horizontal, 6)
    }

    private func otherFilesRow(_ node: DiskNode) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.on.doc").frame(width: 20).foregroundStyle(.secondary)
            Text("Outros itens menores (\(node.otherFilesCount.formatted()) arquivos)")
                .foregroundStyle(.secondary)
            Spacer()
            Text(Formatters.size(node.otherFilesSize))
                .font(.system(size: 12, weight: .medium))
                .frame(width: 80, alignment: .trailing)
            Color.clear.frame(width: 80)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
    }

    private func barColor(_ fraction: Double) -> Color {
        fraction > 0.4 ? .red : fraction > 0.15 ? .orange : .accentColor
    }
}

// MARK: - Por tipo

private struct CategoryChart: View {
    let categories: [DiskCategory: Int64]

    private var data: [(category: DiskCategory, size: Int64)] {
        categories.filter { $0.value > 0 }.map { ($0.key, $0.value) }.sorted { $0.size > $1.size }
    }

    var body: some View {
        let total = data.reduce(0) { $0 + $1.size }
        VStack(alignment: .leading, spacing: 10) {
            Text("Por tipo").font(.headline)
            Chart(data, id: \.category) { item in
                SectorMark(angle: .value("Tamanho", item.size), innerRadius: .ratio(0.6), angularInset: 1)
                    .foregroundStyle(item.category.color)
            }
            .chartLegend(.hidden)
            .frame(height: 170)
            .overlay {
                VStack(spacing: 0) {
                    Text(Formatters.size(total)).font(.system(size: 15, weight: .semibold))
                    Text("no total").font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(data, id: \.category) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.category.symbol)
                        .foregroundStyle(item.category.color)
                        .frame(width: 18)
                    Text(item.category.title).font(.system(size: 12))
                    Spacer()
                    Text(Formatters.size(item.size)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                    Text(total > 0 ? String(format: "%.0f%%", Double(item.size) / Double(total) * 100) : "")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
        }
    }
}

// MARK: - Maiores arquivos

private struct LargestFiles: View {
    let files: [LargeFile]
    @ObservedObject var model: ExplorerModel
    let selection: [URL: Int64]
    let onSelect: (URL, Int64) -> Void
    let onTrash: (URL) -> Void
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Maiores arquivos").font(.headline)
            ForEach(files.prefix(showAll ? 100 : 15)) { file in
                HStack(spacing: 8) {
                    Image(nsImage: IconCache.shared.icon(for: file.url)).resizable().frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.url.lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        Text((file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 10)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                    }
                    Spacer()
                    Text(Formatters.size(file.size)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(selection[file.url] != nil ? Color.accentColor.opacity(0.2) : .clear))
                .contentShape(Rectangle())
                .gesture(
                    TapGesture(count: 2).onEnded { model.openInNewTab?(file.url.deletingLastPathComponent()) }
                        .exclusively(before: TapGesture().onEnded { onSelect(file.url, file.size) })
                )
                .contextMenu { ItemActions(url: file.url, isFolder: false, model: model, onTrash: onTrash) }
                .help(file.url.path)
            }
            if files.count > 15 {
                Button(showAll ? String(localized: "Mostrar menos") : String(localized: "Mostrar mais")) { showAll.toggle() }
                    .buttonStyle(.link)
            }
        }
    }
}

/// Ações do clique direito nos itens da análise.
private struct ItemActions: View {
    let url: URL
    let isFolder: Bool
    @ObservedObject var model: ExplorerModel
    let onTrash: (URL) -> Void

    var body: some View {
        if isFolder {
            Button("Abrir em nova aba") { model.openInNewTab?(url) }
        } else {
            Button("Abrir") { NSWorkspace.shared.open(url) }
            Button("Mostrar a pasta em nova aba") { model.openInNewTab?(url.deletingLastPathComponent()) }
        }
        Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Button("Copiar caminho") { model.copyPath([url]) }
        Divider()
        Button("Mover para a Lixeira…", role: .destructive) { onTrash(url) }
    }
}

/// Atalhos para os Ajustes do Sistema.
enum Permissions {
    static func openFullDiskAccessSettings() {
        let urls = ["x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }
}
