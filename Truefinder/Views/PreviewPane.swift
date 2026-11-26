import Quartz
import SwiftUI

/// Painel à direita: visualização do arquivo selecionado + detalhes (como os painéis do Windows).
struct PreviewPane: View {
    @ObservedObject var model: ExplorerModel

    var body: some View {
        let selected = model.selectedItems
        VStack(spacing: 0) {
            if selected.count == 1, let item = selected.first {
                preview(item)
                Divider()
                ScrollView { details(item).padding(14) }
                    .frame(maxHeight: 260)
            } else if selected.count > 1 {
                ContentUnavailableView("\(selected.count) itens selecionados",
                                       systemImage: "square.stack.3d.up",
                                       description: Text(totalSize(selected)))
            } else {
                ContentUnavailableView("Selecione um arquivo para visualizar.",
                                       systemImage: "eye")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.content)
    }

    @ViewBuilder
    private func preview(_ item: FileItem) -> some View {
        if item.isDirectory {
            FileIconView(item: item, size: 96)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            QuickLookPreview(url: item.url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func details(_ item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FileIconView(item: item, size: 32)
                Text(item.name)
                    .font(.headline)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                row("Tipo", item.kind)
                if let size = item.size { row("Tamanho", Formatters.size(size)) }
                if let m = item.modified { row("Modificado", Formatters.date.string(from: m)) }
                if let c = item.created { row("Criado", Formatters.date.string(from: c)) }
                row("Local", (item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
            }
            .font(.system(size: 12))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled).lineLimit(3)
        }
    }

    private func totalSize(_ items: [FileItem]) -> String {
        let sizes = items.compactMap(\.size)
        guard !sizes.isEmpty else { return "" }
        let total = Formatters.size(sizes.reduce(0, +))
        return sizes.count < items.count ? String(localized: "\(total) (sem contar pastas)") : total
    }
}

/// Visualização do Quick Look embutida (PDF, imagens, vídeos, textos, Office…).
struct QuickLookPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.autostarts = true
        view.shouldCloseWithWindow = false
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if (view.previewItem as? NSURL) != (url as NSURL) {
            view.previewItem = url as NSURL
        }
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) {
        view.close()
    }
}
