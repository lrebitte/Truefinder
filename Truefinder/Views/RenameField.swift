import AppKit
import SwiftUI

/// Campo de renomear direto na lista (F2), como no Windows: já vem com o nome selecionado
/// sem a extensão. Enter confirma, Esc cancela, clicar fora confirma.
struct RenameField: NSViewRepresentable {
    @Binding var text: String
    var selectWholeName = false
    var alignment: NSTextAlignment = .left
    var onCommit: () -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.delegate = context.coordinator
        field.isBordered = true
        field.isBezeled = true
        field.bezelStyle = .squareBezel
        field.focusRingType = .exterior
        field.alignment = alignment
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.lineBreakMode = .byTruncatingMiddle
        field.usesSingleLineMode = true
        DispatchQueue.main.async {
            guard let window = field.window else { return }
            window.makeFirstResponder(field)
            if let editor = field.currentEditor() {
                let name = field.stringValue as NSString
                let base = selectWholeName ? name : (name.deletingPathExtension as NSString)
                editor.selectedRange = NSRange(location: 0, length: base.length)
            }
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: RenameField
        private var finished = false

        init(_ parent: RenameField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                finish(commit: true)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                finish(commit: false)
                return true
            default:
                return false
            }
        }

        func controlTextDidEndEditing(_ note: Notification) {
            finish(commit: true) // clicou fora: confirma, como no Windows
        }

        private func finish(commit: Bool) {
            guard !finished else { return }
            finished = true
            commit ? parent.onCommit() : parent.onCancel()
        }
    }
}
