import SwiftUI

/// Painel de navegação à esquerda: árvore "Este Mac" desde a raiz do disco + Acesso rápido.
struct SidebarView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject var tree: FolderTree
    @ObservedObject private var quickAccess = QuickAccessStore.shared
    @State private var deskRowTargeted = false

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: selectionBinding) {
                Section("Este Mac") {
                    specialRow("Mesa de trabalho", symbol: "rectangle.3.group.fill", active: model.showHome) { model.openHome() }
                        // Soltar aqui: coloca na Mesa de trabalho (pastas, apps, arquivos).
                        .onDrop(of: [.fileURL], isTargeted: $deskRowTargeted) { providers in
                            for provider in providers {
                                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                                    guard let url, url.isFileURL else { return }
                                    DispatchQueue.main.async { quickAccess.addToDesk(url) }
                                }
                            }
                            return !providers.isEmpty
                        }
                        .overlay(RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .opacity(deskRowTargeted ? 1 : 0))
                    ForEach(tree.roots) { root in
                        FolderTreeRow(node: root, model: model)
                    }
                    trashRow
                    diskUsageRow
                    monitorRow
                    specialRow("Conectar a servidor…", symbol: "server.rack", active: false) {
                        model.showConnectServer = true
                    }
                }
                Section("Acesso rápido") {
                    ForEach(quickAccess.pinned, id: \.self) { url in
                        pinnedRow(url)
                    }
                    .onMove { quickAccess.move(from: $0, to: $1) }
                }
                // Arraste uma pasta para cá para fixá-la no Acesso rápido.
                .dropDestination(for: URL.self) { urls, _ in
                    let folders = urls.filter(isFolder)
                    folders.forEach(quickAccess.pin)
                    return !folders.isEmpty
                }
            }
            .listStyle(.sidebar)
            .onAppear { reveal(proxy) }
            .onChange(of: model.currentURL) { _, _ in reveal(proxy) }
        }
        // Atualiza a árvore quando um disco é conectado ou ejetado.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification))
            .receive(on: RunLoop.main)) { _ in
            tree.reloadVolumes()
        }
    }

    /// Lixeira: clique abre; arrastar para cá manda para a Lixeira.
    private var trashRow: some View {
        Label {
            Text("Lixeira")
        } icon: {
            Image(systemName: "trash.fill").foregroundStyle(Color.secondary)
        }
        .tag(ExplorerModel.trashURL)
        .dropDestination(for: URL.self) { urls, _ in
            model.trash(Set(urls.map(\.standardizedFileURL)))
            return true
        }
        .contextMenu {
            Button("Abrir") { model.navigate(to: ExplorerModel.trashURL) }
            Button("Abrir em nova aba") { model.openInNewTab?(ExplorerModel.trashURL) }
            Divider()
            Button("Esvaziar Lixeira…") { model.confirmEmptyTrash = true }
        }
    }

    /// Abre a tela "Uso do disco" nesta aba.
    private var diskUsageRow: some View {
        Button { model.openDiskUsage() } label: {
            Label {
                Text("Uso do disco")
            } icon: {
                Image(systemName: "chart.pie.fill").foregroundStyle(Color.accentColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5)
            .fill(model.diskUsage != nil ? Color.accentColor.opacity(0.18) : .clear))
    }

    /// Linha de atalho (Mesa de trabalho, Conectar a servidor…) com o mesmo visual das outras.
    private func specialRow(_ title: LocalizedStringKey, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: symbol).foregroundStyle(Color.accentColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5).fill(active ? Color.accentColor.opacity(0.18) : .clear))
    }

    /// Abre o Monitor (CPU, memória, disco, rede e processos) nesta aba.
    private var monitorRow: some View {
        Button { model.openMonitor() } label: {
            Label {
                Text("Monitor")
            } icon: {
                Image(systemName: "gauge.with.dots.needle.67percent").foregroundStyle(Color.accentColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 5)
            .fill(model.showMonitor ? Color.accentColor.opacity(0.18) : .clear))
    }

    private func isFolder(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        guard let node = tree.reveal(model.currentURL) else { return }
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(node.id, anchor: .center) }
        }
    }

    private var selectionBinding: Binding<URL?> {
        Binding(
            get: { model.isSpecialPage ? nil : model.currentURL },
            set: { if let url = $0 { model.navigate(to: url) } }
        )
    }

    private func pinnedRow(_ url: URL) -> some View {
        let look = quickAccess.appearance(for: url)
        return Label {
            PinnedLabel(name: look.name) { withAnimation { quickAccess.unpin(url) } }
        } icon: {
            Image(systemName: look.symbol)
                .foregroundStyle(look.symbol == "folder.fill" ? Theme.folder : Color.accentColor)
        }
        .tag(url)
        .dropDestination(for: URL.self) { urls, _ in model.drop(urls, into: url) }
        .contextMenu {
            FolderMenu(model: model, url: url)
        }
    }
}

/// Uma linha da árvore, com a seta para expandir.
struct FolderTreeRow: View {
    @ObservedObject var node: FolderNode
    @ObservedObject var model: ExplorerModel

    var body: some View {
        if let children = node.children, children.isEmpty {
            label
        } else {
            DisclosureGroup(isExpanded: $node.isExpanded) {
                ForEach(node.children ?? []) { child in
                    FolderTreeRow(node: child, model: model)
                }
            } label: {
                label
            }
        }
    }

    private var label: some View {
        Label {
            Text(node.name).lineLimit(1)
        } icon: {
            Image(systemName: node.symbol)
                .foregroundStyle(node.symbol == "folder.fill" ? Theme.folder : Color.secondary)
        }
        .tag(node.url)
        .id(node.id)
        .dropDestination(for: URL.self) { urls, _ in model.drop(urls, into: node.url) }
        .contextMenu {
            FolderMenu(model: model, url: node.url)
            Divider()
            Button("Atualizar") { node.loadChildren() }
        }
    }
}

/// Menu de clique direito das pastas do painel lateral.
struct FolderMenu: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject private var quickAccess = QuickAccessStore.shared
    let url: URL

    var body: some View {
        Button("Abrir") { model.navigate(to: url) }
        Button("Abrir em nova aba") { model.openInNewTab?(url) }
        Divider()
        if quickAccess.isPinned(url) {
            Button("Desafixar do Acesso rápido") { quickAccess.unpin(url) }
        } else {
            Button("Fixar no Acesso rápido") { quickAccess.pin(url) }
        }
        Divider()
        Button("Copiar caminho") { model.copyPath([url]) }
        Button("Mostrar no Finder") { model.revealInFinder([url]) }
        Button("Abrir no Terminal") { model.openInTerminal(url) }
        Button("Analisar uso do disco") { model.openDiskUsage(url) }
        if (try? url.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true {
            Button("Detalhes do disco…") { model.diskInfoTarget = DiskInfoTarget(url: url) }
        }
        Button("Propriedades") { model.showProperties([url]) }
    }
}

/// Nome da pasta fixada; ao passar o mouse, o alfinete vira um botão para desafixar.
private struct PinnedLabel: View {
    let name: String
    let onRemove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack {
            Text(name).lineLimit(1)
            Spacer()
            if hover {
                Button(action: onRemove) {
                    Image(systemName: "pin.slash.fill").font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Desafixar do Acesso rápido")
            } else {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}
