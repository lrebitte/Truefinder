import AppKit

/// Abre uma janela do Terminal numa pasta e deixa o nome de um arquivo digitado no prompt.
/// Usa o `print -z` do zsh (shell padrão do macOS), que coloca o texto na linha de comando
/// sem executar. Em outros shells, só entra na pasta.
enum TerminalLauncher {
    /// Retorna uma mensagem de erro para o usuário, ou nil se deu certo.
    @MainActor
    static func open(folder: URL, prefill file: URL) -> String? {
        var command = "cd \(shellQuote(folder.path)) && clear"
        if loginShell.hasSuffix("zsh") {
            command += " && print -rz -- \(shellQuote(prefillText(for: file)))"
        }
        let source = """
        set wasRunning to application "Terminal" is running
        tell application "Terminal"
            activate
            if wasRunning then
                do script "\(appleScriptEscape(command))"
            else
                do script "\(appleScriptEscape(command))" in window 1
            end if
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        if code == -1743 {
            return String(localized: "O Truefinder não tem permissão para controlar o Terminal, então abri só a pasta. Para preencher o nome do arquivo, libere em Ajustes do Sistema → Privacidade e Segurança → Automação → Truefinder → Terminal.")
        }
        return String(localized: "Não foi possível preparar o Terminal: \(error[NSAppleScript.errorMessage] as? String ?? String(localized: "erro \(code)"))")
    }

    /// Texto que fica no prompt: o nome (com aspas se precisar); executáveis e scripts como ./nome.
    static func prefillText(for file: URL) -> String {
        let name = file.lastPathComponent
        let quoted = needsQuoting(name) ? shellQuote(name) : name
        let runnable = ["sh", "command", "zsh", "bash", "py", "rb", "pl"].contains(file.pathExtension.lowercased())
            || FileManager.default.isExecutableFile(atPath: file.path)
        return runnable ? "./" + quoted : quoted
    }

    /// Shell de login do usuário (o app aberto pelo Dock nem sempre tem $SHELL).
    private static var loginShell: String {
        if let pw = getpwuid(getuid()), let shell = pw.pointee.pw_shell { return String(cString: shell) }
        return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }

    private static func needsQuoting(_ s: String) -> Bool {
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-+@%,/"))
        return s.unicodeScalars.contains { !safe.contains($0) }
    }

    /// 'texto' com aspas simples seguras para o shell.
    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
