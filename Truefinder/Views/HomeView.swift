import UniformTypeIdentifiers
import SwiftUI

/// Página "Mesa de trabalho", como no Explorador do Windows 11: Acesso rápido, Favoritos e Recentes.
struct HomeView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject private var quickAccess = QuickAccessStore.shared
    @ObservedObject private var recents = RecentFiles.shared
    @State private var volumes = VolumeInfo.all()
    @AppStorage("homeQuickAccessAsList") private var asList = false
    @State private var dropTargeted = false
    @AppStorage(PermissionsManager.onboardingDoneKey) private var onboardingDone = false
    @AppStorage(RecentFiles.enabledKey) private var showRecents = true
    /// Mesa de trabalho em abas (uma seção por vez) ou tudo numa rolagem.
    @AppStorage("deskLayoutTabs") private var tabsMode = false
    @AppStorage("deskSelectedTab") private var selectedTab = "all"
    @State private var confirmClearRecents = false
    @Environment(\.openWindow) private var openWindow

    /// Antes do assistente de permissões, a Mesa de trabalho não lê arquivos de pastas protegidas
    /// (evita uma fila de avisos do macOS logo na primeira abertura).
    private var canReadRecents: Bool { onboardingDone || PermissionsManager.checkFullDiskAccess() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                if tabsMode { tabBar }
                ForEach(shownKeys, id: \.self) { key in
                    sectionView(key)
                        .padding(6)
                        .modifier(DeskDropTarget(onFiles: { urls in addFiles(urls, to: key) }) { payload in
                            handle(payload, target: key, item: nil)
                        })
                }
            }
            .padding(24)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.content)
        // Arrastar para a Mesa de trabalho: pastas → Acesso rápido, arquivos → Favoritos (como no Windows 11).
        // Usa o formato "arquivo" do macOS (mais confiável para arrastes do Finder e da Mesa do Mac).
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    DispatchQueue.main.async { addToDesk(url) }
                }
            }
            return !providers.isEmpty
        }
        .overlay {
            if dropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.accentColor.opacity(0.08))
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    VStack(spacing: 6) {
                        Image(systemName: "pin.fill").font(.system(size: 28))
                        Text("Solte para adicionar à Mesa de trabalho").font(.headline)
                        Text("Pastas → Acesso rápido · Apps → Apps · Arquivos → Favoritos")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.regularMaterial))
                }
                .padding(10)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.12), value: dropTargeted)
        .onChange(of: onboardingDone) { _, done in if done { recents.startWatching() } }
        .onChange(of: showRecents) { _, on in if on && canReadRecents { recents.startWatching() } }
        .onAppear {
            if canReadRecents { recents.startWatching() }
            volumes = VolumeInfo.all()
        }
        .onDisappear { recents.stopWatching() }
        // Espaço dos discos: após cópias/exclusões, ao conectar/ejetar discos, ao voltar ao app e a cada 5 s.
        .onReceive(NotificationCenter.default.publisher(for: .truefinderFilesChanged)) { _ in volumes = VolumeInfo.all() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            volumes = VolumeInfo.all()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification))) { _ in
            volumes = VolumeInfo.all()
        }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in
            let fresh = VolumeInfo.all()
            if fresh.map(\.freeWithPurgeable) != volumes.map(\.freeWithPurgeable) || fresh.count != volumes.count {
                volumes = fresh
            }
        }
    }

    /// Saudação, data e hora — atualizam sozinhas a cada minuto.
    // MARK: Abas

    private var visibleKeys: [String] {
        quickAccess.sectionOrder.filter { showRecents || $0 != DeskSection.recents.rawValue }
    }

    /// Seções mostradas: todas (rolagem ou aba "Tudo") ou só a aba escolhida.
    private var shownKeys: [String] {
        guard tabsMode, selectedTab != "all", visibleKeys.contains(selectedTab) else { return visibleKeys }
        return [selectedTab]
    }

    private func sectionLook(_ key: String) -> (title: String, symbol: String) {
        if let s = DeskSection(rawValue: key) { return (quickAccess.title(for: key, default: s.title), s.symbol) }
        return (quickAccess.title(for: key, default: String(localized: "Nova seção")), "square.stack.3d.up.fill")
    }

    /// Barra de abas da Mesa de trabalho: clique troca, arraste reordena, solte itens numa aba
    /// para colocá-los naquela seção, clique duplo renomeia.
    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                DeskTabChip(title: String(localized: "Tudo"), symbol: "square.grid.2x2", selected: selectedTab == "all" || !visibleKeys.contains(selectedTab),
                            key: nil, onSelect: { withAnimation(.easeInOut(duration: 0.15)) { selectedTab = "all" } })
                ForEach(visibleKeys, id: \.self) { key in
                    let look = sectionLook(key)
                    DeskTabChip(title: look.title, symbol: look.symbol, selected: selectedTab == key, key: key,
                                onSelect: { withAnimation(.easeInOut(duration: 0.15)) { selectedTab = key } })
                        .modifier(DeskDropTarget(dragPayload: DeskPayload.section(key).string,
                                                 onFiles: { urls in addFiles(urls, to: key) }) { payload in
                            handle(payload, target: key, item: nil)
                        })
                }
                Button {
                    let key = quickAccess.createSection(after: selectedTab == "all" ? visibleKeys.last : selectedTab)
                    withAnimation { selectedTab = key }
                } label: {
                    Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
                }
                .buttonStyle(HoverButtonStyle(horizontalPadding: 0))
                .help("Nova seção")
            }
            .padding(.vertical, 4)
        }
    }

    private var header: some View {
        TimelineView(.everyMinute) { context in
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting(at: context.date)).font(.largeTitle.weight(.semibold))
                    HStack(spacing: 8) {
                        Text(context.date.formatted(date: .complete, time: .omitted).capitalized)
                        Text("·")
                        Text(context.date.formatted(date: .omitted, time: .shortened))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $tabsMode) {
                    Label("Rolagem", systemImage: "list.bullet.below.rectangle").tag(false)
                    Label("Abas", systemImage: "rectangle.split.3x1").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Ver todas as seções numa rolagem ou uma seção por aba")
                Button { withAnimation { let key = quickAccess.createSection(); if tabsMode { selectedTab = key } } } label: {
                    Label("Nova seção", systemImage: "plus.rectangle.on.rectangle")
                }
                .buttonStyle(HoverButtonStyle(horizontalPadding: 8))
                .help("Crie uma seção sua e arraste arquivos, pastas e apps para ela")
            }
        }
    }

    private func greeting(at date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        let period = hour < 5 ? String(localized: "Boa noite") : hour < 12 ? String(localized: "Bom dia") : hour < 18 ? String(localized: "Boa tarde") : String(localized: "Boa noite")
        // Primeiro nome da conta logada no Mac (ex.: "Leonardo Rebitte" → "Leonardo").
        let first = NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
        return first.isEmpty ? period : String(localized: "\(period), \(first)")
    }

    // MARK: Seções

    @ViewBuilder
    private func sectionView(_ key: String) -> some View {
        switch DeskSection(rawValue: key) {
        case .quickAccess: quickAccessSection
        case .apps: appsSection
        case .disks: disksSection
        case .favorites: favoritesSection
        case .recents: recentsSection
        case nil:
            if let custom = quickAccess.customSection(key) { customSectionView(custom) }
        }
    }

    /// Seção criada pelo usuário: aceita arquivos, pastas e apps misturados.
    private func customSectionView(_ section: QuickAccessStore.CustomSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(key: section.key, defaultTitle: section.title, symbol: "square.stack.3d.up.fill") { EmptyView() }
            let items = section.urls.filter { !ItemCheck.isDefinitelyMissing($0) }
            if items.isEmpty {
                Text("Arraste arquivos, pastas ou apps para cá — de qualquer lugar ou de outra seção.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 110), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(items, id: \.self) { url in
                        DeskTile(url: url, onRemove: { withAnimation { quickAccess.removeItem(url, fromSection: section.key) } })
                            .onTapGesture(count: 2) { openDeskItem(url) }
                            .modifier(DeskDropTarget(dragPayload: DeskPayload.item(section.key, url).string,
                                                     onFiles: { urls in
                                                         // Soltar arquivos numa pasta: move para dentro; num app: abre com ele.
                                                         if url.pathExtension.lowercased() == "app" {
                                                             NSWorkspace.shared.open(urls, withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration())
                                                             return true
                                                         }
                                                         if url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                                                             return model.drop(urls, into: url)
                                                         }
                                                         return addFiles(urls, to: section.key)
                                                     }) { payload in
                                handle(payload, target: section.key, item: url)
                            })
                            .contextMenu {
                                Button("Abrir") { openDeskItem(url) }
                                Button("Abrir local") { model.openLocation(url) }
                                Button("Mostrar no Finder") { model.revealInFinder([url]) }
                                Button("Copiar caminho") { model.copyPath([url]) }
                                Divider()
                                Button("Remover da seção") { quickAccess.removeItem(url, fromSection: section.key) }
                            }
                    }
                }
            }
        }
    }

    /// Clique duplo num item de seção: pasta abre no Truefinder, app abre, arquivo abre no app padrão.
    private func openDeskItem(_ url: URL) {
        if url.pathExtension.lowercased() == "app" { launch(url); return }
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath
        if isDir { model.navigate(to: url) } else { openFile(url) }
    }

    /// Itens de fora soltos numa seção.
    @discardableResult
    private func addFiles(_ urls: [URL], to key: String) -> Bool {
        if quickAccess.isCustom(key) {
            urls.forEach { quickAccess.addItem($0, toSection: key) }
        } else {
            urls.forEach(addToDesk)
        }
        return true
    }

    private var quickAccessSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(section: .quickAccess) {
                Button { pinFolder() } label: { Label("Fixar pasta…", systemImage: "pin") }
                    .buttonStyle(HoverButtonStyle(horizontalPadding: 8))
                Picker("", selection: $asList) {
                    Image(systemName: "square.grid.2x2").help("Ícones").tag(false)
                    Image(systemName: "list.bullet").help("Lista").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if quickAccess.pinned.isEmpty {
                Text("Nenhuma pasta fixada. Arraste pastas para cá ou use “Fixar pasta…”.")
                    .foregroundStyle(.secondary)
            } else if asList {
                VStack(spacing: 2) {
                    ForEach(quickAccess.pinned, id: \.self) { url in
                        QuickAccessRow(url: url, look: quickAccess.appearance(for: url),
                                       onRemove: { withAnimation { quickAccess.unpin(url) } })
                            .onTapGesture { model.navigate(to: url) }
                            .modifier(deskItem(.quickAccess, url, onFiles: { model.drop($0, into: url) }))
                            .contextMenu { FolderMenu(model: model, url: url) }
                    }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    ForEach(quickAccess.pinned, id: \.self) { url in
                        FolderCard(url: url, look: quickAccess.appearance(for: url),
                                   onRemove: { withAnimation { quickAccess.unpin(url) } })
                            .onTapGesture { model.navigate(to: url) }
                            .modifier(deskItem(.quickAccess, url, onFiles: { model.drop($0, into: url) }))
                            .contextMenu { FolderMenu(model: model, url: url) }
                    }
                }
            }
        }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(section: .apps) {
                Button { addApps() } label: { Label("Adicionar app…", systemImage: "plus") }
                    .buttonStyle(HoverButtonStyle(horizontalPadding: 8))
            }
            let apps = quickAccess.apps.filter { !ItemCheck.isDefinitelyMissing($0) }
            if apps.isEmpty {
                Text("Arraste aplicativos da pasta Aplicativos para cá ou use “Adicionar app…”. Soltar um arquivo em cima de um app abre o arquivo com ele.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 110), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(apps, id: \.self) { app in
                        AppTile(url: app, onRemove: { withAnimation { quickAccess.removeApp(app) } })
                            .onTapGesture { launch(app) }
                            // Soltar arquivos em cima de um app: abre os arquivos com ele.
                            .modifier(deskItem(.apps, app, onFiles: { files in
                                NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                                return true
                            }))
                            .contextMenu {
                                Button("Abrir") { launch(app) }
                                Button("Mostrar no Finder") { model.revealInFinder([app]) }
                                Divider()
                                Button("Remover da Mesa de trabalho") { quickAccess.removeApp(app) }
                            }
                    }
                }
            }
        }
    }

    private var disksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(section: .disks) { EmptyView() }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                ForEach(volumes) { volume in
                    DriveCard(volume: volume, onInfo: { model.diskInfoTarget = DiskInfoTarget(url: volume.url) })
                        .onTapGesture { model.navigate(to: volume.url) }
                        .contextMenu {
                            Button("Abrir") { model.navigate(to: volume.url) }
                            Button("Analisar uso do disco") { model.openDiskUsage(volume.url) }
                            Button("Detalhes do disco…") { model.diskInfoTarget = DiskInfoTarget(url: volume.url) }
                        }
                }
            }
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(section: .favorites) { EmptyView() }
            if quickAccess.favorites.isEmpty {
                Text("Arraste arquivos para cá para tê-los sempre à mão.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 2) {
                    ForEach(quickAccess.favorites.filter { !ItemCheck.isDefinitelyMissing($0) }, id: \.self) { url in
                        FileRow(url: url, detail: folderText(url), trailing: "",
                                onRemove: { withAnimation { quickAccess.toggleFavorite(url) } })
                            .onTapGesture(count: 2) { openFile(url) }
                            .modifier(deskItem(.favorites, url, onFiles: { urls in urls.forEach(addToDesk); return true }))
                            .contextMenu { fileMenu(url) }
                    }
                }
            }
        }
    }

    private var recentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(section: .recents) {
                // Privacidade: limpar ou ocultar os Recentes.
                Menu {
                    Button("Limpar Recentes…") { confirmClearRecents = true }
                    Button("Ocultar Recentes (e parar de registrar)") {
                        withAnimation { recents.disable(); showRecents = false }
                    }
                    Divider()
                    Text("Para mostrar de novo: Configurações → Geral → Privacidade")
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Privacidade dos Recentes")
                .confirmationDialog("Limpar os Recentes?", isPresented: $confirmClearRecents, titleVisibility: .visible) {
                    Button("Limpar Recentes", role: .destructive) { withAnimation { recents.clearAll() } }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("A lista de arquivos usados recentemente é apagada. Nenhum arquivo é excluído.")
                }
            }
            if !canReadRecents {
                HStack {
                    Text("Os arquivos recentes aparecem depois de configurar as permissões.")
                        .foregroundStyle(.secondary)
                    Button("Configurar…") { openWindow(id: "permissions") }
                }
                .padding(.vertical, 4)
            } else if recents.loading && recents.items.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if recents.items.isEmpty {
                Text("Os arquivos que você abrir aparecerão aqui.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 2) {
                    ForEach(recents.items) { item in
                        FileRow(url: item.url, detail: folderText(item.url),
                                trailing: item.date.formatted(.relative(presentation: .named)),
                                onRemove: { withAnimation { recents.remove(item.url) } })
                            .onTapGesture(count: 2) { openFile(item.url) }
                            .contextMenu {
                                fileMenu(item.url)
                                Button("Adicionar aos Favoritos") { quickAccess.toggleFavorite(item.url) }
                                    .disabled(quickAccess.isFavorite(item.url))
                                Button("Remover dos Recentes") { recents.remove(item.url) }
                            }
                    }
                }
            }
        }
    }

    // MARK: Organizar arrastando

    /// Item que pode ser arrastado para mudar de posição e que também recebe arquivos.
    private func deskItem(_ section: DeskSection, _ url: URL, onFiles: @escaping ([URL]) -> Bool) -> DeskDropTarget {
        DeskDropTarget(dragPayload: DeskPayload.item(section, url).string, onFiles: onFiles) { payload in
            handle(payload, target: section.rawValue, item: url)
        }
    }

    /// Soltou um título de seção ou um item da própria Mesa.
    private func handle(_ payload: DeskPayload, target: String, item: URL?) -> Bool {
        switch payload {
        case .section(let moving):
            withAnimation(.easeInOut(duration: 0.25)) { quickAccess.moveSection(moving, onto: target) }
            return true
        case .item(let source, let url):
            withAnimation(.easeInOut(duration: 0.2)) {
                if source == target {
                    // Mesma seção: muda a posição.
                    if quickAccess.isCustom(target) {
                        quickAccess.reorderItem(url, onto: item, inSection: target)
                    } else if let list = DeskSection(rawValue: target)?.list {
                        if let item { quickAccess.reorder(list, moving: url, onto: item) } else { quickAccess.moveToEnd(list, url) }
                    }
                    return
                }
                // Outra seção: coloca no destino e tira da origem (Favoritos e seções próprias).
                if quickAccess.isCustom(target) {
                    quickAccess.addItem(url, toSection: target)
                    if let item { quickAccess.reorderItem(url, onto: item, inSection: target) }
                } else {
                    quickAccess.addToDesk(url)
                }
                if quickAccess.isCustom(source) {
                    quickAccess.removeItem(url, fromSection: source)
                } else if source == DeskSection.favorites.rawValue, target != DeskSection.favorites.rawValue, quickAccess.isFavorite(url) {
                    quickAccess.toggleFavorite(url)
                }
            }
            return true
        }
    }


    /// Coloca um item arrastado na Mesa de trabalho. Não exige ler o arquivo (pode estar numa pasta
    /// protegida antes de as permissões serem dadas): decide pelo próprio endereço quando preciso.
    private func addToDesk(_ url: URL) { quickAccess.addToDesk(url) }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application, .applicationBundle]
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Adicionar")
        if panel.runModal() == .OK { panel.urls.forEach(quickAccess.addApp) }
    }

    private func launch(_ app: URL) {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private func pinFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Fixar")
        if panel.runModal() == .OK { panel.urls.forEach(quickAccess.pin) }
    }

    private func folderText(_ url: URL) -> String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    private func openFile(_ url: URL) {
        RecentFiles.shared.record(url)
        if model.openMediaInViewer && Media.isMedia(url) {
            model.navigate(to: url.deletingLastPathComponent())
            model.openViewer(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @ViewBuilder
    private func fileMenu(_ url: URL) -> some View {
        Button("Abrir") { openFile(url) }
        Button("Abrir local do arquivo") { model.openLocation(url) }
        Button("Abrir no Terminal") { model.openInTerminal(url) }
        Button(quickAccess.isFavorite(url) ? String(localized: "Remover dos Favoritos") : String(localized: "Adicionar aos Favoritos")) {
            quickAccess.toggleFavorite(url)
        }
        Divider()
        Button("Copiar caminho") { model.copyPath([url]) }
        Button("Mostrar no Finder") { model.revealInFinder([url]) }
    }
}

/// Botão "desafixar/remover" que aparece ao passar o mouse.
private struct RemoveButton: View {
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 15))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Pasta do Acesso rápido em modo lista.
private struct QuickAccessRow: View {
    let url: URL
    let look: (name: String, symbol: String)
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: look.symbol)
                .foregroundStyle(look.symbol == "folder.fill" ? Theme.folder : Color.accentColor)
                .frame(width: 22)
            Text(look.name).font(.system(size: 13)).lineLimit(1)
            Text((url.path as NSString).abbreviatingWithTildeInPath)
                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
            if hover {
                RemoveButton(help: String(localized: "Desafixar do Acesso rápido"), action: onRemove)
            } else {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

private struct FolderCard: View {
    let url: URL
    let look: (name: String, symbol: String)
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill((look.symbol == "folder.fill" ? Theme.folder : Color.accentColor).opacity(0.16))
                Image(systemName: look.symbol)
                    .font(.system(size: 20))
                    .foregroundStyle(look.symbol == "folder.fill" ? Theme.folder : Color.accentColor)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(look.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text((url.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.primary.opacity(0.07) : Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06)))
        .overlay(alignment: .topTrailing) {
            if hover {
                RemoveButton(help: String(localized: "Desafixar do Acesso rápido"), action: onRemove).padding(5)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

private struct DriveCard: View {
    let volume: VolumeInfo
    var onInfo: () -> Void = {}
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.14))
                Image(systemName: volume.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                    .font(.system(size: 20)).foregroundStyle(.secondary)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(volume.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                ProgressView(value: volume.usedFraction)
                    .tint(volume.usedFraction > 0.9 ? .red : .accentColor)
                Text("\(Formatters.size(volume.freeWithPurgeable)) livres de \(Formatters.size(volume.total))")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.primary.opacity(0.07) : Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06)))
        .overlay(alignment: .topTrailing) {
            Button(action: onInfo) { Image(systemName: "info.circle") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .opacity(hover ? 1 : 0)
                .help("Detalhes do disco")
                .padding(6)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

private struct FileRow: View {
    let url: URL
    let detail: String
    let trailing: String
    var onRemove: (() -> Void)? = nil
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            if let item = FileItem(url: url) {
                ThumbnailView(item: item, size: 30)
            } else {
                // Ainda sem permissão para ler o arquivo: ícone do tipo (pela extensão).
                Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: url.pathExtension) ?? .data))
                    .resizable()
                    .frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            Text(trailing).font(.system(size: 11)).foregroundStyle(.secondary)
            if let onRemove {
                RemoveButton(help: String(localized: "Remover desta lista"), action: onRemove)
                    .opacity(hover ? 1 : 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(hover ? Color.primary.opacity(0.06) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(url.path)
    }
}

/// Ícone de app na Mesa de trabalho.
private struct AppTile: View {
    let url: URL
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 56, height: 56)
                .shadow(color: .black.opacity(hover ? 0.2 : 0.1), radius: hover ? 4 : 2, y: 1)
            Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
                .font(.system(size: 11))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(width: 92, height: 98)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.primary.opacity(0.06) : .clear))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remover da Mesa de trabalho")
                .padding(2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(url.path)
    }
}

enum ItemCheck {
    /// Só é "faltando" quando o sistema diz que o item não existe (ENOENT). Sem permissão para
    /// conferir (pasta protegida), o item continua aparecendo.
    static func isDefinitelyMissing(_ url: URL) -> Bool {
        var st = stat()
        if stat(url.path, &st) == 0 { return false }
        return errno == ENOENT || errno == ENOTDIR
    }
}

/// Item de uma seção criada pelo usuário (arquivo, pasta ou app).
private struct DeskTile: View {
    let url: URL
    let onRemove: () -> Void
    @State private var hover = false

    private var isFolder: Bool {
        url.pathExtension.lowercased() != "app"
            && ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath)
    }

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if isFolder {
                    Image(systemName: "folder.fill").resizable().scaledToFit().foregroundStyle(Theme.folder)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                }
            }
            .frame(width: 52, height: 52)
            .shadow(color: .black.opacity(hover ? 0.18 : 0.08), radius: hover ? 4 : 2, y: 1)
            Text(url.pathExtension.lowercased() == "app" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent)
                .font(.system(size: 11))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
        }
        .frame(width: 92, height: 98)
        .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Color.primary.opacity(0.06) : .clear))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remover da seção (o arquivo continua no lugar)")
                .padding(2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(url.path)
    }
}

