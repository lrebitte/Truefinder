import Foundation
import UniformTypeIdentifiers

/// Texto da pesquisa interpretado. Junta a sintaxe do Windows (filtros, curingas) com a do Google
/// (aspas, OR, exclusão, operadores).
///
///   Karol                    nome (ou conteúdo) contém "karol", sem diferenciar maiúsculas e acentos
///   "Karol"                  exatamente "Karol": respeita maiúsculas, minúsculas e acentos
///   "nota fiscal"            a frase exata
///   .pfx   *.pfx             arquivos com a extensão .pfx
///   rel*2026   foto?.jpg     curingas: * = qualquer coisa, ? = um caractere (nome inteiro)
///   contrato OR proposta     um ou outro (também: |  e  OU)
///   contrato -rascunho       exclui itens com "rascunho" no nome
///   nome:Karol               só no nome        (também: intitle:)
///   conteúdo:Karol           só no conteúdo    (também: conteudo:, intext:, content:)
///   ext:pdf  filetype:pdf    extensão           (aceita lista: ext:pdf,docx)
///   tipo:imagem              pasta, documento, pdf, imagem, vídeo, música, zip, app, código
///   data:hoje  data:semana  data:"mês passado"  data:>01/10/2026  data:01/10/2026..15/10/2026
///   tamanho:>100MB  tamanho:grande  (vazio, minúsculo, pequeno, médio, grande, enorme, gigantesco)
struct SearchQuery {

    /// Um termo da pesquisa.
    struct Term {
        enum Scope { case any, name, content }

        let text: String
        /// Entre aspas: respeita maiúsculas, minúsculas e acentos.
        let exact: Bool
        let scope: Scope
        /// Curinga (* e ?) aplicado ao nome inteiro.
        private let regex: NSRegularExpression?
        /// Entre aspas: palavra/frase exata, com a mesma grafia (como no Google).
        private let exactRegex: NSRegularExpression?

        var isWildcard: Bool { regex != nil }

        init(_ text: String, exact: Bool = false, scope: Scope = .any) {
            self.text = text
            self.exact = exact
            self.scope = scope
            if text.contains("*") || text.contains("?") {
                // Curinga: vale para o nome inteiro, como no Windows.
                var pattern = "^"
                let source = exact ? text : text.folding(options: .diacriticInsensitive, locale: nil)
                for ch in source {
                    switch ch {
                    case "*": pattern += ".*"
                    case "?": pattern += "."
                    default: pattern += NSRegularExpression.escapedPattern(for: String(ch))
                    }
                }
                pattern += "$"
                regex = try? NSRegularExpression(pattern: pattern,
                                                 options: exact ? [] : [.caseInsensitive])
            } else {
                regex = nil
            }
            if exact && regex == nil {
                // Não pode ter letra ou número colado antes/depois: "Karol" não acha "Karolina".
                let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: text) + "(?![\\p{L}\\p{N}])"
                exactRegex = try? NSRegularExpression(pattern: pattern)
            } else {
                exactRegex = nil
            }
        }

        /// Confere o termo no nome do arquivo.
        func matchesName(_ name: String) -> Bool {
            if scope == .content { return false }
            if let regex {
                let target = exact ? name : name.folding(options: .diacriticInsensitive, locale: nil)
                return regex.firstMatch(in: target, range: NSRange(target.startIndex..., in: target)) != nil
            }
            if let exactRegex {
                return exactRegex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
            }
            return name.localizedStandardContains(text)
        }

