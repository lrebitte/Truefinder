import Charts
import SwiftUI

/// Monitor do sistema, no estilo do Gerenciador de Tarefas do Windows 11 e do Monitor de Atividade.
struct MonitorView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject private var monitor = SystemMonitor.shared
    @AppStorage("monitorTab") private var tab = MonitorTab.performance

    enum MonitorTab: String, CaseIterable, Identifiable {
        case performance, processes
        var id: Self { self }
        var title: String { self == .performance ? String(localized: "Desempenho") : String(localized: "Processos") }
        var symbol: String { self == .performance ? "waveform.path.ecg" : "list.bullet.rectangle" }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Label("Monitor", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.title2.weight(.semibold))
                Picker("", selection: $tab) {
                    ForEach(MonitorTab.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Text("Ligado há \(uptime)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.chrome)
            Divider()

            switch tab {
            case .performance: PerformanceView(model: model, monitor: monitor)
            case .processes: ProcessesView(model: model, monitor: monitor)
            }
        }
        .background(Theme.content)
        .onAppear {
            monitor.wantsProcesses = tab == .processes
            monitor.start()
        }
        .onDisappear { monitor.stop() }
        .onChange(of: tab) { _, new in monitor.wantsProcesses = new == .processes }
    }

    private var uptime: String {
        let s = Int(Date().timeIntervalSince(monitor.uptimeStart))
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        return d > 0 ? String(localized: "\(d) d \(h) h") : String(localized: "\(h) h \(m) min")
    }
}

// MARK: - Cores e formatos

enum MonitorStyle {
    static let cpu = Color(red: 0.16, green: 0.52, blue: 0.98)
    static let cpuSystem = Color(red: 0.95, green: 0.33, blue: 0.36)
    static let memory = Color(red: 0.60, green: 0.36, blue: 0.96)
    static let disk = Color(red: 0.18, green: 0.72, blue: 0.45)
    static let network = Color(red: 0.98, green: 0.55, blue: 0.13)

    static func rate(_ bytesPerSecond: Double) -> String {
        Formatters.size(Int64(bytesPerSecond)) + "/s"
    }

    static func memory(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }

    static func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value * 100)
    }
}

// MARK: - Desempenho

private struct PerformanceView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject var monitor: SystemMonitor
    @AppStorage("monitorSection") private var section = Section.cpu

    enum Section: String, CaseIterable, Identifiable {
        case cpu, memory, disk, network
        var id: Self { self }
        var title: String {
            switch self {
            case .cpu: String(localized: "CPU")
            case .memory: String(localized: "Memória")
            case .disk: String(localized: "Disco")
            case .network: String(localized: "Rede")
            }
        }
        var color: Color {
            switch self {
            case .cpu: MonitorStyle.cpu
            case .memory: MonitorStyle.memory
            case .disk: MonitorStyle.disk
            case .network: MonitorStyle.network
            }
        }
        var symbol: String {
            switch self {
            case .cpu: "cpu"
            case .memory: "memorychip"
            case .disk: "internaldrive"
            case .network: "network"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Coluna com os 4 cartões (como a lateral do Gerenciador de Tarefas)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Section.allCases) { item in
                        SectionCard(title: item.title, symbol: item.symbol, color: item.color,
                                    value: summary(item), detail: detail(item),
                                    history: sparkline(item), selected: section == item)
                            .onTapGesture { withAnimation(.easeInOut(duration: 0.15)) { section = item } }
                    }
                }
                .padding(12)
            }
            .frame(width: 250)
            .background(Theme.chrome.opacity(0.6))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch section {
                    case .cpu: CPUDetail(monitor: monitor)
                    case .memory: MemoryDetail(monitor: monitor)
                    case .disk: DiskDetail(model: model, monitor: monitor)
                    case .network: NetworkDetail(monitor: monitor)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func summary(_ s: Section) -> String {
        switch s {
        case .cpu: MonitorStyle.percent(monitor.cpu.total)
        case .memory: MonitorStyle.percent(monitor.memory.fraction)
        case .disk: MonitorStyle.rate(monitor.disk.read + monitor.disk.write)
        case .network: MonitorStyle.rate(monitor.network.read + monitor.network.write)
        }
    }

    private func detail(_ s: Section) -> String {
        switch s {
        case .cpu: String(localized: "\(monitor.coreCount) núcleos")
        case .memory: String(localized: "\(MonitorStyle.memory(monitor.memory.used)) de \(MonitorStyle.memory(monitor.memory.total))")
        case .disk: String(localized: "L \(MonitorStyle.rate(monitor.disk.read)) · G \(MonitorStyle.rate(monitor.disk.write))")
        case .network: String(localized: "↓ \(MonitorStyle.rate(monitor.network.read)) · ↑ \(MonitorStyle.rate(monitor.network.write))")
        }
    }

    private func sparkline(_ s: Section) -> [Double] {
        switch s {
        case .cpu: monitor.cpuHistory
        case .memory: monitor.memoryHistory
        case .disk: normalized(monitor.diskHistory.map { $0.read + $0.write })
        case .network: normalized(monitor.networkHistory.map { $0.read + $0.write })
        }
    }

    private func normalized(_ values: [Double]) -> [Double] {
        let top = max(values.max() ?? 1, 1)
        return values.map { $0 / top }
    }
}

