import SwiftUI

/// Barra de comandos no estilo do Windows 11: Novo, Recortar, Copiar, Colar, Renomear, Excluir, Classificar, Exibir.
struct CommandBar: View {
    @ObservedObject var model: ExplorerModel
    @Binding var showPreviewPane: Bool

    private var hasSelection: Bool { !model.selection.isEmpty }

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                Button { model.newFolder() } label: { Label("Pasta", systemImage: "folder.badge.plus") }
                Button { model.newTextFile() } label: { Label("Documento de texto", systemImage: "doc.text") }
            } label: {
                Label("Novo", systemImage: "plus.circle.fill")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 6)

            separator

            ToolButton(symbol: "scissors", help: String(localized: "Recortar (⌘X)"), enabled: hasSelection) {
                model.cut(model.selection)
            }
            ToolButton(symbol: "doc.on.doc", help: String(localized: "Copiar (⌘C)"), enabled: hasSelection) {
                model.copy(model.selection)
            }
            ToolButton(symbol: "doc.on.clipboard", help: String(localized: "Colar (⌘V)"), enabled: model.canPaste) {
                model.paste()
            }
            ToolButton(symbol: "character.cursor.ibeam", help: String(localized: "Renomear (F2) — com vários itens selecionados, renomeia todos de uma vez"),
                       enabled: hasSelection) {
                model.renameSelection()
            }
            ToolButton(symbol: "trash", help: String(localized: "Excluir (⌘⌫)"), enabled: hasSelection) {
                model.trash(model.selection)
            }

            separator

            Menu {
                Picker("Classificar por", selection: $model.sortField) {
                    ForEach(SortField.allCases.filter { $0 != .relevance || model.isSearchActive }) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                Picker("Ordem", selection: $model.sortAscending) {
                    Text("Crescente").tag(true)
                    Text("Decrescente").tag(false)
                }
                .pickerStyle(.inline)
            } label: {
                Label("Classificar", systemImage: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 6)

            Menu {
                Picker("Exibir", selection: $model.viewMode) {
                    ForEach(ViewMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
                Divider()
                Toggle("Itens ocultos", isOn: $model.showHidden)
                Toggle("Abrir fotos e vídeos no Truefinder", isOn: Binding(
                    get: { model.openMediaInViewer },
                    set: { model.openMediaInViewer = $0; model.objectWillChange.send() }))
            } label: {
                Label("Exibir", systemImage: model.viewMode.symbol)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 6)

            Menu {
                Button("Selecionar tudo") { model.selectAll() }
                Button("Limpar seleção") { model.selection.removeAll() }
                Divider()
                Button("Copiar caminho") { model.copyPath(model.selection) }
                Button("Mostrar no Finder") {
                    model.revealInFinder(model.selection.isEmpty ? [model.currentURL] : model.selection)
                }
                Button("Abrir no Terminal") { model.openInTerminal() }
                Button("Analisar uso do disco desta pasta") { model.openDiskUsage(model.currentURL) }
                Button("Abrir o Monitor") { model.openMonitor() }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.horizontal, 8)
            .help("Ver mais")

            if !model.searchText.isEmpty {
                separator
                searchOptions
            }

            if model.isTrash && model.diskUsage == nil {
                separator
                Button { model.confirmEmptyTrash = true } label: {
                    Label("Esvaziar Lixeira", systemImage: "trash.slash")
                }
                .buttonStyle(HoverButtonStyle(horizontalPadding: 8))
                .disabled(model.items.isEmpty && !model.loadErrorIsPermission)
            }

            Spacer()

            Button { showPreviewPane.toggle() } label: {
                Label("Detalhes", systemImage: "sidebar.right")
            }
            .buttonStyle(HoverButtonStyle(horizontalPadding: 8))
            .foregroundStyle(showPreviewPane ? Color.accentColor : Color.primary)
            .help("Mostrar ou ocultar o painel de detalhes e visualização")
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(Theme.chrome)
    }

    /// Como a guia "Pesquisar" do Windows: filtros prontos que entram no texto da pesquisa.
    private var searchOptions: some View {
        Menu {
            Section("Local") {
                Toggle("Todas as subpastas", isOn: $model.searchSubfolders)
                Toggle("Conteúdo dos arquivos", isOn: $model.searchContents)
            }
            Menu("Data de modificação") {
                Button("Hoje") { model.addSearchFilter("data:hoje") }
                Button("Ontem") { model.addSearchFilter("data:ontem") }
                Button("Esta semana") { model.addSearchFilter("data:semana") }
                Button("Semana passada") { model.addSearchFilter("data:\"semana passada\"") }
                Button("Este mês") { model.addSearchFilter("data:mês") }
                Button("Mês passado") { model.addSearchFilter("data:\"mês passado\"") }
                Button("Este ano") { model.addSearchFilter("data:ano") }
                Button("Ano passado") { model.addSearchFilter("data:\"ano passado\"") }
            }
            Menu("Tipo") {
                Button("Pasta") { model.addSearchFilter("tipo:pasta") }
                Button("Documento") { model.addSearchFilter("tipo:documento") }
                Button("PDF") { model.addSearchFilter("tipo:pdf") }
                Button("Imagem") { model.addSearchFilter("tipo:imagem") }
                Button("Vídeo") { model.addSearchFilter("tipo:vídeo") }
                Button("Música") { model.addSearchFilter("tipo:música") }
                Button("Arquivo compactado") { model.addSearchFilter("tipo:zip") }
                Button("Aplicativo") { model.addSearchFilter("tipo:app") }
                Button("Código-fonte") { model.addSearchFilter("tipo:código") }
            }
            Menu("Tamanho") {
                Button("Vazio (0 KB)") { model.addSearchFilter("tamanho:vazio") }
                Button("Minúsculo (0 – 16 KB)") { model.addSearchFilter("tamanho:minúsculo") }
                Button("Pequeno (16 KB – 1 MB)") { model.addSearchFilter("tamanho:pequeno") }
                Button("Médio (1 – 128 MB)") { model.addSearchFilter("tamanho:médio") }
                Button("Grande (128 MB – 1 GB)") { model.addSearchFilter("tamanho:grande") }
                Button("Enorme (1 – 4 GB)") { model.addSearchFilter("tamanho:enorme") }
                Button("Gigantesco (> 4 GB)") { model.addSearchFilter("tamanho:gigantesco") }
            }
            Menu("Como pesquisar") {
                Text("Karol — nome contém, sem diferenciar maiúsculas")
                Text("\"Karol\" — exatamente assim")
                Text(".pfx  ou  *.pfx — por extensão")
                Text("rel*2026  foto?.jpg — curingas")
                Text("contrato OR proposta — um ou outro")
                Text("contrato -rascunho — excluir palavra")
                Text("nome:  conteúdo:  ext:  tipo:  data:  tamanho:")
            }
            Divider()
            if model.isSearching {
                Button("Parar pesquisa") { model.stopSearch() }
            }
            Button("Fechar pesquisa") { model.clearSearch() }
        } label: {
            Label("Opções de pesquisa", systemImage: "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 6)
    }

    private var separator: some View {
        Divider().frame(height: 22).padding(.horizontal, 6)
    }
}
