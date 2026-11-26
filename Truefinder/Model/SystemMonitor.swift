import AppKit
import Darwin
import IOKit

// MARK: - Amostras

struct CPUSample {
    var user: Double = 0   // 0…1
    var system: Double = 0
    var total: Double { user + system }
}

struct MemorySample {
    var total: Int64 = 0
    var app: Int64 = 0
    var wired: Int64 = 0
    var compressed: Int64 = 0
    var cached: Int64 = 0
    var swapUsed: Int64 = 0
    /// 1 = normal, 2 = aviso, 4 = crítico (como a "Pressão de memória" do Monitor de Atividade)
    var pressureLevel = 1
    var used: Int64 { app + wired + compressed }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

struct ThroughputSample {
    var read: Double = 0   // bytes/s (disco: leitura | rede: recebido)
    var write: Double = 0  // bytes/s (disco: gravação | rede: enviado)
}

struct ProcessRow: Identifiable, Hashable {
    let pid: pid_t
    let name: String
    let user: String
    let path: String
    let isApp: Bool
    var cpu: Double         // % de um núcleo (como o Monitor de Atividade: pode passar de 100)
    var memory: Int64       // bytes (pegada física)
    var threads: Int
    var id: pid_t { pid }

    // Chaves de ordenação (-1 = sem acesso aos dados de processos de outros usuários)
    var cpuKey: Double { cpu }
    var memoryKey: Int64 { memory }
    var threadsKey: Int { threads }
    var pidKey: Int { Int(pid) }
}

// MARK: - Monitor do sistema

/// Lê CPU, memória, disco, rede e processos a cada 1,5 s enquanto a tela do Monitor está aberta.
@MainActor
final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()
    static let historyLength = 60
    static let interval: TimeInterval = 1.5

    @Published private(set) var cpu = CPUSample()
    @Published private(set) var memory = MemorySample()
    @Published private(set) var disk = ThroughputSample()
    @Published private(set) var network = ThroughputSample()
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var diskHistory: [ThroughputSample] = []
    @Published private(set) var networkHistory: [ThroughputSample] = []
    @Published private(set) var processes: [ProcessRow] = []
    @Published private(set) var processCount = 0
    @Published private(set) var threadCount = 0
    let coreCount = ProcessInfo.processInfo.activeProcessorCount
    let uptimeStart = Date().addingTimeInterval(-ProcessInfo.processInfo.systemUptime)

    /// Lista de processos só é lida quando a aba Processos está visível (economiza CPU).
    var wantsProcesses = false

    private var viewers = 0
    private var timer: Timer?
    private let sampler = Sampler()

    func start() {
        viewers += 1
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func stop() {
        viewers = max(0, viewers - 1)
        if viewers == 0 {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        let sampler = sampler
        let wantsProcesses = wantsProcesses
        Task.detached(priority: .utility) {
            let snapshot = sampler.sample(includeProcesses: wantsProcesses)
            await MainActor.run { [weak self] in self?.apply(snapshot) }
        }
    }

    private func apply(_ s: Sampler.Snapshot) {
        cpu = s.cpu
        memory = s.memory
        disk = s.disk
        network = s.network
        Self.push(&cpuHistory, s.cpu.total)
        Self.push(&memoryHistory, s.memory.fraction)
        Self.push(&diskHistory, s.disk)
        Self.push(&networkHistory, s.network)
        if let list = s.processes {
            processes = list
            processCount = list.count
            threadCount = list.reduce(0) { $0 + max(0, $1.threads) }
        }
    }

    private static func push<T>(_ array: inout [T], _ value: T) {
        array.append(value)
        if array.count > historyLength { array.removeFirst(array.count - historyLength) }
    }

    // MARK: Encerrar processos

    /// Encerra (pede para o app fechar) ou força o encerramento.
    func terminate(_ pid: pid_t, force: Bool) -> String? {
        if let app = NSRunningApplication(processIdentifier: pid) {
            let ok = force ? app.forceTerminate() : app.terminate()
            return ok ? nil : String(localized: "Não foi possível encerrar “\(app.localizedName ?? String(localized: "o app"))”.")
        }
        if kill(pid, force ? SIGKILL : SIGTERM) != 0 {
            return errno == EPERM
                ? String(localized: "Este processo pertence a outro usuário ou ao sistema, e o Truefinder não tem permissão para encerrá-lo.")
                : String(localized: "Não foi possível encerrar o processo \(pid): \(String(cString: strerror(errno))).")
        }
        return nil
    }
}

// MARK: - Leitura dos contadores do sistema (fora da thread principal)

private final class Sampler: @unchecked Sendable {
    struct Snapshot: @unchecked Sendable {
        var cpu = CPUSample()
        var memory = MemorySample()
        var disk = ThroughputSample()
        var network = ThroughputSample()
        var processes: [ProcessRow]?
    }

    private let lock = NSLock()
    private var lastTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var lastDisk: (read: UInt64, write: UInt64, time: Date)?
    private var lastNet: (rx: UInt64, tx: UInt64, time: Date)?
    private var lastProcTimes: [pid_t: UInt64] = [:]
    private var lastProcSample: Date?
    private var userNames: [uid_t: String] = [:]
    private let timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    func sample(includeProcesses: Bool) -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        var s = Snapshot()
        s.cpu = readCPU()
        s.memory = readMemory()
        s.disk = readDisk()
        s.network = readNetwork()
        if includeProcesses { s.processes = readProcesses() }
        return s
    }

    // CPU: diferença dos "ticks" desde a última leitura.
    private func readCPU() -> CPUSample {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return CPUSample() }
        let now = (user: UInt64(load.cpu_ticks.0), system: UInt64(load.cpu_ticks.1),
                   idle: UInt64(load.cpu_ticks.2), nice: UInt64(load.cpu_ticks.3))
        defer { lastTicks = now }
        guard let last = lastTicks else { return CPUSample() }
        let user = Double(now.user &- last.user + now.nice &- last.nice)
        let system = Double(now.system &- last.system)
        let idle = Double(now.idle &- last.idle)
        let total = user + system + idle
        guard total > 0 else { return CPUSample() }
        return CPUSample(user: user / total, system: system / total)
    }