private struct SectionCard: View {
    let title: String
    let symbol: String
    let color: Color
    let value: String
    let detail: String
    let history: [Double]
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
            Sparkline(values: history, color: color)
                .frame(height: 34)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .monospacedDigit()
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10)
            .fill(selected ? color.opacity(0.12) : Theme.content))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(selected ? color.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1))
        .contentShape(Rectangle())
    }
}

/// Mini gráfico (0…1) com preenchimento em degradê.
private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        let padded = Array(repeating: 0.0, count: max(0, SystemMonitor.historyLength - values.count)) + values
        Chart(Array(padded.enumerated()), id: \.offset) { point in
            AreaMark(x: .value("t", point.offset), y: .value("v", point.element))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                .interpolationMethod(.monotone)
            LineMark(x: .value("t", point.offset), y: .value("v", point.element))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.5))
                .interpolationMethod(.monotone)
        }
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

// MARK: Gráfico grande

private struct BigChart: View {
    struct Series: Identifiable {
        let name: String
        let color: Color
        let values: [Double]
        var id: String { name }
    }

    let series: [Series]
    let maxValue: Double?
    let format: (Double) -> String
    var stacked = false

    var body: some View {
        let length = SystemMonitor.historyLength
        Chart {
            ForEach(series) { s in
                let padded = Array(repeating: 0.0, count: max(0, length - s.values.count)) + s.values
                ForEach(Array(padded.enumerated()), id: \.offset) { point in
                    if stacked {
                        AreaMark(x: .value("Tempo", point.offset), y: .value("Valor", point.element), stacking: .standard)
                            .foregroundStyle(by: .value("Série", s.name))
                            .interpolationMethod(.monotone)
                    } else {
                        AreaMark(x: .value("Tempo", point.offset), y: .value("Valor", point.element), stacking: .unstacked)
                            .foregroundStyle(by: .value("Série", s.name))
                            .opacity(0.25)
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Tempo", point.offset), y: .value("Valor", point.element))
                            .foregroundStyle(by: .value("Série", s.name))
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                    }
                }
            }
        }
        .chartForegroundStyleScale(domain: series.map(\.name), range: series.map(\.color))
        .chartYScale(domain: 0...(maxValue ?? max(1, series.flatMap(\.values).max() ?? 1) * 1.15))
        .chartXAxis {
            AxisMarks(values: [0, length / 2, length - 1]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let i = value.as(Int.self) {
                        Text(i == length - 1 ? String(localized: "agora") : String(localized: "\(Int(Double(length - 1 - i) * SystemMonitor.interval)) s"))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel { if let v = value.as(Double.self) { Text(format(v)) } }
            }
        }
        .chartLegend(position: .top, alignment: .leading)
        .frame(height: 240)
        .animation(.easeInOut(duration: 0.3), value: series.first?.values.count)
    }
}

private struct StatTile: View {
    let label: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 18, weight: .semibold)).foregroundStyle(color).monospacedDigit()
        }
        .frame(minWidth: 120, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}

private struct DetailHeader: View {
    let title: String
    let subtitle: String
    let value: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title.weight(.semibold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(value).font(.system(size: 30, weight: .bold)).foregroundStyle(color).monospacedDigit()
        }
    }
}

// MARK: CPU

