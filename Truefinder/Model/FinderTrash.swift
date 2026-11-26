import AppKit

/// Lê e mexe na Lixeira pelo Finder (Automação). Assim dá para ver a Lixeira autorizando
/// direto na tela ("O Truefinder quer controlar o Finder — Permitir"), sem precisar ligar o
/// Acesso Total ao Disco nos Ajustes.
enum FinderTrash {
    enum Failure: Error {
        case notAllowed      // usuário negou (ou ainda não respondeu) o controle do Finder
        case other(String)
    }

    /// Itens da Lixeira (de todos os discos).
    static func list() -> Result<[FileItem], Failure> {
        let script = """
        tell application "Finder"
            set theItems to every item of trash
            set out to {}
            repeat with i in theItems
                set s to 0
                try
                    set s to physical size of i
                end try
                if s is missing value then set s to 0
                set isFolder to (class of i is folder)
                set end of out to {URL of i, name of i, s, modification date of i, kind of i, isFolder}
            end repeat
            return out
        end tell
        """
        switch run(script) {
        case .failure(let f):
            return .failure(f)
        case .success(let result):
            var items: [FileItem] = []
            guard result.numberOfItems > 0 else { return .success([]) }
            for i in 1...result.numberOfItems {
                guard let row = result.atIndex(i), row.numberOfItems >= 6,
                      let urlString = row.atIndex(1)?.stringValue,
                      let url = URL(string: urlString) else { continue }
                let name = row.atIndex(2)?.stringValue ?? url.lastPathComponent
                let size = row.atIndex(3).map { Int64($0.doubleValue) } ?? 0
                let date = row.atIndex(4)?.dateValue
                let kind = row.atIndex(5)?.stringValue ?? String(localized: "Arquivo")
                let isFolder = row.atIndex(6)?.booleanValue ?? false
                items.append(FileItem(url: url, name: name, isDirectory: isFolder,
                                      size: isFolder ? nil : size, modified: date,
                                      kind: isFolder ? String(localized: "Pasta de arquivos") : kind))
            }
            return .success(items)
        }
    }

    /// Tira itens da Lixeira, movendo-os para uma pasta (o Finder tem acesso, o Truefinder não precisa ter).
    static func move(_ urls: [URL], to folder: URL) -> String? {
        let list = urls.map { "POSIX file \(quote($0.path))" }.joined(separator: ", ")
        let script = """
        tell application "Finder"
            move {\(list)} to (POSIX file \(quote(folder.path)) as alias)
        end tell
        """
        if case .failure(let f) = run(script) {
            if case .other(let message) = f { return message }
            return String(localized: "O Truefinder não tem permissão para controlar o Finder.")
        }
        return nil
    }

    private static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func run(_ source: String) -> Result<NSAppleEventDescriptor, Failure> {
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error), error == nil else {
            let code = error?[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 || code == -1744 { return .failure(.notAllowed) }
            return .failure(.other(error?[NSAppleScript.errorMessage] as? String ?? String(localized: "Erro \(code)")))
        }
        return .success(result)
    }
}
