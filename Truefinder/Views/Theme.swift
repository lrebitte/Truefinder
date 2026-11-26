import SwiftUI

/// Cores e estilos inspirados no Windows 11, com suporte a tema claro e escuro.
enum Theme {
    static let chrome = Color(nsColor: .windowBackgroundColor)
    static let content = Color(nsColor: .textBackgroundColor)
    static let field = Color(nsColor: .controlBackgroundColor)
    static let fieldBorder = Color.primary.opacity(0.14)
    static let tabStrip = Color(nsColor: .underPageBackgroundColor)
    static let folder = Color(red: 0.99, green: 0.78, blue: 0.27)
}

/// Botão só com ícone que ganha fundo ao passar o mouse.
struct ToolButton: View {
    let symbol: String
    let help: String
    var enabled = true
    var selected = false
    var compact = false
    var shortcut: KeyboardShortcut? = nil
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 11 : 14))
                .frame(width: compact ? 22 : 30, height: compact ? 18 : 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut)
        .foregroundStyle(selected ? Color.accentColor : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(selected ? Color.accentColor.opacity(0.15)
                      : (hover && enabled ? Color.primary.opacity(0.08) : .clear))
        )
        .onHover { hover = $0 }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .help(help)
    }
}

/// Estilo dos itens da barra de endereço.
struct HoverButtonStyle: ButtonStyle {
    var horizontalPadding: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        HoverBody(configuration: configuration, horizontalPadding: horizontalPadding)
    }

    private struct HoverBody: View {
        let configuration: Configuration
        let horizontalPadding: CGFloat
        @State private var hover = false

        var body: some View {
            configuration.label
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : (hover ? 0.07 : 0)))
                )
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}