    // Memória: mesma conta do Monitor de Atividade.
    private func readMemory() -> MemorySample {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        var m = MemorySample()
        m.total = Int64(ProcessInfo.processInfo.physicalMemory)
        guard result == KERN_SUCCESS else { return m }
        let page = Int64(vm_kernel_page_size)
        m.app = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count)) * page
        m.wired = Int64(stats.wire_count) * page
        m.compressed = Int64(stats.compressor_page_count) * page
        m.cached = (Int64(stats.external_page_count) + Int64(stats.purgeable_count)) * page

        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { m.swapUsed = Int64(swap.xsu_used) }
        var level: Int32 = 1
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 { m.pressureLevel = Int(level) }
        return m
    }

    // Disco: bytes lidos/gravados por todos os discos (IOKit), por segundo.
    private func readDisk() -> ThroughputSample {
        var read: UInt64 = 0, write: UInt64 = 0
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS {
            var service = IOIteratorNext(iterator)
            while service != 0 {
                var props: Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                   let dict = props?.takeRetainedValue() as? [String: Any],
                   let stats = dict["Statistics"] as? [String: Any] {
                    read += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                    write += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
                }
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            IOObjectRelease(iterator)
        }
        let now = Date()
        defer { lastDisk = (read, write, now) }
        guard let last = lastDisk, read >= last.read, write >= last.write else { return ThroughputSample() }
        let dt = max(0.1, now.timeIntervalSince(last.time))
        return ThroughputSample(read: Double(read - last.read) / dt, write: Double(write - last.write) / dt)
    }

    // Rede: bytes recebidos/enviados por todas as interfaces (menos a interna lo0), por segundo.
    private func readNetwork() -> ThroughputSample {
        var rx: UInt64 = 0, tx: UInt64 = 0
        var addrs: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&addrs) == 0 {
            var ptr = addrs
            while let ifa = ptr?.pointee {
                if ifa.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                   String(cString: ifa.ifa_name) != "lo0",
                   let data = ifa.ifa_data?.assumingMemoryBound(to: if_data.self).pointee {
                    rx += UInt64(data.ifi_ibytes)
                    tx += UInt64(data.ifi_obytes)
                }
                ptr = ifa.ifa_next
            }
            freeifaddrs(addrs)
        }
        let now = Date()
        defer { lastNet = (rx, tx, now) }
        guard let last = lastNet, rx >= last.rx, tx >= last.tx else { return ThroughputSample() }
        let dt = max(0.1, now.timeIntervalSince(last.time))
        return ThroughputSample(read: Double(rx - last.rx) / dt, write: Double(tx - last.tx) / dt)
    }

    // Processos: nome, usuário, CPU (diferença do tempo de CPU), memória e threads.
    private func readProcesses() -> [ProcessRow] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        let now = Date()
        let elapsed = lastProcSample.map { now.timeIntervalSince($0) } ?? 0
        var times: [pid_t: UInt64] = [:]

        let apps = Dictionary(NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) },
                              uniquingKeysWith: { a, _ in a })
        var rows: [ProcessRow] = []
        rows.reserveCapacity(count)
        for pid in pids.prefix(count) where pid > 0 {
            // "Short BSD info" funciona para processos de todos os usuários, sem privilégios.
            var bsd = proc_bsdshortinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            let hasBSD = proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &bsd, bsdSize) == bsdSize

            var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            let path = String(cString: pathBuffer)

            let app = apps[pid]
            var name = app?.localizedName ?? ""
            if name.isEmpty {
                var nameBuffer = [CChar](repeating: 0, count: 256)
                proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
                name = String(cString: nameBuffer)
            }
            if name.isEmpty { name = path.isEmpty ? "pid \(pid)" : (path as NSString).lastPathComponent }

            var cpu = -1.0, memory: Int64 = -1, threads = -1
            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            } == 0
            if ok {
                memory = Int64(usage.ri_phys_footprint)
                let cpuTime = UInt64(Double(usage.ri_user_time + usage.ri_system_time) * timebase) // ns
                times[pid] = cpuTime
                if let last = lastProcTimes[pid], elapsed > 0, cpuTime >= last {
                    cpu = Double(cpuTime - last) / (elapsed * 1_000_000_000) * 100
                } else {
                    cpu = 0
                }
            }
            var task = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
            if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize {
                threads = Int(task.pti_threadnum)
            }

            rows.append(ProcessRow(pid: pid, name: name, user: hasBSD ? userName(bsd.pbsi_uid) : "—", path: path,
                                   isApp: app?.activationPolicy == .regular,
                                   cpu: cpu, memory: memory, threads: threads))
        }
        lastProcTimes = times
        lastProcSample = now
        return rows
    }

    private func userName(_ uid: uid_t) -> String {
        if let cached = userNames[uid] { return cached }
        let name = getpwuid(uid).map { String(cString: $0.pointee.pw_name) } ?? "\(uid)"
        userNames[uid] = name
        return name
    }
}
