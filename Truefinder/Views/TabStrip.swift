import SwiftUI

/// Faixa de abas no topo da janela, no estilo do Windows 11.
struct TabStrip: View {
    @ObservedObject var tabs: TabsModel

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(tabs.tabs) { tab in
                TabItemView(tab: tab,
                            selected: tab.id == tabs.selectedID,
                            canClose: true,
                            onSelect: { tabs.selectedID = tab.id },
                            onClose: { tabs.close(tab.id) })
                    .contextMenu {
                        Button("Nova aba") { tabs.newTab() }
                        Button("Duplicar aba") { tabs.duplicate(tab.id) }
                        Divider()
                        Button("Fechar aba") { tabs.close(tab.id) }
                        Button("Fechar outras abas") { tabs.closeOthers(tab.id) }
                            .disabled(tabs.tabs.count < 2)
                    }
            }
            Button { tabs.newTab() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverButtonStyle(horizontalPadding: 0))
            .help("Nova aba (⌘T)")
            .padding(.bottom, 4)

            // Espaço vazio: arrasta a janela, como numa barra de título.
            Color.clear
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .allowsWindowActivationEvents(true)
        }
        .padding(.leading, 80) // espaço para os botões de fechar/minimizar/maximizar
        .padding(.top, 6)
        .frame(height: 40)
        .background(Theme.tabStrip)
    }
}

private struct TabItemView: View {
    @ObservedObject var tab: ExplorerModel
    let selected: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: tab.showHome ? "rectangle.3.group.fill"
                  : tab.showMonitor ? "gauge.with.dots.needle.67percent"
                  : tab.diskUsage != nil ? "chart.pie.fill"
                  : tab.isTrash ? "trash.fill"
                  : tab.isSearchActive ? "magnifyingglass" : "folder.fill")
                .font(.system(size: 12))
                .foregroundStyle(tab.isSpecialPage ? Color.accentColor
                                 : (tab.isSearchActive || tab.isTrash) ? Color.secondary : Theme.folder)
            Text(tab.tabTitle)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverButtonStyle(horizontalPadding: 0))
            .opacity(selected || hover ? 1 : 0)
            .help("Fechar aba (⌘W)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minWidth: 120, idealWidth: 220, maxWidth: 240, minHeight: 34, maxHeight: 34)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7)
                .fill(selected ? Theme.chrome : (hover ? Color.primary.opacity(0.05) : .clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hover = $0 }
    }
}
