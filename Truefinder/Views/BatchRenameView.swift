import SwiftUI

/// Regras do "Renomear vários" (no estilo do PowerRename do Windows).
struct BatchRenameRules {
    enum Target: String, CaseIterable, Identifiable {
        case name, ext, both
        var id: Self { self }
        var title: String { self == .name ? String(localized: "Só o nome") : self == .ext ? String(localized: "Só a extensão") : String(localized: "Nome e extensão") }
    }
    enum CaseMode: String, CaseIterable, Identifiable {
        case keep, lower, upper, title
        var id: Self { self }
        var title: String {
            switch self {
            case .keep: String(localized: "Manter")
            case .lower: String(localized: "minúsculas")
            case .upper: String(localized: "MAIÚSCULAS")
            case .title: String(localized: "Primeira Letra Maiúscula")
            }
        }
    }

    var find = ""
    var replace = ""
    var useRegex = false
    var caseSensitive = false
    var target = Target.name
    var caseMode = CaseMode.keep
    var prefix = ""
    var suffix = ""
    var numbering = false
    var baseName = ""
    var start = 1
    var digits = 2

    /// Novo nome para o item de posição `index`. Retorna nil se a expressão regular for inválida.
    func apply(to name: String, index: Int, isDirectory: Bool) -> String? {
        let ns = name as NSString
        var base = isDirectory ? name : ns.deletingPathExtension
        var ext = isDirectory ? "" : ns.pathExtension

        func transform(_ s: String) -> String? {
            guard !find.isEmpty else { return s }
            if useRegex {
                guard let regex = try? NSRegularExpression(pattern: find, options: caseSensitive ? [] : [.caseInsensitive]) else { return nil }
                return regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: replace)
            }
            return s.replacingOccurrences(of: find, with: replace, options: caseSensitive ? [] : [.caseInsensitive])
        }

        if numbering {
            let number = String(format: "%0\(max(1, digits))d", start + index)
            base = baseName.isEmpty ? number : "\(baseName) \(number)"
        } else {
            switch target {
            case .name: guard let b = transform(base) else { return nil }; base = b
            case .ext: guard let e = transform(ext) else { return nil }; ext = e
            case .both:
                guard let full = transform(name) else { return nil }
                let fns = full as NSString
                base = isDirectory ? full : fns.deletingPathExtension
                ext = isDirectory ? "" : fns.pathExtension
            }
        }

        // Maiúsculas/minúsculas respeitam "Aplicar a" (com numeração, valem para o nome).
        func change(_ t: String) -> String {
            switch caseMode {
            case .keep: t
            case .lower: t.lowercased()
            case .upper: t.uppercased()
            case .title: t.capitalized
            }
        }
        let caseTarget = numbering ? Target.name : target
        if caseTarget != .ext { base = change(base) }
        if caseTarget != .name { ext = caseMode == .title ? ext.lowercased() : change(ext) }
        base = prefix + base + suffix
        return ext.isEmpty ? base : "\(base).\(ext)"
    }
}

/// Janela "Renomear vários itens" com prévia ao vivo.
struct BatchRenameView: View {
    @ObservedObject var model: ExplorerModel
    let items: [FileItem]
    @Environment(\.dismiss) private var dismiss
    @State private var rules = BatchRenameRules()

    private struct Preview: Identifiable {
        let item: FileItem
        let newName: String?
        var problem: String?
        var id: URL { item.url }
        var changed: Bool { newName != nil && newName != item.name }
    }

    private var previews: [Preview] {
        var list = items.enumerated().map { i, item in
            Preview(item: item, newName: rules.apply(to: item.name, index: i, isDirectory: item.isDirectory))
        }
        // Conflitos: dois itens com o mesmo nome novo, ou nome que já existe na pasta.
        var seen: [String: Int] = [:]
        let renaming = Set(items.map(\.url))
        for i in list.indices {
            guard let name = list[i].newName else { list[i].problem = String(localized: "Expressão regular inválida"); continue }
            if name.isEmpty || name.contains("/") || name.contains(":") { list[i].problem = String(localized: "Nome inválido"); continue }
            let folder = list[i].item.url.deletingLastPathComponent()
            let key = folder.appendingPathComponent(name).path.lowercased()
            if let other = seen[key] {
                list[i].problem = String(localized: "Nome repetido")
                list[other].problem = String(localized: "Nome repetido")
            }
            seen[key] = i
            let destination = folder.appendingPathComponent(name)
            if list[i].changed, !renaming.contains(destination.standardizedFileURL),
               FileManager.default.fileExists(atPath: destination.path),
               destination.path.lowercased() != list[i].item.url.path.lowercased() {
                list[i].problem = String(localized: "Já existe na pasta")
            }
        }
        return list
    }

    var body: some View {
        let list = previews
        let changes = list.filter { $0.changed && $0.problem == nil }
        let problems = list.filter { $0.problem != nil }
        VStack(alignment: .leading, spacing: 14) {
            Label("Renomear \(items.count) itens", systemImage: "character.cursor.ibeam")
                .font(.title2.weight(.semibold))

            Form {
                Section {
                    Toggle("Numerar em sequência", isOn: $rules.numbering)
                    if rules.numbering {
                        TextField("Nome base", text: $rules.baseName, prompt: Text("ex.: Férias 2026"))
                        Stepper("Começar em \(rules.start)", value: $rules.start, in: 0...100_000)
                        Stepper("Dígitos: \(rules.digits)  (ex.: \(String(format: "%0\(rules.digits)d", rules.start)))",
                                value: $rules.digits, in: 1...6)
                    } else {
                        TextField("Localizar", text: $rules.find)
                        TextField("Substituir por", text: $rules.replace)
                        HStack {
                            Toggle("Expressão regular", isOn: $rules.useRegex)
                            Toggle("Diferenciar maiúsculas", isOn: $rules.caseSensitive)
                        }
                        Picker("Aplicar a", selection: $rules.target) {
                            ForEach(BatchRenameRules.Target.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                Section {
                    HStack {
                        TextField("Prefixo", text: $rules.prefix)
                        TextField("Sufixo", text: $rules.suffix)
                    }
                    Picker("Maiúsculas", selection: $rules.caseMode) {
                        ForEach(BatchRenameRules.CaseMode.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: rules.numbering ? 250 : 280)

            Text("Prévia").font(.headline)
            List(list) { p in
                HStack(spacing: 8) {
                    FileIconView(item: p.item, size: 16)
                    Text(p.item.name).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(p.changed ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                    Text(p.newName ?? "—").lineLimit(1).truncationMode(.middle)
                        .fontWeight(p.changed ? .semibold : .regular)
                        .foregroundStyle(p.problem != nil ? .red : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let problem = p.problem {
                        Text(problem).font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .frame(minHeight: 180)

            HStack {
                Text(problems.isEmpty
                     ? String(localized: "\(changes.count) de \(items.count) itens serão renomeados. Dá para desfazer com ⌘Z.")
                     : String(localized: "Resolva os conflitos em vermelho para continuar."))
                    .font(.caption)
                    .foregroundStyle(problems.isEmpty ? Color.secondary : Color.red)
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Renomear \(changes.count) itens") {
                    model.applyBatchRename(changes.map { ($0.item.url, $0.newName!) })
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(changes.isEmpty || !problems.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 680, height: 720)
    }
}
