import SwiftUI

/// Barra de status: total de itens, seleção e troca rápida de exibição.
struct StatusBar: View {
    @ObservedObject var model: ExplorerModel

    var body: some View {
        HStack(spacing: 10) {
            Text(itemCountText)
            if model.isSearching {
                Divider().frame(height: 12)
                ProgressView().controlSize(.mini)
                Text("Pesquisando em \(model.title) e subpastas…")
            }
            if !model.selection.isEmpty {
                Divider().frame(height: 12)
                Text(selectionText)
            }
            Spacer()
            ForEach([ViewMode.details, .largeIcons, .extraLargeIcons]) { mode in
                ToolButton(symbol: mode.symbol, help: mode.title, selected: model.viewMode == mode, compact: true) {
                    model.viewMode = mode
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(Theme.chrome)
    }

    private var itemCountText: String {
        let n = model.displayItems.count
        let text = n == 1 ? String(localized: "\(n) item") : String(localized: "\(n) itens")
        if model.isSearchActive && n >= SearchEngine.maxResults {
            return String(localized: "\(text) (limite atingido)")
        }
        return text
    }

    private var selectionText: String {
        let selected = model.selectedItems
        let n = selected.count
        var text = n == 1 ? String(localized: "\(n) item selecionado") : String(localized: "\(n) itens selecionados")
        let files = selected.compactMap(\.size)
        if !files.isEmpty && files.count == selected.count {
            text += "  " + Formatters.size(files.reduce(0, +))
        }
        return text
    }
}
