import SwiftUI

/// Janela "Propriedades" (⌘I ou ⌥↩), como no Windows: tipo, local, tamanho, conteúdo, datas e atributos.
struct PropertiesView: View {
    let urls: [URL]
    @Environment(\.dismiss) private var dismiss

    @State private var totalSize: Int64?
    @State private var files = 0
    @State private var folders = 0
    @State private var counting = true

    private var single: URL? { urls.count == 1 ? urls[0] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                if let url = single, let v = values(url) {
                    row("Tipo", v.isDirectory == true && v.isPackage != true
                        ? String(localized: "Pasta de arquivos") : (v.localizedTypeDescription ?? String(localized: "Arquivo")))
                    if v.isDirectory != true || v.isPackage == true, let app = NSWorkspace.shared.urlForApplication(toOpen: url) {
                        row("Abre com", FileManager.default.displayName(atPath: app.path))
                    }
                    row("Local", url.deletingLastPathComponent().path)
                }
                row("Tamanho", sizeText)
                if isFolderLike {
                    row("Contém", counting ? String(localized: "Calculando…") : String(localized: "\(files) arquivo(s), \(folders) pasta(s)"))
                }
                if let url = single, let v = values(url) {
                    Divider().gridCellColumns(2)
                    if let d = v.creationDate { row("Criado em", long(d)) }
                    if let d = v.contentModificationDate { row("Modificado em", long(d)) }
                    if let d = v.contentAccessDate { row("Acessado em", long(d)) }
                    Divider().gridCellColumns(2)
                    row("Atributos", attributes(v))
                }
            }
            .font(.system(size: 12))

            HStack {
                if let url = single {
                    Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .task { await count() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let url = single {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 48, height: 48)
                Text(url.lastPathComponent)
                    .font(.title3.weight(.semibold))
                    .textSelection(.enabled)
                    .lineLimit(3)
            } else {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                    .frame(width: 48, height: 48)
                Text("\(urls.count) itens selecionados")
                    .font(.title3.weight(.semibold))
            }
        }
    }

    private var isFolderLike: Bool {
        urls.count > 1 || (single.flatMap { values($0)?.isDirectory } ?? false)
    }

    private var sizeText: String {
        guard let totalSize else { return String(localized: "Calculando…") }
        let bytes = NumberFormatter.localizedString(from: NSNumber(value: totalSize), number: .decimal)
        let size = Formatters.size(totalSize)
        return counting
            ? String(localized: "\(size) (\(bytes) bytes) …")
            : String(localized: "\(size) (\(bytes) bytes)")
    }

    private func row(_ label: LocalizedStringResource, _ value: String) -> some View {
        GridRow {
            Text("\(String(localized: label)):").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled).lineLimit(4)
        }
    }

    private func values(_ url: URL) -> URLResourceValues? {
        try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .localizedTypeDescriptionKey,
                                          .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
                                          .isHiddenKey, .isWritableKey, .isUserImmutableKey])
    }

    private func attributes(_ v: URLResourceValues) -> String {
        var list: [String] = []
        if v.isWritable == false { list.append(String(localized: "Somente leitura")) }
        if v.isHidden == true { list.append(String(localized: "Oculto")) }
        if v.isUserImmutable == true { list.append(String(localized: "Bloqueado")) }
        return list.isEmpty ? String(localized: "Normal") : list.joined(separator: ", ")
    }

    private func long(_ date: Date) -> String {
        date.formatted(date: .complete, time: .standard)
    }

    /// Soma tamanhos e conta arquivos/pastas em segundo plano, atualizando enquanto conta.
    private func count() async {
        let urls = urls
        let stream = AsyncStream<(Int64, Int, Int, Bool)> { continuation in
            let task = Task.detached(priority: .utility) {
                var size: Int64 = 0, files = 0, folders = 0
                var last = Date()
                let keys: [URLResourceKey] = [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey]
                for url in urls {
                    let v = try? url.resourceValues(forKeys: Set(keys))
                    if v?.isDirectory == true {
                        if urls.count > 1 { folders += 1 }
                        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [])
                        while let child = e?.nextObject() as? URL {
                            if Task.isCancelled { continuation.finish(); return }
                            let cv = try? child.resourceValues(forKeys: Set(keys))
                            if cv?.isDirectory == true { folders += 1 } else {
                                files += 1
                                size += Int64(cv?.fileSize ?? 0)
                            }
                            if Date().timeIntervalSince(last) > 0.2 {
                                last = Date()
                                continuation.yield((size, files, folders, false))
                            }
                        }
                    } else {
                        files += 1
                        size += Int64(v?.fileSize ?? 0)
                    }
                }
                continuation.yield((size, files, folders, true))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        for await (size, f, d, finished) in stream {
            totalSize = size
            files = f
            folders = d
            counting = !finished
        }
    }
}
