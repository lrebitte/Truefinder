import AppKit
import CoreServices

/// Situação de uma permissão do macOS.
enum PermissionStatus: Equatable {
    case granted, denied, notAsked, unknown

    var text: String {
        switch self {
        case .granted: String(localized: "Permitido")
        case .denied: String(localized: "Negado")
        case .notAsked: String(localized: "Ainda não pedido")
        case .unknown: String(localized: "Verificando…")
        }
    }
}

/// Verifica e pede as permissões que o Truefinder usa.
/// A Apple não permite pedir tudo num único aviso: o Acesso Total ao Disco só pode ser ligado
/// pelo usuário nos Ajustes; a Automação gera um aviso por app controlado (Finder, Terminal).
@MainActor
final class PermissionsManager: ObservableObject {
    static let shared = PermissionsManager()
    static let onboardingDoneKey = "permissionsOnboardingDone"
    /// O usuário pediu para não mostrar mais o assistente ao abrir.
    static let neverShowKey = "permissionsNeverShow"

    /// Mostrar o assistente ao abrir: enquanto faltar o Acesso Total ao Disco (e o usuário não recusou de vez).
    nonisolated static var shouldShowAtLaunch: Bool {
        !UserDefaults.standard.bool(forKey: neverShowKey) && !checkFullDiskAccess()
    }

    @Published private(set) var fullDiskAccess = PermissionStatus.unknown
    @Published private(set) var finder = PermissionStatus.unknown
    @Published private(set) var terminal = PermissionStatus.unknown
    @Published private(set) var requesting = false
    /// O usuário abriu os Ajustes do Acesso Total ao Disco nesta sessão (sugere reiniciar).
    @Published var openedDiskSettings = false

    private var timer: Timer?

    static let finderID = "com.apple.finder"
    static let terminalID = "com.apple.Terminal"

    var allGranted: Bool { fullDiskAccess == .granted && finder == .granted && terminal == .granted }

    // MARK: Atualização automática do status enquanto a janela está aberta

    func startWatching() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        fullDiskAccess = Self.checkFullDiskAccess() ? .granted : .denied
        Task.detached(priority: .utility) {
            let f = Self.automationStatus(Self.finderID, ask: false)
            let t = Self.automationStatus(Self.terminalID, ask: false)
            await MainActor.run {
                let manager = PermissionsManager.shared
                // Só atualiza se souber a resposta (app fechado = mantém o que já sabia).
                if f != .unknown { manager.finder = f } else if manager.finder == .unknown { manager.finder = .notAsked }
                if t != .unknown { manager.terminal = t } else if manager.terminal == .unknown { manager.terminal = .notAsked }
            }
        }
    }

    // MARK: Pedidos

    /// "Permitir tudo": Finder, depois Terminal, depois abre o Acesso Total ao Disco.
    func requestAll() {
        Task {
            if finder != .granted { await request(Self.finderID) }
            if terminal != .granted { await request(Self.terminalID) }
            if fullDiskAccess != .granted { openFullDiskAccessSettings() }
        }
    }

    func requestFinder() { Task { await request(Self.finderID) } }
    /// Pede o controle do Finder e espera a resposta (usado pela Lixeira).
    func requestFinderAndWait() async -> PermissionStatus {
        await request(Self.finderID)
        return finder
    }
    func requestTerminal() { Task { await request(Self.terminalID) } }

    /// Mostra o aviso do macOS ("O Truefinder quer controlar o …"). O app controlado precisa estar aberto;
    /// se não estiver, abre escondido e fecha de novo depois.
    private func request(_ bundleID: String) async {
        requesting = true
        defer { requesting = false }
        var launched: NSRunningApplication?
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.hides = true
            launched = try? await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        let status = await Task.detached { Self.automationStatus(bundleID, ask: true) }.value
        if bundleID == Self.finderID { finder = status } else { terminal = status }
        // Fecha o Terminal se fomos nós que abrimos só para perguntar.
        if let launched, bundleID == Self.terminalID {
            try? await Task.sleep(nanoseconds: 300_000_000)
            launched.terminate()
        }
        if status == .denied { openAutomationSettings() }
    }

    nonisolated private static func automationStatus(_ bundleID: String, ask: Bool) -> PermissionStatus {
        var target = AEAddressDesc()
        let bytes = Array(bundleID.utf8)
        let created = bytes.withUnsafeBufferPointer {
            AECreateDesc(DescType(typeApplicationBundleID), $0.baseAddress, $0.count, &target)
        }
        guard created == noErr else { return .unknown }
        defer { AEDisposeDesc(&target) }
        let result = AEDeterminePermissionToAutomateTarget(&target, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        switch Int(result) {
        case Int(noErr): return .granted
        case Int(errAEEventNotPermitted): return .denied
        case Int(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .unknown // ex.: o app não está aberto (procNotFound)
        }
    }

    /// Pastas que só podem ser lidas com o Acesso Total ao Disco.
    nonisolated static func checkFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let probes = [".Trash", "Library/Safari", "Library/Mail"].map { home.appendingPathComponent($0).path }
        return probes.contains { (try? FileManager.default.contentsOfDirectory(atPath: $0)) != nil }
    }

    // MARK: Ajustes do Sistema

    func openFullDiskAccessSettings() {
        openedDiskSettings = true
        Permissions.openFullDiskAccessSettings()
    }

    func openAutomationSettings() {
        for string in ["x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation",
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"] {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Mostra o Truefinder no Finder (para arrastar para a lista dos Ajustes, se ele não aparecer lá).
    func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    /// O Acesso Total ao Disco só vale depois de reabrir o app.
    func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    var onboardingDone: Bool {
        get { UserDefaults.standard.bool(forKey: Self.onboardingDoneKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.onboardingDoneKey) }
    }
}