private struct CPUDetail: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        DetailHeader(title: String(localized: "CPU"), subtitle: String(localized: "\(monitor.coreCount) núcleos — uso nos últimos 90 segundos"),
                     value: MonitorStyle.percent(monitor.cpu.total), color: MonitorStyle.cpu)
        BigChart(series: [
            .init(name: String(localized: "Uso total"), color: MonitorStyle.cpu, values: monitor.cpuHistory),
        ], maxValue: 1, format: MonitorStyle.percent)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], alignment: .leading, spacing: 10) {
            StatTile(label: String(localized: "Usuário"), value: MonitorStyle.percent(monitor.cpu.user), color: MonitorStyle.cpu)
            StatTile(label: String(localized: "Sistema"), value: MonitorStyle.percent(monitor.cpu.system), color: MonitorStyle.cpuSystem)
            StatTile(label: String(localized: "Ocioso"), value: MonitorStyle.percent(max(0, 1 - monitor.cpu.total)))
            StatTile(label: String(localized: "Processos"), value: monitor.processCount > 0 ? monitor.processCount.formatted() : "—")
            StatTile(label: String(localized: "Threads"), value: monitor.threadCount > 0 ? monitor.threadCount.formatted() : "—")
        }
        Text("Processos e threads aparecem depois de abrir a aba Processos uma vez.")
            .font(.caption).foregroundStyle(.tertiary)
    }
}

// MARK: Memória

private struct MemoryDetail: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        let m = monitor.memory
        DetailHeader(title: String(localized: "Memória"), subtitle: String(localized: "\(MonitorStyle.memory(m.used)) em uso de \(MonitorStyle.memory(m.total))"),
                     value: MonitorStyle.percent(m.fraction), color: MonitorStyle.memory)
        BigChart(series: [.init(name: String(localized: "Em uso"), color: MonitorStyle.memory, values: monitor.memoryHistory)],
                 maxValue: 1, format: MonitorStyle.percent)

        // Barra de composição, como no Gerenciador de Tarefas.
        VStack(alignment: .leading, spacing: 8) {
            Text("Composição").font(.headline)
            GeometryReader { geo in
                HStack(spacing: 1) {
                    segment(m.app, of: m.total, width: geo.size.width, color: MonitorStyle.memory)
                    segment(m.wired, of: m.total, width: geo.size.width, color: .orange)
                    segment(m.compressed, of: m.total, width: geo.size.width, color: .pink)
                    segment(m.cached, of: m.total, width: geo.size.width, color: .teal.opacity(0.6))
                    Spacer(minLength: 0)
                }
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .frame(height: 22)
            HStack(spacing: 14) {
                legend(String(localized: "Apps"), MonitorStyle.memory)
                legend(String(localized: "Conectada (sistema)"), .orange)
                legend(String(localized: "Comprimida"), .pink)
                legend(String(localized: "Arquivos em cache"), .teal.opacity(0.6))
            }
            .font(.system(size: 11))
        }

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], alignment: .leading, spacing: 10) {
            StatTile(label: String(localized: "Pressão de memória"), value: pressure.text, color: pressure.color)
            StatTile(label: String(localized: "Apps"), value: MonitorStyle.memory(m.app))
            StatTile(label: String(localized: "Conectada"), value: MonitorStyle.memory(m.wired))
            StatTile(label: String(localized: "Comprimida"), value: MonitorStyle.memory(m.compressed))
            StatTile(label: String(localized: "Arquivos em cache"), value: MonitorStyle.memory(m.cached))
            StatTile(label: String(localized: "Swap usado"), value: MonitorStyle.memory(m.swapUsed), color: m.swapUsed > 4_000_000_000 ? .orange : .primary)
        }
        if m.pressureLevel >= 2 {
            Label("A memória está apertada: o macOS está comprimindo e usando o disco (swap). Feche apps que não está usando — veja quem mais consome na aba Processos, ordenando por Memória.",
                  systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
        }
    }

    private var pressure: (text: String, color: Color) {
        switch monitor.memory.pressureLevel {
        case 4: (String(localized: "Crítica"), .red)
        case 2: (String(localized: "Aviso"), .orange)
        default: (String(localized: "Normal"), .green)
        }
    }

    private func segment(_ value: Int64, of total: Int64, width: CGFloat, color: Color) -> some View {
        Rectangle().fill(color).frame(width: total > 0 ? width * CGFloat(Double(value) / Double(total)) : 0)
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

// MARK: Disco

private struct DiskDetail: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject var monitor: SystemMonitor
    @State private var volumes = VolumeInfo.all()

    var body: some View {
        DetailHeader(title: String(localized: "Disco"), subtitle: String(localized: "Leitura e gravação de todos os discos"),
                     value: MonitorStyle.rate(monitor.disk.read + monitor.disk.write), color: MonitorStyle.disk)
        BigChart(series: [
            .init(name: String(localized: "Leitura"), color: MonitorStyle.disk, values: monitor.diskHistory.map(\.read)),
            .init(name: String(localized: "Gravação"), color: .orange, values: monitor.diskHistory.map(\.write)),
        ], maxValue: nil, format: MonitorStyle.rate)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], alignment: .leading, spacing: 10) {
            StatTile(label: String(localized: "Leitura"), value: MonitorStyle.rate(monitor.disk.read), color: MonitorStyle.disk)
            StatTile(label: String(localized: "Gravação"), value: MonitorStyle.rate(monitor.disk.write), color: .orange)
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Espaço").font(.headline)
                Spacer()
                Button { model.openDiskUsage() } label: { Label("Ver o que ocupa espaço", systemImage: "chart.pie") }
            }
            ForEach(volumes) { v in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(v.name).font(.system(size: 12, weight: .medium))
                        Button { model.diskInfoTarget = DiskInfoTarget(url: v.url) } label: {
                            Label("Detalhes", systemImage: "info.circle")
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                        Spacer()
                        Text("\(Formatters.size(v.freeWithPurgeable)) livres de \(Formatters.size(v.total))")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    ProgressView(value: v.usedFraction).tint(v.usedFraction > 0.9 ? .red : MonitorStyle.disk)
                }
            }
        }
    }
}

