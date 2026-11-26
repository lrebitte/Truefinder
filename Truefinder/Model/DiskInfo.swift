import Foundation
import IOKit

/// Dados avançados de um disco: modelo, saúde (SMART), partições, volumes APFS, swap e atividade.
/// Vem do `diskutil`, `system_profiler`, `tmutil`, `sysctl` e IOKit (nada precisa de administrador).
struct DiskInfoReport {
    typealias Field = (label: String, value: String)

    struct APFSVolume: Identifiable {
        let id: String
        let name: String
        let role: String
        let used: Int64
        let mountPoint: String?
        let encrypted: Bool
    }

    struct Partition: Identifiable {
        let id: String
        let name: String
        let type: String
        let size: Int64
        /// Quando a partição é um contêiner APFS: o tamanho, o livre e os volumes dentro dele.
        var containerID: String?
        var containerFree: Int64?
        var volumes: [APFSVolume] = []
    }

    struct PhysicalDisk: Identifiable {
        let id: String
        let model: String
        let fields: [Field]
        let scheme: String
        let size: Int64
        let partitions: [Partition]
    }

    var volumeName = ""
    var volumeFields: [Field] = []
    var disks: [PhysicalDisk] = []
    var swapFields: [Field] = []
    var swapFiles: [(name: String, size: Int64, date: Date?)] = []
    var activityFields: [Field] = []
}

