import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Área principal com os arquivos, em Detalhes ou Ícones. Também mostra os resultados da pesquisa.
struct FileBrowserView: View {
    @ObservedObject var model: ExplorerModel

    var body: some View {
        let items = model.displayItems
        Group {
            if model.isTrash && model.trashNeedsFinder {
                ContentUnavailableView {
                    Label("Permita que o Truefinder veja a Lixeira", systemImage: "trash")
                } description: {
                    Text("Clique em Permitir e confirme no aviso do macOS (“O Truefinder quer controlar o Finder”). Não precisa ir aos Ajustes. Se preferir acesso completo a todas as pastas protegidas, use o Acesso Total ao Disco.")
                } actions: {
                    Button("Permitir") { model.allowTrashViaFinder() }
                        .buttonStyle(.borderedProminent)
                    Button("Acesso Total ao Disco…") { Permissions.openFullDiskAccessSettings() }
                }
            } else if let error = model.loadError, !model.isSearchActive {
                ContentUnavailableView {
                    Label(model.isTrash ? String(localized: "Para ver a Lixeira, o Truefinder precisa de permissão")
                          : String(localized: "Não foi possível abrir esta pasta"),
                          systemImage: model.loadErrorIsPermission ? "lock.fill" : "exclamationmark.triangle")
                } description: {
                    Text(model.loadErrorIsPermission
                         ? String(localized: "O macOS protege esta pasta. Em Ajustes do Sistema → Privacidade e Segurança → Acesso Total ao Disco, ative o Truefinder e abra o app de novo.")
                         : error)
                } actions: {
                    if model.loadErrorIsPermission {
                        Button("Abrir Ajustes do Sistema") { Permissions.openFullDiskAccessSettings() }
                            .buttonStyle(.borderedProminent)
                    }
                    if model.isTrash {
                        Button("Esvaziar Lixeira…") { model.confirmEmptyTrash = true }
                    }
                }
            } else if items.isEmpty {
                emptyState
            } else {
                switch model.viewMode {
                case .details: DetailsView(model: model, items: items)
                default: IconGridView(model: model, items: items, iconSize: model.viewMode.iconSize)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.content)
        // Soltar arquivos no espaço vazio: vão para a pasta atual.
        .dropDestination(for: URL.self) { urls, _ in
            model.isSearchActive ? false : model.drop(urls, into: model.currentURL)
        }
        // ⌘C, ⌘X, ⌘V e Delete funcionam quando a lista está em foco.
        .onCopyCommand {
            model.markCopied()
            return model.itemProviders(model.selection)
        }
        .onCutCommand {
            model.markCut(model.selection)
            return model.itemProviders(model.selection)
        }
        .onPasteCommand(of: [.fileURL]) { _ in model.paste() }
        .onDeleteCommand { model.trash(model.selection) }
        // Espaço: Visualização Rápida. Enter: abrir.
        .onKeyPress(.space) {
            model.toggleQuickLook()
            return .handled
        }
        .onKeyPress(.return) {
            guard !model.selection.isEmpty else { return .ignored }
            model.open(model.selection)
            return .handled
        }
        .quickLookPreview($model.quickLookURL, in: model.quickLookItems)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.isSearchActive && model.isSearching {
            VStack(spacing: 10) {
                ProgressView()
                Text("Pesquisando…").foregroundStyle(.secondary)
            }
        } else if model.isSearchActive || !model.searchText.isEmpty {
            ContentUnavailableView("Nenhum item corresponde à pesquisa.",
                                   systemImage: "magnifyingglass",
                                   description: Text(model.searchSubfolders
                                                     ? String(localized: "Verifique a ortografia ou tente outros filtros.")
                                                     : String(localized: "Tente ativar “Todas as subpastas” em Opções de pesquisa.")))
        } else {
            ContentUnavailableView(model.isTrash ? String(localized: "A Lixeira está vazia.") : String(localized: "Esta pasta está vazia."),
                                   systemImage: model.isTrash ? "trash" : "folder")
                .contentShape(Rectangle())
                .contextMenu { FileContextMenu(model: model, urls: []) }
        }
    }
}

// MARK: - Detalhes

struct DetailsView: View {
    @ObservedObject var model: ExplorerModel
    let items: [FileItem]

    var body: some View {
        Table(of: FileItem.self, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Nome", value: \.name, comparator: .localizedStandard) { item in
                HStack(spacing: 6) {
                    FileIconView(item: item, size: 16)
                    if model.inlineRenameURL == item.url {
                        RenameField(text: $model.renameText, selectWholeName: item.isDirectory,
                                    onCommit: model.commitRename, onCancel: model.cancelRename)
                    } else {
                        Text(item.name).lineLimit(1)
                    }
                }
            }
            .width(min: 180, ideal: 300)

            // Nos resultados da pesquisa, mostra onde o arquivo está (como a coluna "Pasta" do Windows).
            if model.isSearchActive {
                TableColumn("Pasta", value: \.url.path) { item in
                    Text(model.folderDescription(for: item))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .help(item.url.deletingLastPathComponent().path)
                }
                .width(min: 120, ideal: 220)
            }

            TableColumn("Data de modificação", value: \.modifiedSortKey) { item in
                Text(item.formattedDate).foregroundStyle(.secondary)
            }
            .width(min: 110, ideal: 150)

            TableColumn("Tipo", value: \.kind, comparator: .localizedStandard) { item in
                Text(item.kind).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 90, ideal: 150)

            TableColumn("Tamanho", value: \.sizeSortKey) { item in
                Text(item.formattedSize)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)
        } rows: {
            ForEach(items) { item in
                TableRow(item)
                    .itemProvider { NSItemProvider(object: item.url as NSURL) }
                    // Soltar sobre uma pasta: vai para dentro dela. Sobre um arquivo: para a pasta atual.
                    .dropDestination(for: URL.self) { urls in
                        if item.isDirectory {
                            model.drop(urls, into: item.url)
                        } else if !model.isSearchActive {
                            model.drop(urls, into: model.currentURL)
                        }
                    }
            }
        }
        .contextMenu(forSelectionType: URL.self) { urls in
            FileContextMenu(model: model, urls: urls)
        } primaryAction: { urls in
            model.open(urls)
        }
    }
}

// MARK: - Ícones

struct IconGridView: View {
    @ObservedObject var model: ExplorerModel
    let items: [FileItem]
    let iconSize: CGFloat

