import SwiftUI

/// Janela Configurações (⌘,).
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("Geral", systemImage: "gearshape") }
            UpdateSettings()
                .tabItem { Label("Atualizações", systemImage: "arrow.down.circle") }
            PermissionSettings()
                .tabItem { Label("Permissões", systemImage: "lock.shield") }
        }
        .frame(width: 540, height: 460)
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppSettings.startPageKey) private var startPage = StartPage.home.rawValue
    @AppStorage(AppSettings.defaultViewModeKey) private var viewMode = ViewMode.details.rawValue
    @AppStorage(AppSettings.showHiddenKey) private var showHidden = false
    @AppStorage(AppSettings.confirmTrashKey) private var confirmTrash = false
    @AppStorage("openMediaInViewer") private var openMedia = true
    @AppStorage(RecentFiles.enabledKey) private var showRecents = true
    @State private var cleared = false
    @State private var language = AppLanguage.chosen ?? ""
    @State private var languageChanged = false

    var body: some View {
        Form {
            Section {
                Picker("Idioma", selection: Binding(
                    get: { language },
                    set: { code in
                        language = code
                        AppLanguage.choose(code.isEmpty ? nil : code)
                        languageChanged = true
                    })) {
                    Text("Automático — \(AppLanguage.name(for: AppLanguage.system))").tag("")
                    Divider()
                    ForEach(AppLanguage.supported, id: \.code) { lang in
                        Text(verbatim: lang.name).tag(lang.code)
                    }
                }
                if languageChanged {
                    HStack {
                        Text("O idioma muda depois de reabrir o Truefinder.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reabrir agora") { AppLanguage.relaunch() }
                    }
                }
            }

            Picker("Abrir novas janelas em", selection: $startPage) {
                ForEach(StartPage.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Picker("Exibição padrão", selection: $viewMode) {
                ForEach(ViewMode.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Toggle("Mostrar itens ocultos", isOn: $showHidden)
            Toggle("Abrir fotos e vídeos no visualizador do Truefinder", isOn: $openMedia)
            Toggle("Pedir confirmação antes de mover para a Lixeira", isOn: $confirmTrash)
            Text("As mudanças valem para as próximas abas e janelas.")
                .font(.caption).foregroundStyle(.secondary)

            Section("Privacidade") {
                Toggle("Mostrar arquivos recentes na Mesa de trabalho", isOn: Binding(
                    get: { showRecents },
                    set: { on in
                        showRecents = on
                        if !on { RecentFiles.shared.disable() } else { RecentFiles.shared.refresh() }
                    }))
                Text("Desligado, o Truefinder não mostra nem registra os arquivos que você abre.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Limpar histórico de Recentes") {
                        RecentFiles.shared.clearAll()
                        cleared = true
                    }
                    if cleared { Label("Limpo", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct UpdateSettings: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        Form {
            Toggle("Instalar atualizações automaticamente", isOn: Binding(
                get: { updater.automaticallyDownloads },
                set: { updater.automaticallyDownloads = $0; updater.objectWillChange.send() }))
            Text("O Truefinder procura versões novas ao abrir e a cada hora. Quando há, aparece um aviso com as novidades.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Verificar atualizações agora") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
        .formStyle(.grouped)
    }
}

private struct PermissionSettings: View {
    @State private var fullDiskAccess = Self.hasFullDiskAccess()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            LabeledContent("Acesso Total ao Disco") {
                HStack {
                    Image(systemName: fullDiskAccess ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(fullDiskAccess ? .green : .orange)
                    Text(fullDiskAccess ? String(localized: "Ativado") : String(localized: "Desativado"))
                }
            }
            Text("Necessário para ver a Lixeira, pastas protegidas do sistema e para o Uso do disco contar tudo. Depois de ativar, feche e abra o Truefinder.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Abrir o assistente de permissões…") { openWindow(id: "permissions") }
                    .buttonStyle(.borderedProminent)
                Button("Abrir Ajustes do Sistema") { Permissions.openFullDiskAccessSettings() }
                Button("Verificar de novo") { fullDiskAccess = Self.hasFullDiskAccess() }
            }
            Text("Automação (Terminal e Finder): o macOS pergunta na primeira vez que você usa “Abrir no Terminal” com um arquivo ou “Esvaziar Lixeira”.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    /// A pasta da Lixeira só pode ser lida com Acesso Total ao Disco.
    static func hasFullDiskAccess() -> Bool {
        PermissionsManager.checkFullDiskAccess()
    }
}
