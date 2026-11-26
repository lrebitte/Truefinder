import SwiftUI

/// Abre "Detalhes do disco" para um volume.
struct DiskInfoTarget: Identifiable {
    let id = UUID()
    let url: URL
}

/// Detalhes do disco: disco físico (marca, modelo, saúde), partições, volume, swap e atividade.
struct DiskInfoView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var report: DiskInfoReport?

    private static let partitionColors: [Color] = [.blue, .purple, .orange, .teal, .pink, .green, .indigo, .brown]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(report.map { String(localized: "Detalhes do disco — \($0.volumeName)") } ?? String(localized: "Detalhes do disco"), systemImage: "internaldrive")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button { reload() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Atualizar")
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()

            if let report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(report.disks) { disk in
                            section("Disco físico", symbol: "internaldrive.fill") { fields(disk.fields) }
                            section("Partições — \(disk.scheme)", symbol: "rectangle.split.3x1.fill") { partitions(disk) }
                        }
                        section("Volume", symbol: "externaldrive.fill") { fields(report.volumeFields) }
                        section("Swap (memória virtual)", symbol: "memorychip") {
                            fields(report.swapFields)
                            if !report.swapFiles.isEmpty { swapFiles(report.swapFiles) }
                        }
                        section("Atividade", symbol: "waveform.path.ecg") { fields(report.activityFields) }
                    }
                    .padding(18)
                }
            } else {
                ProgressView("Lendo informações do disco…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 680, height: 720)
        .task { reload() }
    }

    private func reload() {
        report = nil
        let url = url
        Task {
            let r = await Task.detached(priority: .userInitiated) { DiskInfoLoader.load(for: url) }.value
            report = r
        }
    }

    // MARK: Blocos

    private func section<Content: View>(_ title: LocalizedStringKey, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.headline)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }

    private func fields(_ list: [DiskInfoReport.Field]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, field in
                GridRow {
                    Text(field.label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Text(field.value)
                        .textSelection(.enabled)
                        .foregroundStyle(field.value.hasPrefix("⚠️") ? Color.red : Color.primary)
                }
            }
        }
        .font(.system(size: 12))
    }

    private func partitions(_ disk: DiskInfoReport.PhysicalDisk) -> some View {
        let total = max(disk.size, disk.partitions.reduce(0) { $0 + $1.size }, 1)
        return VStack(alignment: .leading, spacing: 10) {
            // Barra do disco inteiro, dividida por partição (como o Gerenciamento de Disco do Windows).
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(disk.partitions.enumerated()), id: \.element.id) { i, p in
                        Rectangle()
                            .fill(Self.partitionColors[i % Self.partitionColors.count])
                            .frame(width: max(4, geo.size.width * CGFloat(Double(p.size) / Double(total))))
                            .help("\(p.name) — \(Formatters.size(p.size))")
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 18)
            .clipShape(RoundedRectangle(cornerRadius: 5))

            ForEach(Array(disk.partitions.enumerated()), id: \.element.id) { i, p in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Self.partitionColors[i % Self.partitionColors.count])
                            .frame(width: 12, height: 12)
                        Text(p.name).font(.system(size: 12, weight: .semibold))
                        Text(p.type).font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        Text(Formatters.size(p.size)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                        Text(p.id).font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                    if !p.volumes.isEmpty {
                        VStack(spacing: 3) {
                            ForEach(p.volumes) { v in
                                HStack(spacing: 6) {
                                    Image(systemName: v.encrypted ? "lock.fill" : "cylinder.split.1x2")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 14)
                                    Text(v.name).font(.system(size: 11))
                                    Text("· \(v.role)").font(.system(size: 11)).foregroundStyle(.secondary)
                                    Spacer()
                                    ProgressView(value: Double(v.used), total: Double(max(p.size, 1)))
                                        .frame(width: 80)
                                    Text(Formatters.size(v.used))
                                        .font(.system(size: 11)).monospacedDigit()
                                        .frame(width: 72, alignment: .trailing)
                                }
                                .help([v.id, v.mountPoint].compactMap { $0 }.joined(separator: " — "))
                            }
                            if let free = p.containerFree {
                                HStack {
                                    Spacer()
                                    Text("Livre no contêiner: \(Formatters.size(free))")
                                        .font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.leading, 20)
                    }
                }
            }
        }
    }

    private func swapFiles(_ files: [(name: String, size: Int64, date: Date?)]) -> some View {
        DisclosureGroup("Arquivos de swap (\(files.count), \(Formatters.size(files.reduce(0) { $0 + $1.size })))") {
            VStack(spacing: 2) {
                ForEach(files, id: \.name) { f in
                    HStack {
                        Text(f.name).font(.system(size: 11, design: .monospaced))
                        Spacer()
                        Text(f.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(Formatters.size(f.size)).font(.system(size: 11)).monospacedDigit()
                            .frame(width: 70, alignment: .trailing)
                    }
                }
            }
            .padding(.top, 4)
        }
        .font(.system(size: 12))
    }
}
