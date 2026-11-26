import AppKit
import SwiftUI

/// As abas de uma janela. Cada aba tem seu próprio ExplorerModel (pasta, histórico, seleção).
@MainActor
final class TabsModel: ObservableObject {
    @Published private(set) var tabs: [ExplorerModel] = []
    @Published var selectedID: UUID
    /// Árvore de pastas do painel lateral, compartilhada pelas abas da janela.
    let tree = FolderTree()

    init() {
        let start: URL = AppSettings.startPage == .lastFolder
            ? (AppSettings.lastFolder ?? FileManager.default.homeDirectoryForCurrentUser)
            : FileManager.default.homeDirectoryForCurrentUser
        let first = ExplorerModel(start: start)
        if AppSettings.startPage == .home { first.showHome = true }
        selectedID = first.id
        tabs = [first]
        wire(first)
    }

    var current: ExplorerModel {
        tabs.first { $0.id == selectedID } ?? tabs[0]
    }

    func newTab(at url: URL? = nil) {
        let tab = ExplorerModel(start: url ?? FileManager.default.homeDirectoryForCurrentUser)
        // Nova aba sem pasta definida abre na Mesa de trabalho (como no Windows 11).
        if url == nil && AppSettings.startPage == .home { tab.showHome = true }
        wire(tab)
        let index = (tabs.firstIndex { $0.id == selectedID } ?? tabs.count - 1) + 1
        tabs.insert(tab, at: index)
        selectedID = tab.id
    }

    func duplicate(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        selectedID = id
        newTab(at: tab.currentURL)
    }

    /// Fecha a aba. Se for a última, fecha a janela.
    func close(_ id: UUID) {
        guard tabs.count > 1 else {
            NSApp.keyWindow?.close()
            return
        }
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if selectedID == id {
            selectedID = tabs[min(index, tabs.count - 1)].id
        }
    }

    func closeCurrent() { close(selectedID) }

    func closeOthers(_ id: UUID) {
        tabs.removeAll { $0.id != id }
        selectedID = id
    }

    func selectNext() { step(1) }
    func selectPrevious() { step(-1) }

    private func step(_ delta: Int) {
        guard let index = tabs.firstIndex(where: { $0.id == selectedID }) else { return }
        selectedID = tabs[(index + delta + tabs.count) % tabs.count].id
    }

    private func wire(_ tab: ExplorerModel) {
        tab.openInNewTab = { [weak self] url in self?.newTab(at: url) }
    }
}
