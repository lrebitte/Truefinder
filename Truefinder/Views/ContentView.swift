import SwiftUI

/// Uma janela: faixa de abas + a aba atual.
struct ContentView: View {
    @StateObject private var tabs = TabsModel()
    @Environment(\.openWindow) private var openWindow
    /// O assistente de permissões abre só uma vez por execução (e só até ser concluído).
    @MainActor private static var askedPermissions = false

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(tabs: tabs)
            ExplorerView(model: tabs.current, tree: tabs.tree)
                .id(tabs.current.id)
        }
        .overlay { OperationsOverlay() }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 820, minHeight: 480)
        .navigationTitle(tabs.current.tabTitle)
        .focusedSceneObject(tabs)
        .onAppear {
            guard !Self.askedPermissions else { return }
            Self.askedPermissions = true
            AppMover.handleLaunchArguments()
            // 1º: fora da pasta Aplicativos? Oferece mover (e reabre de lá, sem pedir permissões aqui).
            if AppMover.offerIfNeeded() { return }
            let manager = PermissionsManager.shared
            // Enquanto faltar o Acesso Total ao Disco, o assistente aparece ao abrir (todas as permissões juntas).
            if PermissionsManager.shouldShowAtLaunch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { openWindow(id: "permissions") }
            }
        }
    }
}

/// O conteúdo de uma aba.
struct ExplorerView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject var tree: FolderTree
    @AppStorage("showPreviewPane") private var showPreviewPane = false
    @ObservedObject private var operations = FileOperations.shared

    var body: some View {
        VStack(spacing: 0) {
            AddressBar(model: model)
            Divider()
            CommandBar(model: model, showPreviewPane: $showPreviewPane)
            Divider()
            HSplitView {
                SidebarView(model: model, tree: tree)
                    .frame(minWidth: 170, idealWidth: 230, maxWidth: 380)
                Group {
                    if let usage = model.diskUsage {
                        DiskUsageView(model: model, usage: usage)
                    } else if model.showMonitor {
                        MonitorView(model: model)
                    } else if model.showHome {
                        HomeView(model: model)
                    } else {
                        FileBrowserView(model: model)
                    }
                }
                .frame(minWidth: 420)
                if showPreviewPane && !model.isSpecialPage {
                    PreviewPane(model: model)
                        .frame(minWidth: 220, idealWidth: 290, maxWidth: 480)
                }
            }
            Divider()
            StatusBar(model: model)
        }
        .overlay {
            if let url = model.viewerURL {
                MediaViewer(model: model, url: url)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: model.viewerURL == nil)
        .background(hiddenShortcuts)
        .confirmationDialog("Esvaziar a Lixeira?", isPresented: $model.confirmEmptyTrash, titleVisibility: .visible) {
            Button("Esvaziar Lixeira", role: .destructive) { model.emptyTrash() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todos os itens da Lixeira serão apagados para sempre. Não dá para desfazer.")
        }
        .confirmationDialog("Excluir permanentemente?",
                            isPresented: Binding(get: { model.confirmPermanentDelete != nil },
                                                 set: { if !$0 { model.confirmPermanentDelete = nil } }),
                            titleVisibility: .visible,
                            presenting: model.confirmPermanentDelete) { urls in
            Button("Excluir permanentemente", role: .destructive) { model.deletePermanently(urls) }
            Button("Cancelar", role: .cancel) {}
        } message: { urls in
            Text(urls.count == 1
                 ? String(localized: "“\(urls.first!.lastPathComponent)” será apagado para sempre. Não dá para desfazer.")
                 : String(localized: "\(urls.count) itens serão apagados para sempre. Não dá para desfazer."))
        }
        .sheet(item: $model.propertiesTarget) { target in
            PropertiesView(urls: target.urls)
        }
        // Nome repetido no destino: Substituir / Ignorar / Manter ambos (como no Windows).
        .confirmationDialog("Substituir ou ignorar arquivos",
                            isPresented: Binding(get: { operations.conflict?.ownerID == model.id },
                                                 set: { if !$0 { operations.conflict?.resolve(.cancel) } }),
                            titleVisibility: .visible,
                            presenting: operations.conflict) { request in
            Button("Substituir os arquivos no destino") { request.resolve(.replace) }
            Button("Ignorar estes arquivos") { request.resolve(.skip) }
            Button("Manter ambos (renomear os novos)") { request.resolve(.keepBoth) }
            Button("Cancelar", role: .cancel) { request.resolve(.cancel) }
        } message: { request in
            Text(String(localized: "\(request.message)\n\nOs arquivos substituídos vão para a Lixeira."))
        }
        .sheet(item: $model.diskInfoTarget) { target in
            DiskInfoView(url: target.url)
        }
        .sheet(isPresented: $model.showConnectServer) {
            ConnectServerView()
        }
        .sheet(item: $model.batchRename) { target in
            BatchRenameView(model: model, items: target.items)
        }
        .confirmationDialog("Mover para a Lixeira?",
                            isPresented: Binding(get: { model.confirmTrashURLs != nil },
                                                 set: { if !$0 { model.confirmTrashURLs = nil } }),
                            presenting: model.confirmTrashURLs) { urls in
            Button("Mover para a Lixeira") { model.trash(urls, confirmed: true) }
            Button("Cancelar", role: .cancel) {}
        } message: { urls in
            Text(urls.count == 1 ? String(localized: "“\(urls.first!.lastPathComponent)” vai para a Lixeira.") : String(localized: "\(urls.count) itens vão para a Lixeira."))
        }
        .alert("Truefinder",
               isPresented: Binding(get: { model.alertMessage != nil },
                                    set: { if !$0 { model.alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alertMessage ?? "")
        }
    }

    /// Atalhos de teclado sem botão visível.
    private var hiddenShortcuts: some View {
        Group {
            Button("") { model.newFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("") { model.selectAll() }
                .keyboardShortcut("a", modifiers: .command)
            // F2 renomeia, como no Windows.
            Button("") { model.renameSelection() }
                .keyboardShortcut(KeyEquivalent.f2, modifiers: [])
            // ⌘↓ abre (como no Finder); Enter também abre quando a lista está em foco.
            Button("") { model.open(model.selection) }
                .keyboardShortcut(.downArrow, modifiers: .command)
            // ⌘Y: Visualização Rápida (Quick Look).
            Button("") { model.toggleQuickLook() }
                .keyboardShortcut("y", modifiers: .command)
            // ⌘F / ⌘E: ir para a pesquisa, como Ctrl+F / Ctrl+E no Windows.
            Button("") { model.focusSearchRequest += 1 }
                .keyboardShortcut("f", modifiers: .command)
            Button("") { model.focusSearchRequest += 1 }
                .keyboardShortcut("e", modifiers: .command)
            // ⌘I ou ⌥↩: Propriedades (como Alt+Enter no Windows).
            Button("") { model.showProperties(model.selection) }
                .keyboardShortcut("i", modifiers: .command)
            Button("") { model.showProperties(model.selection) }
                .keyboardShortcut(.return, modifiers: .option)
            // ⌘L: editar o endereço, como Ctrl+L / Alt+D no Windows.
            Button("") { model.focusAddressRequest += 1 }
                .keyboardShortcut("l", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension KeyEquivalent {
    static let f2 = KeyEquivalent(Character(UnicodeScalar(UInt32(NSF2FunctionKey))!))
}
