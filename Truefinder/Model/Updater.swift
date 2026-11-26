import Combine
import Sparkle
import SwiftUI

/// Atualização automática com o Sparkle.
/// O app procura versão nova ao abrir e a cada hora; quando há, mostra o aviso
/// "Uma nova versão do Truefinder está disponível" com o botão "Instalar e reiniciar".
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private let controller = SPUStandardUpdaterController(startingUpdater: true,
                                                          updaterDelegate: nil,
                                                          userDriverDelegate: nil)
    @Published private(set) var canCheckForUpdates = false

    private init() {
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    var automaticallyDownloads: Bool {
        get { controller.updater.automaticallyDownloadsUpdates }
        set { controller.updater.automaticallyDownloadsUpdates = newValue }
    }
}

/// Menu Truefinder → "Verificar atualizações…"
struct UpdateCommands: Commands {
    @ObservedObject private var updater = Updater.shared

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Verificar atualizações…") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
            Toggle("Instalar atualizações automaticamente", isOn: Binding(
                get: { updater.automaticallyDownloads },
                set: { updater.automaticallyDownloads = $0; updater.objectWillChange.send() }))
        }
    }
}