/// Aba da Mesa de trabalho (seção). Clique duplo renomeia; clique direito tem o menu da seção.
private struct DeskTabChip: View {
    let title: String
    let symbol: String
    let selected: Bool
    let key: String?
    let onSelect: () -> Void
    @ObservedObject private var store = QuickAccessStore.shared
    @State private var editing = false
    @State private var draft = ""
    @State private var hover = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 12))
            if editing {
                TextField("Nome", text: $draft)
                    .textFieldStyle(.plain)
                    .frame(width: 140)
                    .focused($focused)
                    .onSubmit(commit)
                    .onExitCommand { editing = false }
                    .onChange(of: focused) { _, f in if !f && editing { commit() } }
            } else {
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular)).lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(Capsule().fill(selected ? Color.accentColor : (hover ? Color.primary.opacity(0.09) : Color.primary.opacity(0.05))))
        .contentShape(Capsule())
        .onHover { hover = $0 }
        .gesture(TapGesture(count: 2).onEnded { if key != nil { startEditing() } }
            .exclusively(before: TapGesture().onEnded { onSelect() }))
        .contextMenu {
            if let key {
                Button("Renomear seção") { startEditing() }
                Button("Nova seção depois desta") { store.createSection(after: key) }
                if store.isCustom(key) {
                    Divider()
                    Button("Excluir seção", role: .destructive) { withAnimation { store.deleteSection(key) } }
                }
            }
        }
        .onAppear { if let key, store.renamingKey == key { startEditing() } }
        .onChange(of: store.renamingKey) { _, new in if let key, new == key { startEditing() } }
        .help(key == nil ? String(localized: "Todas as seções") : String(localized: "Clique duplo para renomear · arraste para reordenar · solte itens aqui"))
    }

    private func startEditing() {
        guard let key else { return }
        draft = store.title(for: key, default: title)
        editing = true
        DispatchQueue.main.async { focused = true }
        if store.renamingKey == key { store.renamingKey = nil }
    }

    private func commit() {
        editing = false
        if let key { store.renameSection(key, to: draft) }
    }
}