        /// Trecho da consulta do Spotlight para este termo.
        func spotlight(includeContents: Bool) -> String {
            let t = SearchQuery.escape(text)
            let mods = exact ? "" : "cd"
            let nameClause = isWildcard
                ? "kMDItemFSName == \"\(t)\"\(mods)"
                : "kMDItemFSName == \"*\(t)*\"\(mods)"
            let contentClause = exact
                ? "kMDItemTextContent == \"\(t)\"w"
                : "kMDItemTextContent == \"\(t)*\"cdw"
            switch scope {
            case .name: return nameClause
            case .content: return contentClause
            case .any:
                return (includeContents && !isWildcard) ? "(\(nameClause) || \(contentClause))" : nameClause
            }
        }
    }

    enum Kind {
        case folder, document, image, video, audio, pdf, app, archive, code
    }

    /// Cláusulas ligadas por E; dentro de cada cláusula, termos ligados por OU.
    var clauses: [[Term]] = []
    var excluded: [Term] = []
    var extensions: [String] = []
    var kind: Kind?
    var modifiedAfter: Date?
    var modifiedBefore: Date?
    var minSize: Int64?
    var maxSize: Int64?

    var isEmpty: Bool {
        clauses.isEmpty && excluded.isEmpty && extensions.isEmpty && kind == nil
            && modifiedAfter == nil && modifiedBefore == nil && minSize == nil && maxSize == nil
    }

    var hasTerms: Bool { !clauses.isEmpty }

    // MARK: - Interpretação do texto

    static func parse(_ text: String) -> SearchQuery {
        var q = SearchQuery()
        var pendingOr = false

        func add(_ term: Term) {
            if pendingOr, !q.clauses.isEmpty {
                q.clauses[q.clauses.count - 1].append(term)
            } else {
                q.clauses.append([term])
            }
            pendingOr = false
        }

        for raw in tokenize(text) {
            // Operador OU (como no Google): OR, |, OU.
            if raw == "OR" || raw == "|" || raw == "OU" { pendingOr = true; continue }
            if raw == "AND" || raw == "E" || raw == "&" { continue }

            var token = raw
            var negate = false
            if token.hasPrefix("-"), token.count > 1 {
                negate = true
                token.removeFirst()
            }

            // Operadores chave:valor
            if !isQuoted(token), let colon = token.firstIndex(of: ":"), colon != token.startIndex {
                let key = normalize(String(token[..<colon]))
                let rawValue = String(token[token.index(after: colon)...])
                let value = unquote(rawValue)
                let exact = isQuoted(rawValue)
                switch key {
                case "nome", "name", "intitle", "arquivo":
                    let term = makeTerm(value, exact: exact, scope: .name)
                    if negate { q.excluded.append(term) } else { add(term) }
                    continue
                case "conteudo", "content", "intext", "texto":
                    if !negate { add(Term(value, exact: exact, scope: .content)) }
                    continue
                default:
                    if !negate, q.applyFilter(key: key, value: value) { pendingOr = false; continue }
                }
            }

            let exact = isQuoted(token)
            let value = unquote(token)
            guard !value.isEmpty else { continue }
            let term = makeTerm(value, exact: exact, scope: .any)
            if negate { q.excluded.append(term) } else { add(term) }
        }
        return q
    }

    /// ".pfx" vira "*.pfx" (extensão). Dentro de aspas, fica como texto literal.
    private static func makeTerm(_ value: String, exact: Bool, scope: Term.Scope) -> Term {
        if !exact, value.hasPrefix("."), value.count > 1, !value.dropFirst().contains(where: { $0 == "." || $0 == " " || $0 == "*" }) {
            return Term("*" + value, exact: false, scope: .name)
        }
        return Term(value, exact: exact, scope: scope)
    }

    /// Separa por espaços, mantendo trechos "entre aspas" juntos (inclusive em -"x" e nome:"x").
    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" || ch == "“" || ch == "”" { inQuotes.toggle(); current.append("\""); continue }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private static func isQuoted(_ s: String) -> Bool { s.count >= 2 && s.hasPrefix("\"") && s.hasSuffix("\"") }

    private static func unquote(_ s: String) -> String {
        isQuoted(s) ? String(s.dropFirst().dropLast()) : s.replacingOccurrences(of: "\"", with: "")
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }

    private mutating func applyFilter(key: String, value: String) -> Bool {
        let v = Self.normalize(value)
        switch key {
        case "ext", "extensao", "extension", "fileext", "filetype":
            extensions += v.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "*. ")) }
            return true
        case "tipo", "kind", "type":
            if let k = Self.kind(from: v) { kind = k; return true }
            extensions.append(v.trimmingCharacters(in: CharacterSet(charactersIn: "*.")))
            return true
        case "data", "date", "modificado", "datemodified", "modified":
            return applyDate(v)
        case "tamanho", "size":
            return applySize(v)
        default:
            return false
        }
    }

    private static func kind(from v: String) -> Kind? {
        switch v {
        case "pasta", "pastas", "folder", "folders", "diretorio": .folder
        case "documento", "documentos", "document", "documents", "doc": .document
        case "imagem", "imagens", "foto", "fotos", "picture", "pictures", "image", "images": .image
        case "video", "videos", "filme", "filmes", "movie", "movies": .video
        case "musica", "musicas", "audio", "audios", "music", "som": .audio
        case "pdf": .pdf
        case "app", "apps", "aplicativo", "aplicativos", "programa", "application": .app
        case "compactado", "compactados", "zip", "archive": .archive
        case "codigo", "code", "source": .code
        default: nil
        }
    }

    private mutating func applyDate(_ v: String) -> Bool {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        func start(of c: Calendar.Component) -> Date? { cal.dateInterval(of: c, for: now)?.start }
        switch v {
        case "hoje", "today":
            modifiedAfter = today
        case "ontem", "yesterday":
            modifiedAfter = cal.date(byAdding: .day, value: -1, to: today)
            modifiedBefore = today
        case "esta semana", "semana", "thisweek", "this week":
            modifiedAfter = start(of: .weekOfYear)
        case "semana passada", "lastweek", "last week":
            if let s = start(of: .weekOfYear) {
                modifiedAfter = cal.date(byAdding: .weekOfYear, value: -1, to: s)
                modifiedBefore = s
            }
        case "este mes", "mes", "thismonth", "this month":
            modifiedAfter = start(of: .month)
        case "mes passado", "lastmonth", "last month":
            if let s = start(of: .month) {
                modifiedAfter = cal.date(byAdding: .month, value: -1, to: s)
                modifiedBefore = s
            }
        case "este ano", "ano", "thisyear", "this year":
            modifiedAfter = start(of: .year)
        case "ano passado", "lastyear", "last year":
            if let s = start(of: .year) {
                modifiedAfter = cal.date(byAdding: .year, value: -1, to: s)
                modifiedBefore = s
            }
        default:
            if v.contains("..") {
                let parts = v.components(separatedBy: "..")
                guard parts.count == 2, let a = Self.date(parts[0]), let b = Self.date(parts[1]) else { return false }
                modifiedAfter = a
                modifiedBefore = cal.date(byAdding: .day, value: 1, to: b)
            } else if v.hasPrefix(">") || v.hasPrefix("<") {
                let op = v.prefix(1)
                guard let d = Self.date(String(v.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: "=")))) else { return false }
                if op == ">" { modifiedAfter = d } else { modifiedBefore = d }
            } else {
                guard let d = Self.date(v) else { return false }
                modifiedAfter = d
                modifiedBefore = cal.date(byAdding: .day, value: 1, to: d)
            }
        }
        return true
    }

    private static func date(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        for format in ["dd/MM/yyyy", "d/M/yyyy", "yyyy-MM-dd", "dd/MM/yy"] {
            f.dateFormat = format
            if let d = f.date(from: s.trimmingCharacters(in: .whitespaces)) { return d }
        }
        return nil
    }

    private mutating func applySize(_ v: String) -> Bool {
        let KB: Int64 = 1024, MB = KB * 1024, GB = MB * 1024
        // Faixas usadas pelo Windows Explorer.
        switch v {
        case "vazio", "empty": minSize = 0; maxSize = 0; return true
        case "minusculo", "tiny": minSize = 1; maxSize = 16 * KB; return true
        case "pequeno", "small": minSize = 16 * KB; maxSize = MB; return true
        case "medio", "medium": minSize = MB; maxSize = 128 * MB; return true
        case "grande", "large": minSize = 128 * MB; maxSize = GB; return true
        case "enorme", "huge": minSize = GB; maxSize = 4 * GB; return true
        case "gigantesco", "gigantic": minSize = 4 * GB; return true
        default: break
        }
        var s = v.replacingOccurrences(of: " ", with: "")
        var op: Character = "="
        if let first = s.first, first == ">" || first == "<" {
            op = first
            s.removeFirst()
            if s.first == "=" { s.removeFirst() }
        }
        guard let bytes = Self.bytes(s) else { return false }
        switch op {
        case ">": minSize = bytes
        case "<": maxSize = bytes
        default: minSize = bytes; maxSize = bytes
        }
        return true
    }

    private static func bytes(_ s: String) -> Int64? {
        let units: [(String, Double)] = [("gb", 1_073_741_824), ("mb", 1_048_576), ("kb", 1024), ("b", 1)]
        for (unit, factor) in units where s.hasSuffix(unit) {
            let number = s.dropLast(unit.count).replacingOccurrences(of: ",", with: ".")
            return Double(number).map { Int64($0 * factor) }
        }
        return Double(s.replacingOccurrences(of: ",", with: ".")).map { Int64($0) }
    }

    // MARK: - Verificação

    /// Todas as cláusulas batem com o nome (usado na varredura do disco).
    func nameMatchesTerms(_ name: String) -> Bool {
        clauses.allSatisfy { clause in clause.contains { $0.matchesName(name) } }
    }

    /// Resultado do Spotlight: cada cláusula precisa bater no nome, a não ser que o termo
    /// possa ter sido achado no conteúdo. Garante, por exemplo, que "Karol" não traga "Karolina".
    func acceptsSpotlightResult(name: String, includeContents: Bool) -> Bool {
        clauses.allSatisfy { clause in
            clause.contains { term in
                term.matchesName(name)
                    || term.scope == .content
                    || (includeContents && term.scope == .any && !term.isWildcard)
            }
        }
    }

    /// Confere os filtros (exclusões, extensão, tipo, data, tamanho). Não confere os termos.
    func matchesFilters(_ item: FileItem) -> Bool {
        let name = item.name
        if excluded.contains(where: { $0.matchesName(name) }) { return false }

        let ext = (name as NSString).pathExtension.lowercased()
        if !extensions.isEmpty && (item.isDirectory || !extensions.contains(ext)) { return false }

        if let kind, !Self.item(item, ext: ext, isKind: kind) { return false }

        if let modifiedAfter {
            guard let m = item.modified, m >= modifiedAfter else { return false }
        }
        if let modifiedBefore {
            guard let m = item.modified, m < modifiedBefore else { return false }
        }
        if minSize != nil || maxSize != nil {
            guard let size = item.size else { return false }
            if let minSize, size < minSize { return false }
            if let maxSize, size > maxSize { return false }
        }
        return true
    }

    /// Relevância, para ordenar os resultados como o Windows e o Google:
    /// nome idêntico > começa com o termo > palavra inteira > contém > só no conteúdo.
    func relevance(of name: String) -> Int {
        guard hasTerms else { return 0 }
        let base = (name as NSString).deletingPathExtension
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var score = 0
        for clause in clauses {
            for term in clause where term.matchesName(name) {
                if term.isWildcard {
                    score += 50
                } else if base.compare(term.text, options: opts) == .orderedSame {
                    score += 100
                } else if base.range(of: term.text, options: opts.union(.anchored)) != nil {
                    score += 60
                } else if base.range(of: "\\b" + NSRegularExpression.escapedPattern(for: term.text) + "\\b",
                                     options: opts.union(.regularExpression)) != nil {
                    score += 40
                } else {
                    score += 20
                }
                if term.exact || name.contains(term.text) { score += 5 } // mesma grafia
            }
        }
        return score == 0 ? 1 : score // 1 = encontrado só pelo conteúdo
    }

    private static let documentExtensions: Set<String> = [
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "rtf", "md",
        "odt", "ods", "odp", "csv", "pdf", "epub",
    ]
    private static let codeExtensions: Set<String> = [
        "swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "c", "cpp", "h", "m",
        "cs", "php", "html", "css", "json", "yml", "yaml", "xml", "sh", "sql", "dart",
    ]

    private static func item(_ item: FileItem, ext: String, isKind kind: Kind) -> Bool {
        if kind == .folder { return item.isDirectory }
        if kind == .app { return ext == "app" }
        if item.isDirectory { return false }
        switch kind {
        case .document: return documentExtensions.contains(ext)
        case .code: return codeExtensions.contains(ext)
        default: break
        }
        guard let type = UTType(filenameExtension: ext) else { return false }
        switch kind {
        case .image: return type.conforms(to: .image)
        case .video: return type.conforms(to: .movie) || type.conforms(to: .video)
        case .audio: return type.conforms(to: .audio)
        case .pdf: return type.conforms(to: .pdf)
        case .archive: return type.conforms(to: .archive)
        default: return false
        }
    }

    // MARK: - Spotlight

    func spotlightQueryString(includeContents: Bool) -> String {
        var parts: [String] = clauses.map { clause in
            let terms = clause.map { $0.spotlight(includeContents: includeContents) }
            return terms.count == 1 ? terms[0] : "(" + terms.joined(separator: " || ") + ")"
        }
        if !extensions.isEmpty {
            let exts = extensions.map { "kMDItemFSName == \"*.\(Self.escape($0))\"c" }
            parts.append("(" + exts.joined(separator: " || ") + ")")
        }
        switch kind {
        case .folder: parts.append("kMDItemContentType == \"public.folder\"")
        case .image: parts.append("kMDItemContentTypeTree == \"public.image\"")
        case .video: parts.append("kMDItemContentTypeTree == \"public.movie\"")
        case .audio: parts.append("kMDItemContentTypeTree == \"public.audio\"")
        case .pdf: parts.append("kMDItemContentType == \"com.adobe.pdf\"")
        case .app: parts.append("kMDItemContentType == \"com.apple.application-bundle\"")
        default: break
        }
        if parts.isEmpty { parts.append("kMDItemFSName == \"*\"") }
        return parts.joined(separator: " && ")
    }

    fileprivate static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
