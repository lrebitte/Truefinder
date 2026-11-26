import SwiftUI

@main
struct TruefinderApp: App {
    init() {
        // Inicia a verificação automática de atualizações.
        _ = Updater.shared
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 720)
        .commands {
            AboutCommands()
            TabCommands()
            UndoCommands()
            UpdateCommands()
            PermissionsCommands()
        }

        Window("Permissões do Truefinder", id: "permissions") {
            PermissionsView()
        }
        .windowResizability(.contentSize)

        Window("Sobre o Truefinder", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        Settings {
            SettingsView()
        }
    }
}

/// Menu Arquivo: abas.
struct TabCommands: Commands {
    @FocusedObject private var tabs: TabsModel?

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Nova aba") { tabs?.newTab() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(tabs == nil)
            Button("Fechar aba") { tabs?.closeCurrent() }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(tabs == nil)
            Divider()
            Button("Próxima aba") { tabs?.selectNext() }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled(tabs == nil)
            Button("Aba anterior") { tabs?.selectPrevious() }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled(tabs == nil)
            Divider()
            Button("Conectar a servidor…") { tabs?.current.showConnectServer = true }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(tabs == nil)
        }
    }
}

/// Editar → Desfazer (⌘Z): desfaz operações de arquivo. Num campo de texto, desfaz o texto.
struct UndoCommands: Commands {
    @ObservedObject private var operations = FileOperations.shared

    private var editingText: Bool {
        NSApp.keyWindow?.firstResponder is NSText
    }

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button(operations.undoTitle) {
                if editingText {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else {
                    operations.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            Button("Refazer") {
                NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }
}

/// Ajuda → "Permissões do Truefinder…"
struct PermissionsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Permissões do Truefinder…") { openWindow(id: "permissions") }
            Divider()
            Link("Site do Truefinder", destination: URL(string: "https://truefinder.app")!)
        }
    }
}
