import SwiftUI

/// Linha de cima: voltar/avançar/subir/atualizar, caminho clicável e pesquisa.
struct AddressBar: View {
    @ObservedObject var model: ExplorerModel
    @State private var editingPath = false
    @State private var pathText = ""
    @FocusState private var pathFocused: Bool
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            ToolButton(symbol: "arrow.left", help: String(localized: "Voltar (⌘[)"), enabled: model.canGoBack,
                       shortcut: KeyboardShortcut("[", modifiers: .command)) { model.goBack() }
            ToolButton(symbol: "arrow.right", help: String(localized: "Avançar (⌘])"), enabled: model.canGoForward,
                       shortcut: KeyboardShortcut("]", modifiers: .command)) { model.goForward() }
            ToolButton(symbol: "arrow.up", help: String(localized: "Subir um nível (⌘↑)"), enabled: model.canGoUp,
                       shortcut: KeyboardShortcut(.upArrow, modifiers: .command)) { model.goUp() }
            ToolButton(symbol: "arrow.clockwise", help: String(localized: "Atualizar (⌘R)"),
                       shortcut: KeyboardShortcut("r", modifiers: .command)) { model.reload() }

            pathBox
                .padding(.leading, 4)
            searchBox
                .frame(width: 250)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Theme.chrome)
        .onChange(of: model.focusSearchRequest) { _, _ in searchFocused = true }
        .onChange(of: model.focusAddressRequest) { _, _ in startEditing() }
    }

    // MARK: Caminho

    private var pathBox: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5).fill(Theme.field)
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(editingPath ? Color.accentColor : Theme.fieldBorder, lineWidth: editingPath ? 1.5 : 1)

            if editingPath {
                TextField("", text: $pathText)
                    .textFieldStyle(.plain)
                    .focused($pathFocused)
                    .padding(.horizontal, 8)
                    .onSubmit {
                        editingPath = false
                        model.go(toPath: pathText)
                    }
                    .onExitCommand { editingPath = false }
                    .onChange(of: pathFocused) { _, focused in
                        if !focused { editingPath = false }
                    }
            } else {
                HStack(spacing: 0) {
                    Image(systemName: "desktopcomputer")
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .padding(.trailing, 2)
                    crumbs
                    // Clicar no espaço vazio abre a edição do caminho, como no Windows.
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { startEditing() }
                }
            }
        }
        .frame(height: 28)
        .frame(maxWidth: .infinity)
    }

    private var crumbs: some View {
        HStack(spacing: 0) {
            ForEach(model.breadcrumbs, id: \.self) { url in
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 3)
                Button(model.displayName(for: url)) { model.navigate(to: url) }
                    .buttonStyle(HoverButtonStyle(horizontalPadding: 5))
                    .lineLimit(1)
            }
            if model.diskUsage != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 3)
                Text("Uso do disco").lineLimit(1).padding(.horizontal, 5)
            }
            if model.showHome {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 3)
                Text("Mesa de trabalho").lineLimit(1).padding(.horizontal, 5)
            }
            if model.showMonitor {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 3)
                Text("Monitor").lineLimit(1).padding(.horizontal, 5)
            }
            if model.isSearchActive {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 3)
                Text("Resultados da pesquisa")
                    .lineLimit(1)
                    .padding(.horizontal, 5)
            }
        }
        .layoutPriority(1)
    }

    private func startEditing() {
        pathText = model.currentURL.path
        editingPath = true
        DispatchQueue.main.async { pathFocused = true }
    }

    // MARK: Pesquisa

    private var searchBox: some View {
        HStack(spacing: 6) {
            TextField("Pesquisar em \(model.title)", text: $model.searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { model.runSearch() }       // Enter pesquisa na hora
                .onExitCommand { model.clearSearch() } // Esc limpa
            if model.isSearching {
                ProgressView().controlSize(.small)
            }
            if model.searchText.isEmpty {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            } else {
                Button { model.clearSearch() } label: {
                    Image(systemName: "xmark").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Limpar pesquisa (Esc)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.field))
        .overlay(RoundedRectangle(cornerRadius: 5)
            .strokeBorder(searchFocused ? Color.accentColor : Theme.fieldBorder, lineWidth: searchFocused ? 1.5 : 1))
        .help("Pesquisa nesta pasta e em todas as subpastas, pelo nome e pelo conteúdo. Filtros: tipo:pdf  ext:docx  data:hoje  tamanho:>10MB  -excluir")
    }
}
