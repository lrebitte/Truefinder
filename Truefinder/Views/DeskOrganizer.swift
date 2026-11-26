import SwiftUI
import UniformTypeIdentifiers

/// Seções da Mesa de trabalho (a ordem é escolhida pelo usuário arrastando o título).
enum DeskSection: String, CaseIterable, Identifiable {
    case quickAccess, apps, disks, favorites, recents
    var id: Self { self }

    var title: String {
        switch self {
        case .quickAccess: String(localized: "Acesso rápido")
        case .apps: String(localized: "Apps")
        case .disks: String(localized: "Discos")
        case .favorites: String(localized: "Favoritos")
        case .recents: String(localized: "Recentes")
        }
    }

    var symbol: String {
        switch self {
        case .quickAccess: "pin.fill"
        case .apps: "square.grid.3x3.fill"
        case .disks: "internaldrive.fill"
        case .favorites: "star.fill"
        case .recents: "clock.fill"
        }
    }

    /// Lista que pode ser reordenada (Discos e Recentes vêm do sistema).
    var list: QuickAccessStore.DeskList? {
        switch self {
        case .quickAccess: .pinned
        case .apps: .apps
        case .favorites: .favorites
        case .disks, .recents: nil
        }
    }
}

/// O que está sendo arrastado dentro da Mesa de trabalho (vai como texto no arraste).
/// As seções são identificadas pela chave: as de fábrica ("apps", "favorites"…) ou "custom:<id>".
enum DeskPayload {
    case section(String)
    case item(String, URL)

    private static let prefix = "truefinder-desk"

    static func item(_ section: DeskSection, _ url: URL) -> DeskPayload { .item(section.rawValue, url) }

    var string: String {
        switch self {
        case .section(let key): "\(Self.prefix)|section|\(key)"
        case .item(let key, let url): "\(Self.prefix)|item-\(key)|\(url.path)"
        }
    }

    init?(_ string: String) {
        let parts = string.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == Self.prefix else { return nil }
        if parts[1] == "section" {
            self = .section(parts[2])
        } else if parts[1].hasPrefix("item-") {
            self = .item(String(parts[1].dropFirst(5)), URL(fileURLWithPath: parts[2]))
        } else {
            return nil
        }
    }
}

/// Deixa uma área arrastável (opcional) e pronta para receber: arquivos de fora ou itens/seções da Mesa.
/// Mostra uma borda azul enquanto algo está sobre ela.
struct DeskDropTarget: ViewModifier {
    var dragPayload: String? = nil
    var onFiles: ([URL]) -> Bool
    var onDesk: (DeskPayload) -> Bool
    @State private var targeted = false

    init(dragPayload: String? = nil, onFiles: @escaping ([URL]) -> Bool, onDesk: @escaping (DeskPayload) -> Bool) {
        self.dragPayload = dragPayload
        self.onFiles = onFiles
        self.onDesk = onDesk
    }

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .opacity(targeted ? 1 : 0)
                    .allowsHitTesting(false)
            )
            .modifier(OptionalDrag(payload: dragPayload))
            .onDrop(of: [.fileURL, .plainText], isTargeted: $targeted) { providers in
                guard let first = providers.first else { return false }
                // Arquivos vindos do Finder, da Mesa do Mac ou da lista do Truefinder.
                if first.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    let group = DispatchGroup()
                    var urls: [URL] = []
                    let lock = NSLock()
                    for provider in providers where provider.canLoadObject(ofClass: URL.self) {
                        group.enter()
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in
                            if let url, url.isFileURL { lock.lock(); urls.append(url); lock.unlock() }
                            group.leave()
                        }
                    }
                    group.notify(queue: .main) { if !urls.isEmpty { _ = onFiles(urls) } }
                    return true
                }
                // Item ou seção da própria Mesa de trabalho.
                guard first.canLoadObject(ofClass: NSString.self) else { return false }
                _ = first.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? String, let payload = DeskPayload(text) else { return }
                    DispatchQueue.main.async { _ = onDesk(payload) }
                }
                return true
            }
    }
}

private struct OptionalDrag: ViewModifier {
    let payload: String?
    func body(content: Content) -> some View {
        if let payload {
            content.onDrag { NSItemProvider(object: payload as NSString) }
        } else {
            content
        }
    }
}

/// Título de seção: arrastável (alça ≡), renomeável (clique duplo ou clique direito)
/// e com o menu Nova seção / Excluir seção.
struct SectionHeader<Trailing: View>: View {
    let key: String
    let defaultTitle: String
    let symbol: String
    @ViewBuilder var trailing: () -> Trailing
    @ObservedObject private var store = QuickAccessStore.shared
    @State private var hover = false
    @State private var editing = false
    @State private var draft = ""
    @State private var confirmDelete = false
    @FocusState private var fieldFocused: Bool

    init(section: DeskSection, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.key = section.rawValue
        self.defaultTitle = section.title
        self.symbol = section.symbol
        self.trailing = trailing
    }

    init(key: String, defaultTitle: String, symbol: String, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.key = key
        self.defaultTitle = defaultTitle
        self.symbol = symbol
        self.trailing = trailing
    }

    private var title: String { store.title(for: key, default: defaultTitle) }
    private var isCustom: Bool { store.isCustom(key) }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .opacity(hover ? 1 : 0)
                .help("Arraste para mudar a ordem das seções")
            Image(systemName: symbol).font(.headline)
            if editing {
                TextField("Nome da seção", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)
                    .frame(maxWidth: 280)
                    .focused($fieldFocused)
                    .onSubmit(commit)
                    .onExitCommand { editing = false }
                    .onChange(of: fieldFocused) { _, focused in if !focused && editing { commit() } }
            } else {
                Text(title)
                    .font(.headline)
                    .onTapGesture(count: 2) { startEditing() }
                    .help("Clique duplo para renomear")
            }
            Spacer()
            trailing()
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onDrag { NSItemProvider(object: DeskPayload.section(key).string as NSString) }
        .contextMenu {
            Button("Renomear seção") { startEditing() }
            if !isCustom && store.isRenamed(key) {
                Button("Voltar ao nome original (\(defaultTitle))") { store.renameSection(key, to: "") }
            }
            Divider()
            Button("Nova seção abaixo") { store.createSection(after: key) }
            if isCustom {
                Divider()
                Button("Excluir seção…", role: .destructive) { confirmDelete = true }
            }
        }
        .confirmationDialog("Excluir a seção “\(title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir seção", role: .destructive) { withAnimation { store.deleteSection(key) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Só a seção sai da Mesa de trabalho. Os arquivos, pastas e apps continuam onde estão.")
        }
        .onAppear { if store.renamingKey == key { startEditing() } }
        .onChange(of: store.renamingKey) { _, new in if new == key { startEditing() } }
    }

    private func startEditing() {
        draft = title
        editing = true
        DispatchQueue.main.async { fieldFocused = true }
        if store.renamingKey == key { store.renamingKey = nil }
    }

    private func commit() {
        editing = false
        store.renameSection(key, to: draft)
    }
}