// MARK: Rede

private struct NetworkDetail: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        DetailHeader(title: String(localized: "Rede"), subtitle: String(localized: "Todas as conexões (Wi-Fi, cabo, VPN)"),
                     value: MonitorStyle.rate(monitor.network.read + monitor.network.write), color: MonitorStyle.network)
        BigChart(series: [
            .init(name: String(localized: "Recebido"), color: MonitorStyle.network, values: monitor.networkHistory.map(\.read)),
            .init(name: String(localized: "Enviado"), color: MonitorStyle.cpu, values: monitor.networkHistory.map(\.write)),
        ], maxValue: nil, format: MonitorStyle.rate)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], alignment: .leading, spacing: 10) {
            StatTile(label: String(localized: "Recebendo ↓"), value: MonitorStyle.rate(monitor.network.read), color: MonitorStyle.network)
            StatTile(label: String(localized: "Enviando ↑"), value: MonitorStyle.rate(monitor.network.write), color: MonitorStyle.cpu)
        }
    }
}

// MARK: - Processos

private struct ProcessesView: View {
    @ObservedObject var model: ExplorerModel
    @ObservedObject var monitor: SystemMonitor
    @State private var search = ""
    @State private var selection: pid_t?
    @State private var scope = Scope.mine
    @State private var sortOrder = [KeyPathComparator(\ProcessRow.cpuKey, order: .reverse)]
    @State private var confirm: (row: ProcessRow, force: Bool)?
    @State private var errorMessage: String?

    enum Scope: String, CaseIterable, Identifiable {
        case apps, mine, all
        var id: Self { self }
        var title: String {
            switch self {
            case .apps: String(localized: "Apps")
            case .mine: String(localized: "Meus processos")
            case .all: String(localized: "Todos")
            }
        }
    }

