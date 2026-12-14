import Foundation

// Decodable mirrors of Mole's JSON output. Every field is optional so a
// newer or older CLI with a slightly different schema still decodes.

struct StatusSnapshot: Decodable {
    struct Hardware: Decodable {
        var model, cpu_model, total_ram, disk_size, os_version, refresh_rate: String?
    }
    struct CPU: Decodable {
        var usage: Double?
        var per_core: [Double]?
        var load1, load5, load15: Double?
        var core_count, logical_cpu, p_core_count, e_core_count: Int?
    }
    struct GPU: Decodable, Identifiable {
        var id: String { name ?? "gpu" }
        var name: String?
        var usage: Double?
        var core_count: Int?
    }
    struct Memory: Decodable {
        var used, total, available, swap_used, swap_total, cached: Int64?
        var used_percent: Double?
        var pressure: String?
    }
    struct Disk: Decodable, Identifiable {
        var id: String { mount ?? device ?? UUID().uuidString }
        var mount, device, fstype, smart_status: String?
        var used, total: Int64?
        var used_percent: Double?
        var external: Bool?
    }
    struct DiskIO: Decodable { var read_rate, write_rate: Double? }
    struct Net: Decodable, Identifiable {
        var id: String { name ?? "" }
        var name: String?
        var rx_rate_mbs, tx_rate_mbs: Double?
        var ip: String?
    }
    struct NetHistory: Decodable { var rx_history, tx_history: [Double]? }
    struct Proxy: Decodable { var enabled: Bool?; var type, host: String? }
    struct Battery: Decodable, Identifiable {
        var id: String { "\(percent ?? 0)\(status ?? "")" }
        var percent: Double?
        var status, time_left, health: String?
        var cycle_count, capacity: Int?
    }
    struct Thermal: Decodable {
        var cpu_temp, gpu_temp, battery_temp: Double?
        var fan_speed, fan_count: Int?
        var system_power, adapter_power, battery_power: Double?
    }
    struct Sensor: Decodable, Identifiable {
        var id: String { label ?? "" }
        var label: String?
        var value: Double?
        var unit, note: String?
    }
    struct Bluetooth: Decodable, Identifiable {
        var id: String { name ?? "" }
        var name: String?
        var connected: Bool?
        var battery: String?
    }
    struct Proc: Decodable, Identifiable {
        var id: Int { pid ?? 0 }
        var pid, ppid: Int?
        var name, command: String?
        var cpu, memory: Double?
        var memory_bytes: Int64?
    }
    struct Zombie: Decodable, Identifiable {
        var id: Int { pid ?? 0 }
        var pid: Int?
        var name: String?
        var count: Int?
    }
    struct ProcessAlert: Decodable, Identifiable {
        var id: String { "\(pid ?? 0)\(name ?? "")" }
        var pid: Int?
        var name: String?
        var cpu: Double?
        var threshold: Double?
        var window, status, triggered_at: String?
    }

    var collected_at, host, platform, uptime: String?
    var procs: Int?
    var hardware: Hardware?
    var health_score: Int?
    var health_score_msg: String?
    var cpu: CPU?
    var gpu: [GPU]?
    var memory: Memory?
    var disks: [Disk]?
    var trash_size: Int64?
    var disk_io: DiskIO?
    var network: [Net]?
    var network_history: NetHistory?
    var proxy: Proxy?
    var batteries: [Battery]?
    var thermal: Thermal?
    var sensors: [Sensor]?
    var bluetooth: [Bluetooth]?
    var top_processes: [Proc]?
    var zombie_count: Int?
    var zombie_parents: [Zombie]?
    var process_alerts: [ProcessAlert]?
}

struct AnalyzeResult: Decodable {
    struct Entry: Decodable, Identifiable, Hashable {
        var id: String { path }
        var scan_status: String?
        var name: String
        var path: String
        var size: Int64
        var is_dir: Bool?
        var insight: Bool?
        var cleanable: Bool?
        var last_access: String?
    }
    struct LargeFile: Decodable, Identifiable, Hashable {
        var id: String { path }
        var name: String
        var path: String
        var size: Int64
    }
    var scan_status: String?
    var path: String
    var overview: Bool?
    var entries: [Entry]?
    var large_files: [LargeFile]?
    var total_size: Int64?
    var total_files: Int64?
}

struct InstalledApp: Decodable, Identifiable, Hashable {
    var id: String { path ?? uninstall_name }
    var name: String
    var bundle_id: String?
    var source: String?
    var uninstall_name: String
    var path: String?
    var size: String?

    /// Mole reports sizes as display strings ("1.09GB"); parse for sorting.
    var sizeBytes: Double { ByteFormat.parse(size ?? "") }
}

struct HistoryReport: Decodable {
    struct Session: Decodable, Identifiable {
        var id: String { (run_id?.isEmpty == false ? run_id! : "") + (started_at ?? "") + (command ?? "") }
        struct Actions: Decodable { var removed, trashed, skipped, failed, rebuilt, other: Int? }
        var command, run_id, attribution, started_at, ended_at, size: String?
        var items, operation_count, failed_tasks: Int?
        var actions: Actions?
    }
    struct Deletion: Decodable, Identifiable {
        var id: String { (timestamp ?? "") + (path ?? "") }
        var timestamp, mode, status, path: String?
        var size_kb: Int64?
    }
    struct Logs: Decodable { var operations, deletions: String? }
    var logs: Logs?
    var limit: Int?
    var sessions: [Session]?
    var deletions: [Deletion]?
}

enum ByteFormat {
    static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    static func string(_ bytes: Double) -> String { string(Int64(bytes)) }

    /// Parses "1.09GB", "650.3MB", "127KB", "0B" into bytes (decimal units, as Mole prints).
    static func parse(_ s: String) -> Double {
        let t = s.trimmingCharacters(in: .whitespaces).uppercased()
        let units: [(String, Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("KB", 1e3), ("B", 1)]
        for (u, m) in units where t.hasSuffix(u) {
            return (Double(t.dropLast(u.count).trimmingCharacters(in: .whitespaces)) ?? 0) * m
        }
        return Double(t) ?? 0
    }
}
