import SwiftUI

/// Assistente "Permissões do Truefinder" (abre na primeira vez e em Configurações → Permissões).
struct PermissionsView: View {
    @ObservedObject private var permissions = PermissionsManager.shared
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage(PermissionsManager.neverShowKey) private var neverShow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.none).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bem-vindo ao Truefinder").font(.title.weight(.bold))
                    Text("Para funcionar como um gerenciador de arquivos completo, o Truefinder precisa de algumas permissões do macOS. Você pode mudar tudo depois em Configurações → Permissões.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 10) {
                PermissionRow(
                    symbol: "externaldrive.fill.badge.checkmark",
                    title: "Acesso Total ao Disco",
                    detail: "Uma chave só libera Mesa, Documentos, Downloads, iCloud, discos externos, a Lixeira e o Uso do disco completo — sem avisos pasta por pasta.",
                    status: permissions.fullDiskAccess
                ) {
                    if permissions.fullDiskAccess != .granted {
                        Button("Abrir Ajustes") { permissions.openFullDiskAccessSettings() }
                            .buttonStyle(.borderedProminent)
                    }
                } extra: {
                    if permissions.fullDiskAccess != .granted && permissions.openedDiskSettings {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Nos Ajustes: ative o **Truefinder** na lista. Se ele não aparecer, clique em **+** e escolha o app, ou arraste-o para a lista.")
                            HStack {
                                Button("Mostrar o Truefinder no Finder") { permissions.revealApp() }
                                Button("Já ativei — reabrir o Truefinder") { permissions.relaunch() }
                            }
                            .controlSize(.small)
                        }
                        .font(.system(size: 11))
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.08)))
                    }
                }

                PermissionRow(
                    symbol: "trash.fill",
                    title: "Controlar o Finder",
                    detail: "Usado para “Esvaziar Lixeira” em todos os discos.",
                    status: permissions.finder
                ) {
                    automationButton(permissions.finder, ask: permissions.requestFinder)
                } extra: { EmptyView() }

                PermissionRow(
                    symbol: "terminal.fill",
                    title: "Controlar o Terminal",
                    detail: "Usado em “Abrir no Terminal” para deixar o nome do arquivo já digitado.",
                    status: permissions.terminal
                ) {
                    automationButton(permissions.terminal, ask: permissions.requestTerminal)
                } extra: { EmptyView() }
            }

            Text("A Apple não permite pedir tudo num único aviso: o Acesso Total ao Disco só pode ser ligado por você nos Ajustes, e cada app controlado gera o seu próprio aviso. O botão abaixo faz tudo em sequência.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Pular por enquanto") { finish() }
                Toggle("Não mostrar de novo", isOn: $neverShow)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .help("Sem isso, este assistente aparece ao abrir o Truefinder enquanto faltar o Acesso Total ao Disco")
                Spacer()
                if permissions.requesting { ProgressView().controlSize(.small) }
                if permissions.allGranted {
                    Button("Concluir") { finish() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Permitir tudo") { permissions.requestAll() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(permissions.requesting)
                }
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear { permissions.startWatching() }
        .onDisappear {
            permissions.stopWatching()
            permissions.onboardingDone = true
        }
    }

    @ViewBuilder
    private func automationButton(_ status: PermissionStatus, ask: @escaping () -> Void) -> some View {
        switch status {
        case .granted: EmptyView()
        case .denied: Button("Abrir Ajustes") { permissions.openAutomationSettings() }
        default: Button("Permitir", action: ask).disabled(permissions.requesting)
        }
    }

    private func finish() {
        permissions.onboardingDone = true
        dismissWindow(id: "permissions")
    }
}

private struct PermissionRow<Action: View, Extra: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let status: PermissionStatus
    @ViewBuilder let action: () -> Action
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title).font(.system(size: 13, weight: .semibold))
                        StatusBadge(status: status)
                    }
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                action()
            }
            extra()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(status == .granted ? Color.green.opacity(0.5) : Color.primary.opacity(0.08)))
        .animation(.easeInOut(duration: 0.2), value: status)
    }
}

private struct StatusBadge: View {
    let status: PermissionStatus

    var body: some View {
        let (symbol, color): (String, Color) = switch status {
        case .granted: ("checkmark.circle.fill", .green)
        case .denied: ("xmark.circle.fill", .red)
        case .notAsked: ("exclamationmark.circle.fill", .orange)
        case .unknown: ("clock", .secondary)
        }
        Label(status.text, systemImage: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}