    private var cellWidth: CGFloat { iconSize + (iconSize > 100 ? 24 : 56) }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cellWidth, maximum: cellWidth), spacing: 4)],
                      alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    IconCell(model: model, item: item, iconSize: iconSize, width: cellWidth,
                             selected: model.selection.contains(item.id))
                        .onTapGesture(count: 2) { model.open(item) }
                        .onTapGesture { model.click(item.id) }
                        .onDrag({ NSItemProvider(object: item.url as NSURL) }) {
                            FileIconView(item: item, size: iconSize)
                        }
                        .dropDestination(for: URL.self) { urls, _ in
                            model.drop(urls, into: item.isDirectory ? item.url : model.currentURL)
                        }
                        .contextMenu {
                            FileContextMenu(model: model,
                                            urls: model.selection.contains(item.id) ? model.selection : [item.id])
                        }
                        .help(model.isSearchActive ? item.url.path : item.name)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.selection.removeAll() }
        .contextMenu { FileContextMenu(model: model, urls: []) }
        .focusable()
        .focusEffectDisabled()
    }
}

struct IconCell: View {
    @ObservedObject var model: ExplorerModel
    let item: FileItem
    let iconSize: CGFloat
    let width: CGFloat
    let selected: Bool
    @State private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            // Fotos, vídeos e documentos mostram a miniatura real.
            ThumbnailView(item: item, size: iconSize)
            if model.inlineRenameURL == item.url {
                RenameField(text: $model.renameText, selectWholeName: item.isDirectory, alignment: .center,
                            onCommit: model.commitRename, onCancel: model.cancelRename)
            } else {
                Text(item.name)
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .padding(6)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(selected ? Color.accentColor.opacity(0.22) : (hover ? Color.primary.opacity(0.06) : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(selected ? Color.accentColor.opacity(0.5) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

// MARK: - Ícone de arquivo

struct FileIconView: View {
    let item: FileItem
    let size: CGFloat

    var body: some View {
        if item.isDirectory {
            // Pasta amarela, como no Windows.
            Image(systemName: "folder.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Theme.folder)
                .frame(width: size, height: size)
        } else {
            Image(nsImage: IconCache.shared.icon(for: item.url))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Menu de clique direito

struct FileContextMenu: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject private var quickAccess = QuickAccessStore.shared
    let urls: Set<URL>

    private var singleFolder: URL? {
        guard urls.count == 1, let url = urls.first,
              model.visibleItems.first(where: { $0.id == url })?.isDirectory == true else { return nil }
        return url
    }

    var body: some View {
        if urls.isEmpty {
            Menu("Exibir") {
                ForEach(ViewMode.allCases) { mode in
                    Button(mode.title) { model.viewMode = mode }
                }
            }
            Menu("Classificar por") {
                ForEach(SortField.allCases.filter { $0 != .relevance || model.isSearchActive }) { field in
                    Button(field.title) { model.sortField = field }
                }
            }
            Button("Atualizar") { model.isSearchActive ? model.runSearch() : model.reload() }
            if !model.isSearchActive {
                Divider()
                Button("Colar") { model.paste() }.disabled(!model.canPaste)
                Menu("Novo") {
                    Button("Pasta") { model.newFolder() }
                    Button("Documento de texto") { model.newTextFile() }
                }
            }
            Divider()
            Button("Copiar caminho") { model.copyPath([]) }
            Button("Abrir no Terminal") { model.openInTerminal(model.currentURL) }
            Button("Analisar uso do disco desta pasta") { model.openDiskUsage(model.currentURL) }
            if model.isTrash {
                Button("Esvaziar Lixeira…") { model.confirmEmptyTrash = true }
            }
            Button("Propriedades") { model.showProperties([]) }
            Button("Mostrar no Finder") { model.revealInFinder([model.currentURL]) }
        } else {
            Button("Abrir") { model.open(urls) }
            if model.isTrash {
                Button("Tirar da Lixeira…") { model.restoreFromTrash(urls) }
            }
            if let folder = singleFolder {
                Button("Abrir em nova aba") { model.openInNewTab?(folder) }
                Button("Analisar uso do disco") { model.openDiskUsage(folder) }
            }
            if model.isSearchActive, urls.count == 1, let url = urls.first {
                Button("Abrir local do arquivo") { model.openLocation(url) }
            }
            if urls.count == 1, let url = urls.first, Media.isMedia(url) {
                Button("Abrir no visualizador") { model.openViewer(url) }
            }
            if urls.count == 1, let url = urls.first, singleFolder == nil {
                openWithMenu(url)
            }
            Button("Visualização Rápida") {
                model.selection = urls
                model.toggleQuickLook()
            }
            if let folder = singleFolder {
                if quickAccess.isPinned(folder) {
                    Button("Desafixar do Acesso rápido") { quickAccess.unpin(folder) }
                } else {
                    Button("Fixar no Acesso rápido") { quickAccess.pin(folder) }
                }
            }
            Divider()
            Button("Recortar") { model.cut(urls) }
            Button("Copiar") { model.copy(urls) }
            Button("Copiar caminho") { model.copyPath(urls) }
            Divider()
            Button(urls.count > 1 ? String(localized: "Renomear \(urls.count) itens…") : String(localized: "Renomear")) {
                model.selection = urls
                model.renameSelection()
            }
            if urls.count == 1, let url = urls.first, singleFolder == nil {
                Button(quickAccess.isFavorite(url) ? String(localized: "Remover dos Favoritos") : String(localized: "Adicionar aos Favoritos")) {
                    quickAccess.toggleFavorite(url)
                }
            }
            Button("Mostrar no Finder") { model.revealInFinder(urls) }
            if urls.count == 1, let url = urls.first {
                Button("Abrir no Terminal") {
                    model.openInTerminal(url)
                }
            }
            Divider()
            ShareLink(items: Array(urls)) { Text("Compartilhar") }
            Button("Compactar para arquivo ZIP") { model.compress(urls) }
            if urls.count == 1, let url = urls.first, url.pathExtension.lowercased() == "zip" {
                Button("Extrair tudo") { model.extract(url) }
            }
            Divider()
            Button("Excluir", role: .destructive) { model.trash(urls) }
            Divider()
            Button("Propriedades") { model.showProperties(urls) }
        }
    }

    /// "Abrir com": app padrão primeiro, depois os outros apps que abrem o arquivo.
    private func openWithMenu(_ url: URL) -> some View {
        let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: url)
        let others = NSWorkspace.shared.urlsForApplications(toOpen: url)
            .filter { $0 != defaultApp }
            .sorted { FileManager.default.displayName(atPath: $0.path) < FileManager.default.displayName(atPath: $1.path) }
        return Menu("Abrir com") {
            if let defaultApp {
                appButton(defaultApp, url: url, isDefault: true)
                Divider()
            }
            ForEach(others.prefix(25), id: \.self) { app in appButton(app, url: url) }
            Divider()
            Button("Outro…") { model.chooseAppToOpen(url) }
        }
    }

    private func appButton(_ app: URL, url: URL, isDefault: Bool = false) -> some View {
        let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
        return Button {
            model.open(url, with: app)
        } label: {
            Label {
                Text(isDefault ? String(localized: "\(name) (padrão)") : name)
            } icon: {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
            }
        }
    }
}