    private var rows: [ProcessRow] {
        let me = NSUserName()
        var list = monitor.processes
        switch scope {
        case .apps: list = list.filter(\.isApp)
        case .mine: list = list.filter { $0.user == me }
        case .all: break
        }
        if !search.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(search) || String($0.pid).hasPrefix(search) }
        }
        return list.sorted(using: sortOrder)
    }

    private var selectedRow: ProcessRow? { monitor.processes.first { $0.pid == selection } }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if monitor.processes.isEmpty {
                ProgressView("Lendo processos…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                table
            }
            Divider()
            footer
        }
        .confirmationDialog(confirm?.force == true ? String(localized: "Forçar o encerramento?") : String(localized: "Encerrar processo?"),
                            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            if let c = confirm {
                Button(c.force ? String(localized: "Forçar encerramento") : String(localized: "Encerrar"), role: .destructive) {
                    errorMessage = monitor.terminate(c.row.pid, force: c.force)
                    confirm = nil
                }
            }
            Button("Cancelar", role: .cancel) { confirm = nil }
        } message: {
            if let c = confirm {
                Text(c.force
                     ? String(localized: "“\(c.row.name)” será fechado imediatamente. Trabalho não salvo será perdido.")
                     : String(localized: "“\(c.row.name)” será solicitado a fechar (o app pode pedir para salvar)."))
            }
        }
        .alert("Truefinder", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $scope) {
                ForEach(Scope.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Buscar processo ou PID", text: $search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 8)
            .frame(width: 240, height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.fieldBorder))

            Spacer()

            Button {
                if let row = selectedRow, !row.path.isEmpty {
                    model.openInNewTab?(URL(fileURLWithPath: row.path).deletingLastPathComponent())
                }
            } label: { Label("Abrir local", systemImage: "folder") }
                .disabled(selectedRow?.path.isEmpty ?? true)
            Button { if let row = selectedRow { confirm = (row, false) } } label: {
                Label("Encerrar", systemImage: "xmark.circle")
            }
            .disabled(selectedRow == nil)
            Button { if let row = selectedRow { confirm = (row, true) } } label: {
                Label("Forçar", systemImage: "xmark.octagon.fill")
            }
            .tint(.red)
            .disabled(selectedRow == nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Nome", value: \.name, comparator: .localizedStandard) { row in
                HStack(spacing: 6) {
                    ProcessIcon(row: row)
                    Text(row.name).lineLimit(1)
                }
            }
            .width(min: 180, ideal: 300)
            TableColumn("% CPU", value: \.cpuKey) { row in
                Text(row.cpu < 0 ? "—" : String(format: "%.1f", row.cpu))
                    .foregroundStyle(heat(row.cpu / 100))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 70)
            TableColumn("Memória", value: \.memoryKey) { row in
                Text(row.memory < 0 ? "—" : MonitorStyle.memory(row.memory))
                    .foregroundStyle(heat(Double(row.memory) / 2_000_000_000))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 80, ideal: 100)
            TableColumn("Threads", value: \.threadsKey) { row in
                Text(row.threads < 0 ? "—" : "\(row.threads)").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 50, ideal: 60)
            TableColumn("PID", value: \.pidKey) { row in
                Text("\(row.pid)").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 50, ideal: 60)
            TableColumn("Usuário", value: \.user) { row in
                Text(row.user).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 120)
        }
        .monospacedDigit()
        .contextMenu(forSelectionType: pid_t.self) { pids in
            if let pid = pids.first, let row = monitor.processes.first(where: { $0.pid == pid }) {
                Button("Encerrar") { confirm = (row, false) }
                Button("Forçar encerramento") { confirm = (row, true) }
                Divider()
                if !row.path.isEmpty {
                    Button("Abrir local em nova aba") {
                        model.openInNewTab?(URL(fileURLWithPath: row.path).deletingLastPathComponent())
                    }
                    Button("Copiar caminho") { model.copyPath([URL(fileURLWithPath: row.path)]) }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 18) {
            Group {
                Text("CPU: ") + Text(MonitorStyle.percent(monitor.cpu.total)).foregroundColor(MonitorStyle.cpu).bold()
                Text("Memória: ") + Text("\(MonitorStyle.memory(monitor.memory.used)) de \(MonitorStyle.memory(monitor.memory.total))")
                    .foregroundColor(MonitorStyle.memory).bold()
                Text("Processos: \(monitor.processCount)")
                Text("Threads: \(monitor.threadCount.formatted())")
            }
            .font(.system(size: 11))
            Spacer()
            Text("CPU e memória de processos do sistema só aparecem com privilégios de administrador.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Theme.chrome)
    }

    /// Cor por intensidade (verde → laranja → vermelho), como os "mapas de calor" do Gerenciador de Tarefas.
    private func heat(_ value: Double) -> Color {
        value > 0.8 ? .red : value > 0.3 ? .orange : .primary
    }
}

/// Ícone do app (ou do app que contém o executável); engrenagem para processos do sistema.
private struct ProcessIcon: View {
    let row: ProcessRow

    var body: some View {
        if let image = Self.icon(for: row) {
            Image(nsImage: image).resizable().frame(width: 16, height: 16)
        } else {
            Image(systemName: "gearshape").foregroundStyle(.secondary).frame(width: 16, height: 16)
        }
    }

    @MainActor private static var cache: [String: NSImage?] = [:]

    @MainActor static func icon(for row: ProcessRow) -> NSImage? {
        if let app = NSRunningApplication(processIdentifier: row.pid), let icon = app.icon { return icon }
        guard !row.path.isEmpty else { return nil }
        if let cached = cache[row.path] { return cached }
        var image: NSImage?
        if let range = row.path.range(of: ".app/") {
            let bundle = String(row.path[..<range.lowerBound]) + ".app"
            image = NSWorkspace.shared.icon(forFile: bundle)
        }
        cache[row.path] = image
        return image
    }
}
