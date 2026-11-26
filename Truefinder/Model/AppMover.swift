import AppKit

/// Na primeira abertura fora da pasta Aplicativos (direto do .dmg ou de Downloads), oferece mover o app.
/// Rodando de outro lugar, o macOS "isola" o app num caminho temporário (App Translocation), e aí
/// as permissões podem não ficar guardadas e a atualização automática não consegue se instalar.
@MainActor
enum AppMover {
    private static let declinedKey = "moveToApplicationsDeclined"

    /// Retorna true se o app vai ser reaberto da pasta Aplicativos (não mostre mais nada).
    @discardableResult
    static func offerIfNeeded() -> Bool {
        let path = Bundle.main.bundlePath
        let userApps = NSHomeDirectory() + "/Applications/"
        guard !path.hasPrefix("/Applications/"), !path.hasPrefix(userApps),
              !path.contains("/Build/Products/"),           // compilação de desenvolvimento
              !UserDefaults.standard.bool(forKey: declinedKey) else { return false }

        let alert = NSAlert()
        alert.messageText = String(localized: "Mover o Truefinder para a pasta Aplicativos?")
        alert.informativeText = String(localized: "Assim ele se atualiza sozinho e o macOS guarda as permissões que você der. Fora da pasta Aplicativos, o macOS pode pedir as permissões de novo.")
        alert.icon = NSApp.applicationIconImage
        alert.addButton(withTitle: String(localized: "Mover para Aplicativos"))
        alert.addButton(withTitle: String(localized: "Agora não"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(localized: "Não perguntar de novo")
        let answer = alert.runModal()
        if alert.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: declinedKey) }
        guard answer == .alertFirstButtonReturn else { return false }

        let source = URL(fileURLWithPath: path)
        let destination = URL(fileURLWithPath: "/Applications/Truefinder.app")
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: destination.path) {
                try fm.trashItem(at: destination, resultingItemURL: nil) // versão antiga vai para a Lixeira
            }
            try fm.copyItem(at: source, to: destination)
        } catch {
            // Sem permissão para gravar em /Applications: pede a senha de administrador ao macOS.
            guard copyAsAdmin(source, to: destination) else {
                let fail = NSAlert()
                fail.messageText = String(localized: "Não foi possível mover o Truefinder.")
                fail.informativeText = String(localized: "Arraste o Truefinder para a pasta Aplicativos pelo Finder e abra-o de lá.")
                fail.runModal()
                return false
            }
        }
        relaunch(from: destination, removing: source)
        return true
    }

    private static func copyAsAdmin(_ source: URL, to destination: URL) -> Bool {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let shell = "rm -rf \(q(destination.path)) && /usr/bin/ditto \(q(source.path)) \(q(destination.path))"
        let script = "do shell script \"\(shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        return error == nil
    }

    private static func relaunch(from destination: URL, removing source: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        if source.path.hasPrefix("/Volumes/") {
            // A nova cópia ejeta o .dmg depois que esta fechar (enquanto rodamos dele, o disco está em uso).
            config.arguments = ["--eject-volume", "/Volumes/" + source.pathComponents[2]]
        }
        NSWorkspace.shared.openApplication(at: destination, configuration: config) { _, _ in
            DispatchQueue.main.async {
                if !source.path.hasPrefix("/Volumes/") && !source.path.contains("/AppTranslocation/") {
                    // Cópia que ficou em Downloads: vai para a Lixeira.
                    try? FileManager.default.trashItem(at: source, resultingItemURL: nil)
                }
                NSApp.terminate(nil)
            }
        }
    }

    /// Chamado ao abrir: ejeta o .dmg de instalação, se a cópia anterior pediu.
    static func handleLaunchArguments() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--eject-volume"), i + 1 < args.count else { return }
        let volume = URL(fileURLWithPath: args[i + 1])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            try? NSWorkspace.shared.unmountAndEjectDevice(at: volume)
        }
    }
}