enum DiskInfoLoader {
    /// Lê tudo sobre o volume que contém `url` (pode levar ~1 s por causa do system_profiler).
    static func load(for url: URL) -> DiskInfoReport {
        var report = DiskInfoReport()
        let volumePath = (try? url.resourceValues(forKeys: [.volumeURLKey]).volume?.path) ?? url.path
        let info = plist(["/usr/sbin/diskutil", "info", "-plist", volumePath]) ?? [:]

        // MARK: Volume
        let name = info["VolumeName"] as? String ?? FileManager.default.displayName(atPath: volumePath)
        report.volumeName = name
        let total = int(info["TotalSize"]) ?? int(info["Size"]) ?? 0
        let values = try? URL(fileURLWithPath: volumePath).resourceValues(forKeys: [
            .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey,
        ])
        let free = Int64(values?.volumeAvailableCapacity ?? 0)
        let freeImportant = Int64(values?.volumeAvailableCapacityForImportantUsage ?? free)
        let capacity = Int64(values?.volumeTotalCapacity ?? Int(total))
        var v: [DiskInfoReport.Field] = [
            (String(localized: "Nome"), name),
            (String(localized: "Montado em"), volumePath),
            (String(localized: "Sistema de arquivos"), info["FilesystemName"] as? String ?? (info["FilesystemType"] as? String ?? "—")),
            (String(localized: "Capacidade"), size(capacity)),
            (String(localized: "Usado"), size(max(0, capacity - freeImportant))),
            (String(localized: "Livre"), size(free)),
        ]
        if freeImportant > free { v.append((String(localized: "Liberável pelo macOS"), String(localized: "\(size(freeImportant - free)) (caches, cópias do iCloud…)"))) }
        if let fv = info["FileVault"] as? Bool {
            v.append((String(localized: "Criptografia (FileVault)"), fv ? String(localized: "Ativada") : String(localized: "Desativada")))
        } else if let enc = info["Encryption"] as? Bool {
            v.append((String(localized: "Criptografia"), enc ? String(localized: "Ativada") : String(localized: "Desativada")))
        }
        if let writable = info["WritableVolume"] as? Bool, !writable, volumePath == "/" {
            v.append((String(localized: "Proteção"), String(localized: "Sistema somente leitura (volume do macOS selado)")))
        } else if let writable = info["WritableVolume"] as? Bool, !writable {
            v.append((String(localized: "Proteção"), String(localized: "Somente leitura")))
        }
        if let id = info["DeviceIdentifier"] as? String { v.append((String(localized: "Identificador"), id)) }
        if let uuid = info["VolumeUUID"] as? String { v.append(("UUID", uuid)) }
        if let container = info["APFSContainerReference"] as? String {
            let cSize = int(info["APFSContainerSize"]) ?? 0, cFree = int(info["APFSContainerFree"]) ?? 0
            v.append((String(localized: "Contêiner APFS"), String(localized: "\(container) — \(size(cSize)), \(size(cFree)) livres")))
        }
        if let snapshots = localSnapshots(volumePath) {
            v.append((String(localized: "Instantâneos locais (Time Machine/sistema)"), "\(snapshots)"))
        }
        report.volumeFields = v

        // MARK: Disco(s) físico(s) e partições
        var wholeDisks: [String] = []
        if let stores = info["APFSPhysicalStores"] as? [[String: Any]] {
            for store in stores {
                if let id = store["APFSPhysicalStore"] as? String,
                   let parent = plist(["/usr/sbin/diskutil", "info", "-plist", id])?["ParentWholeDisk"] as? String {
                    wholeDisks.append(parent)
                }
            }
        } else if let parent = info["ParentWholeDisk"] as? String {
            wholeDisks.append(parent)
        }
        let list = plist(["/usr/sbin/diskutil", "list", "-plist"])?["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        let apfs = plist(["/usr/sbin/diskutil", "apfs", "list", "-plist"])?["Containers"] as? [[String: Any]] ?? []
        let nvme = nvmeDetails()

        for wholeID in Array(Set(wholeDisks)).sorted() {
            let d = plist(["/usr/sbin/diskutil", "info", "-plist", wholeID]) ?? [:]
            let model = (d["MediaName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Disco \(wholeID)")
            var f: [DiskInfoReport.Field] = [
                (String(localized: "Marca"), manufacturer(model)),
                (String(localized: "Modelo"), model),
                (String(localized: "Tipo"), (d["SolidState"] as? Bool ?? false) ? String(localized: "SSD (estado sólido)") : String(localized: "HD (disco rígido)")),
                (String(localized: "Conexão"), busName(d["BusProtocol"] as? String)),
                (String(localized: "Localização"), (d["Internal"] as? Bool ?? false) ? String(localized: "Interno") : String(localized: "Externo")),
                (String(localized: "Saúde (SMART)"), smartText(d["SMARTStatus"] as? String)),
                (String(localized: "Tamanho físico"), size(int(d["TotalSize"]) ?? int(d["Size"]) ?? 0)),
            ]
            if let block = int(d["DeviceBlockSize"]) { f.append((String(localized: "Tamanho do bloco"), String(localized: "\(block) bytes"))) }
            if let extra = nvme[model] {
                if let fw = extra.firmware { f.append((String(localized: "Firmware"), fw)) }
                if let trim = extra.trim { f.append(("TRIM", trim == "Yes" ? String(localized: "Ativado") : String(localized: "Desativado"))) }
                if let link = extra.link { f.append((String(localized: "Link PCIe"), link)) }
            }
            if d["Removable"] as? Bool == true || d["Ejectable"] as? Bool == true { f.append((String(localized: "Removível"), String(localized: "Sim"))) }
            f.append((String(localized: "Identificador"), wholeID))

            // Partições do disco físico e, para cada contêiner APFS, os volumes internos.
            let entry = list.first { $0["DeviceIdentifier"] as? String == wholeID } ?? [:]
            var partitions: [DiskInfoReport.Partition] = []
            for p in entry["Partitions"] as? [[String: Any]] ?? [] {
                let id = p["DeviceIdentifier"] as? String ?? "?"
                let content = p["Content"] as? String ?? ""
                var part = DiskInfoReport.Partition(
                    id: id,
                    name: (p["VolumeName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? partitionName(content),
                    type: partitionType(content),
                    size: int(p["Size"]) ?? 0)
                if let container = apfs.first(where: { c in
                    (c["PhysicalStores"] as? [[String: Any]] ?? []).contains { $0["DeviceIdentifier"] as? String == id }
                }) {
                    part.containerID = container["ContainerReference"] as? String
                    part.containerFree = int(container["CapacityFree"])
                    part.volumes = (container["Volumes"] as? [[String: Any]] ?? []).map { vol in
                        let roles = vol["Roles"] as? [String] ?? []
                        let volID = vol["DeviceIdentifier"] as? String ?? "?"
                        let mount = list.flatMap { $0["APFSVolumes"] as? [[String: Any]] ?? [] }
                            .first { $0["DeviceIdentifier"] as? String == volID }?["MountPoint"] as? String
                        return DiskInfoReport.APFSVolume(
                            id: volID,
                            name: vol["Name"] as? String ?? volID,
                            role: roleName(roles.first),
                            used: int(vol["CapacityInUse"]) ?? 0,
                            mountPoint: mount,
                            encrypted: (vol["FileVault"] as? Bool ?? false) || (vol["Encryption"] as? Bool ?? false))
                    }.sorted { $0.used > $1.used }
                }
                partitions.append(part)
            }
            report.disks.append(DiskInfoReport.PhysicalDisk(
                id: wholeID, model: model, fields: f,
                scheme: schemeName(entry["Content"] as? String),
                size: int(d["TotalSize"]) ?? int(entry["Size"]) ?? 0,
                partitions: partitions))
        }

        // MARK: Swap (memória virtual)
        var swap = xsw_usage()
        var len = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &len, nil, 0) == 0 {
            let used = Int64(swap.xsu_used), totalSwap = Int64(swap.xsu_total)
            report.swapFields = [
                (String(localized: "Tamanho atual"), size(totalSwap)),
                (String(localized: "Em uso"), totalSwap > 0 ? String(localized: "\(size(used)) (\(Int((Double(used) / Double(totalSwap) * 100).rounded()))%)") : size(used)),
                (String(localized: "Livre"), size(Int64(swap.xsu_avail))),
                (String(localized: "Criptografado"), swap.xsu_encrypted != 0 ? String(localized: "Sim") : String(localized: "Não")),
                (String(localized: "Onde fica"), String(localized: "Volume VM (/System/Volumes/VM) — cresce e diminui sozinho")),
            ]
            var level: Int32 = 1
            len = MemoryLayout<Int32>.size
            if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &len, nil, 0) == 0 {
                report.swapFields.append((String(localized: "Pressão de memória"), level >= 4 ? String(localized: "Crítica") : level >= 2 ? String(localized: "Aviso") : String(localized: "Normal")))
            }
        }
        let vm = URL(fileURLWithPath: "/System/Volumes/VM")
        let files = (try? FileManager.default.contentsOfDirectory(at: vm, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        report.swapFiles = files.filter { $0.lastPathComponent.hasPrefix("swapfile") }.map {
            let v = try? $0.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return ($0.lastPathComponent, Int64(v?.fileSize ?? 0), v?.contentModificationDate)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        // MARK: Atividade desde que o Mac ligou
        let io = ioTotals()
        let uptime = ProcessInfo.processInfo.systemUptime
        report.activityFields = [
            (String(localized: "Lido desde que ligou"), size(io.read)),
            (String(localized: "Gravado desde que ligou"), size(io.write)),
            (String(localized: "Ligado há"), duration(uptime)),
        ]
        return report
    }

    // MARK: Auxiliares

    private static func plist(_ args: [String]) -> [String: Any]? {
        guard let data = run(args) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    private static func run(_ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? data : nil
    }

    private static func int(_ any: Any?) -> Int64? {
        (any as? NSNumber)?.int64Value
    }

    private static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds), d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        return d > 0 ? String(localized: "\(d) d \(h) h") : String(localized: "\(h) h \(m) min")
    }

    private static func localSnapshots(_ volume: String) -> Int? {
        guard let data = run(["/usr/bin/tmutil", "listlocalsnapshots", volume]),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text.split(separator: "\n").filter { $0.hasPrefix("com.apple") }.count
    }

    private struct NVMeExtra { var firmware: String?; var trim: String?; var link: String? }

    /// Firmware, TRIM e link do SSD (system_profiler), indexado pelo modelo.
    private static func nvmeDetails() -> [String: NVMeExtra] {
        guard let data = run(["/usr/sbin/system_profiler", "SPNVMeDataType", "-json"]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = json["SPNVMeDataType"] as? [[String: Any]] else { return [:] }
        var result: [String: NVMeExtra] = [:]
        for c in controllers {
            for item in c["_items"] as? [[String: Any]] ?? [] {
                guard let model = item["device_model"] as? String ?? item["_name"] as? String else { continue }
                var link: String?
                if let speed = item["spnvme_linkspeed"] as? String, let width = item["spnvme_linkwidth"] as? String {
                    link = "\(speed), \(width)"
                }
                result[model] = NVMeExtra(firmware: (item["device_revision"] as? String)?.trimmingCharacters(in: .whitespaces),
                                          trim: item["spnvme_trim_support"] as? String, link: link)
            }
        }
        return result
    }

    private static func ioTotals() -> (read: Int64, write: Int64) {
        var read: Int64 = 0, write: Int64 = 0
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return (0, 0) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let stats = dict["Statistics"] as? [String: Any] {
                read += (stats["Bytes (Read)"] as? NSNumber)?.int64Value ?? 0
                write += (stats["Bytes (Write)"] as? NSNumber)?.int64Value ?? 0
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        IOObjectRelease(iterator)
        return (read, write)
    }

    private static func manufacturer(_ model: String) -> String {
        let upper = model.uppercased()
        let known: [(String, String)] = [
            ("APPLE", "Apple"), ("SAMSUNG", "Samsung"), ("WDC", "Western Digital"), ("WD", "Western Digital"),
            ("SANDISK", "SanDisk"), ("SEAGATE", "Seagate"), ("ST", "Seagate"), ("CRUCIAL", "Crucial"),
            ("CT", "Crucial"), ("KINGSTON", "Kingston"), ("TOSHIBA", "Toshiba"), ("KIOXIA", "Kioxia"),
            ("INTEL", "Intel"), ("LEXAR", "Lexar"), ("SK HYNIX", "SK hynix"), ("HYNIX", "SK hynix"),
            ("MICRON", "Micron"), ("TRANSCEND", "Transcend"), ("LACIE", "LaCie"), ("SABRENT", "Sabrent"),
        ]
        for (prefix, name) in known where upper.hasPrefix(prefix) { return name }
        return model.split(separator: " ").first.map(String.init) ?? "—"
    }

    private static func busName(_ bus: String?) -> String {
        switch bus {
        case "Apple Fabric": String(localized: "Apple Fabric (SSD interno do Mac)")
        case "PCI-Express": "PCI Express (NVMe)"
        case "USB": "USB"
        case "Thunderbolt": "Thunderbolt"
        case "SATA": "SATA"
        case "Disk Image": String(localized: "Imagem de disco (.dmg)")
        case let other?: other
        case nil: "—"
        }
    }

    private static func smartText(_ status: String?) -> String {
        switch status {
        case "Verified": String(localized: "OK — verificado")
        case "Failing": String(localized: "⚠️ Falhando — faça backup agora")
        case "Not Supported", nil: String(localized: "Não informado por este disco")
        case let other?: other
        }
    }

    private static func schemeName(_ content: String?) -> String {
        switch content {
        case "GUID_partition_scheme": "GUID (GPT)"
        case "FDisk_partition_scheme": "MBR"
        case "Apple_partition_scheme": "Apple (APM)"
        case let other?: other
        case nil: "—"
        }
    }

    private static func partitionType(_ content: String) -> String {
        switch content {
        case "Apple_APFS": String(localized: "APFS (contêiner)")
        case "Apple_APFS_ISC": String(localized: "Inicialização do sistema (iBoot)")
        case "Apple_APFS_Recovery": String(localized: "Recuperação do macOS")
        case "Apple_HFS": String(localized: "Mac OS Expandido (HFS+)")
        case "EFI": String(localized: "EFI (inicialização)")
        case "Microsoft Basic Data": String(localized: "Windows (NTFS/exFAT/FAT)")
        case "Windows_NTFS": String(localized: "Windows (NTFS)")
        case "DOS_FAT_32": "FAT32"
        case "Linux": "Linux"
        case "Apple_Boot": String(localized: "Inicialização (Apple Boot)")
        default: content.isEmpty ? "—" : content
        }
    }

    private static func partitionName(_ content: String) -> String {
        switch content {
        case "Apple_APFS": String(localized: "Contêiner APFS")
        case "Apple_APFS_ISC": String(localized: "iBoot System Container")
        case "Apple_APFS_Recovery": String(localized: "Recuperação")
        case "EFI": "EFI"
        default: content
        }
    }

    private static func roleName(_ role: String?) -> String {
        switch role {
        case "System": String(localized: "Sistema (macOS)")
        case "Data": String(localized: "Dados (seus arquivos e apps)")
        case "Preboot": String(localized: "Pré-inicialização")
        case "Recovery": String(localized: "Recuperação")
        case "VM": String(localized: "Memória virtual (swap)")
        case "Update": String(localized: "Atualizações do macOS")
        case "xART": String(localized: "Segurança (xART)")
        case "Hardware": String(localized: "Firmware do hardware")
        case "Backup": String(localized: "Backup (Time Machine)")
        case let other?: other
        case nil: String(localized: "Volume")
        }
    }
}
