import Foundation
import Observation

/// Streams `mo status --watch` NDJSON and keeps the latest snapshot plus a
/// short rolling history for charts. Shared by the Status pane and menu bar.
@Observable
final class StatusMonitor {
    static let shared = StatusMonitor()

    var snapshot: StatusSnapshot?
    var hardware: StatusSnapshot.Hardware?
    var cpuHistory: [Double] = []
    var memHistory: [Double] = []
    var rxHistory: [Double] = []
    var txHistory: [Double] = []
    var error: String?
    var isRunning: Bool { task != nil }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private let historyLength = 60

    func attach(binary: String?) {
        viewers += 1
        if task == nil { start(binary: binary) }
    }

    func detach() {
        viewers = max(0, viewers - 1)
        if viewers == 0 { stop() }
    }

    func restart(binary: String?) {
        stop()
        if viewers > 0 { start(binary: binary) }
    }

    private func stop() {
        task?.cancel()
        task = nil
    }

    private func start(binary: String?) {
        guard let binary else { error = BurrowError.missingBinary.localizedDescription; return }
        let flags = Settings.shared.statusFlags
        let interval = max(1, Int(Settings.shared.statusInterval))
        task = Task { [weak self] in
            // One full snapshot first: watch frames omit static hardware info.
            if let first = try? await MoleCLI.capture(binary, ["status", "--json"] + flags),
               let snap = try? JSONDecoder().decode(StatusSnapshot.self, from: Data(first.stdout.utf8)) {
                await MainActor.run { self?.ingest(snap) }
            }
            while !Task.isCancelled {
                let result = try? await MoleCLI.capture(binary, ["status", "--watch", "--interval", "\(interval)s"] + flags) { line in
                    guard line.hasPrefix("{"),
                          let snap = try? JSONDecoder().decode(StatusSnapshot.self, from: Data(line.utf8)) else { return }
                    Task { @MainActor in self?.ingest(snap) }
                }
                if Task.isCancelled { break }
                await MainActor.run {
                    self?.error = "Status stream stopped (\(result?.status ?? -1)). Restarting…"
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    @MainActor
    private func ingest(_ new: StatusSnapshot) {
        error = nil
        if let hw = new.hardware, !(hw.model ?? "").isEmpty { hardware = hw }
        let s = merge(new, over: snapshot)
        snapshot = s
        func push(_ arr: inout [Double], _ v: Double?) {
            arr.append(v ?? 0)
            if arr.count > historyLength { arr.removeFirst(arr.count - historyLength) }
        }
        push(&cpuHistory, s.cpu?.usage)
        push(&memHistory, s.memory?.used_percent)
        // Mole's own history already avoids double-counting tunnel traffic.
        if let rx = s.network_history?.rx_history, let tx = s.network_history?.tx_history, rx.count > 1 {
            rxHistory = Array(rx.suffix(historyLength))
            txHistory = Array(tx.suffix(historyLength))
        } else {
            let primary = s.network ?? []
            push(&rxHistory, primary.reduce(0) { $0 + ($1.rx_rate_mbs ?? 0) })
            push(&txHistory, primary.reduce(0) { $0 + ($1.tx_rate_mbs ?? 0) })
        }
    }

    /// Watch mode starts with a fast partial frame and refreshes slow
    /// collectors (processes, SMART, Bluetooth) less often; keep the last
    /// known values instead of blanking them.
    private func merge(_ new: StatusSnapshot, over old: StatusSnapshot?) -> StatusSnapshot {
        guard let old else { return new }
        var s = new
        func keep<T>(_ kp: WritableKeyPath<StatusSnapshot, [T]?>) {
            if (s[keyPath: kp] ?? []).isEmpty, let prev = old[keyPath: kp], !prev.isEmpty { s[keyPath: kp] = prev }
        }
        keep(\.top_processes)
        keep(\.bluetooth)
        keep(\.gpu)
        keep(\.sensors)
        keep(\.batteries)
        keep(\.zombie_parents)
        if s.zombie_count == nil { s.zombie_count = old.zombie_count }
        if (s.cpu?.p_core_count ?? 0) == 0 {
            s.cpu?.p_core_count = old.cpu?.p_core_count
            s.cpu?.e_core_count = old.cpu?.e_core_count
        }
        if (s.memory?.cached ?? 0) == 0 { s.memory?.cached = old.memory?.cached }
        if var disks = s.disks, let oldDisks = old.disks {
            for i in disks.indices where disks[i].smart_status == nil || disks[i].smart_status == "unknown" {
                disks[i].smart_status = oldDisks.first { $0.mount == disks[i].mount }?.smart_status ?? disks[i].smart_status
            }
            s.disks = disks
        }
        return s
    }
}
