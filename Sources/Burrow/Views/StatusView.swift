import SwiftUI

struct StatusView: View {
    @Environment(AppModel.self) private var app
    private let monitor = StatusMonitor.shared

    private let columns = [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if let s = monitor.snapshot {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                        cpuCard(s)
                        memoryCard(s)
                        diskCard(s)
                        powerCard(s)
                        networkCard(s)
                        processCard(s)
                        if let bt = s.bluetooth, !bt.isEmpty { bluetoothCard(bt) }
                        if let sensors = s.sensors, !sensors.isEmpty { sensorCard(sensors) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(monitor.error ?? "Collecting metrics…").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 300)
                }
            }
        }
        .onAppear { monitor.attach(binary: app.binary) }
        .onDisappear { monitor.detach() }
    }

    private var header: some View {
        let s = monitor.snapshot
        let hw = monitor.hardware
        return PaneHeader(icon: "gauge.with.dots.needle.67percent",
                          title: hw?.model.map { "\($0)" } ?? (s?.host ?? "This Mac"),
                          blurb: [hw?.cpu_model, hw?.total_ram, hw?.os_version, s?.uptime.map { "Up \($0)" }]
                              .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                          tint: .teal) {
            if let score = s?.health_score {
                HealthBadge(score: score, message: s?.health_score_msg ?? "")
            }
            Button {
                app.runInTerminal("Status (TUI)", ["status"])
            } label: { Label("Open TUI", systemImage: "terminal") }
                .help("Open Mole's live terminal dashboard")
        }
    }

    // MARK: Cards

    private func cpuCard(_ s: StatusSnapshot) -> some View {
        Card(title: "CPU", icon: "cpu") {
            let usage = s.cpu?.usage ?? 0
            Meter(label: "Total", fraction: usage / 100, value: String(format: "%.1f%%", usage))
            Sparkline(values: monitor.cpuHistory, tint: .blue).frame(height: 36)
            if let c = s.cpu {
                Text(String(format: "Load %.2f / %.2f / %.2f", c.load1 ?? 0, c.load5 ?? 0, c.load15 ?? 0)
                     + " · \(c.logical_cpu ?? 0) cores" + (c.p_core_count.map { " (\($0)P + \(c.e_core_count ?? 0)E)" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
                if let cores = c.per_core, !cores.isEmpty {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(Array(cores.enumerated()), id: \.offset) { _, v in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Meter.color(for: v / 100).gradient)
                                .frame(height: max(2, 30 * v / 100))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 30, alignment: .bottom)
                    .help("Per-core usage")
                }
            }
            if let g = s.gpu?.first, let u = g.usage, u >= 0 {
                Meter(label: "GPU", fraction: u / 100, value: String(format: "%.0f%%", u))
            }
        }
    }

    private func memoryCard(_ s: StatusSnapshot) -> some View {
        Card(title: "Memory", icon: "memorychip") {
            if let m = s.memory {
                Meter(label: "Used", fraction: (m.used_percent ?? 0) / 100,
                      value: "\(ByteFormat.string(m.used ?? 0)) / \(ByteFormat.string(m.total ?? 0))")
                Sparkline(values: monitor.memHistory, tint: .purple).frame(height: 36)
                HStack {
                    stat("Available", ByteFormat.string(m.available ?? 0))
                    stat("Cached", ByteFormat.string(m.cached ?? 0))
                    stat("Swap", (m.swap_total ?? 0) > 0 ? "\(ByteFormat.string(m.swap_used ?? 0)) / \(ByteFormat.string(m.swap_total ?? 0))" : "None")
                    if let p = m.pressure, !p.isEmpty { stat("Pressure", p.capitalized) }
                }
            }
        }
    }

    private func diskCard(_ s: StatusSnapshot) -> some View {
        Card(title: "Disk", icon: "internaldrive") {
            ForEach(s.disks ?? []) { d in
                Meter(label: d.mount == "/" ? "Macintosh" : (d.mount.map { ($0 as NSString).lastPathComponent } ?? "Disk"),
                      fraction: (d.used_percent ?? 0) / 100,
                      value: "\(ByteFormat.string((d.total ?? 0) - (d.used ?? 0))) free")
                    .help("\(d.device ?? "") · \(d.fstype ?? "") · SMART: \(d.smart_status ?? "unknown")")
            }
            HStack {
                stat("Read", String(format: "%.1f MB/s", s.disk_io?.read_rate ?? 0))
                stat("Write", String(format: "%.1f MB/s", s.disk_io?.write_rate ?? 0))
                if let t = s.trash_size, t > 0 { stat("Trash", ByteFormat.string(t)) }
                if let smart = s.disks?.first?.smart_status { stat("SMART", smart.capitalized) }
            }
        }
    }

    private func powerCard(_ s: StatusSnapshot) -> some View {
        Card(title: "Power & Thermal", icon: "bolt") {
            if let b = s.batteries?.first {
                Meter(label: "Battery", fraction: (b.percent ?? 0) / 100, value: String(format: "%.0f%%", b.percent ?? 0), tint: .green)
                HStack {
                    stat("Status", b.status ?? "–")
                    if let t = b.time_left, !t.isEmpty { stat("Time left", t) }
                    stat("Health", b.health ?? "–")
                    stat("Cycles", "\(b.cycle_count ?? 0)")
                    if let c = b.capacity, c > 0 { stat("Capacity", "\(c)%") }
                }
            } else {
                Text("No battery (desktop Mac)").font(.callout).foregroundStyle(.secondary)
            }
            if let t = s.thermal {
                HStack {
                    if (t.cpu_temp ?? 0) > 0 { stat("CPU", String(format: "%.0f°C", t.cpu_temp!)) }
                    if (t.gpu_temp ?? 0) > 0 { stat("GPU", String(format: "%.0f°C", t.gpu_temp!)) }
                    if (t.fan_count ?? 0) > 0 { stat("Fans", "\(t.fan_speed ?? 0) RPM") }
                    if (t.system_power ?? 0) > 0 { stat("System", String(format: "%.1f W", t.system_power!)) }
                    if (t.adapter_power ?? 0) > 0 { stat("Adapter", String(format: "%.1f W", t.adapter_power!)) }
                }
            }
        }
    }

    private func networkCard(_ s: StatusSnapshot) -> some View {
        Card(title: "Network", icon: "arrow.up.arrow.down") {
            let rx = monitor.rxHistory.last ?? 0, tx = monitor.txHistory.last ?? 0
            HStack(spacing: 14) {
                VStack(alignment: .leading) {
                    Label(String(format: "%.2f MB/s", rx), systemImage: "arrow.down").font(.callout.monospacedDigit())
                    Sparkline(values: monitor.rxHistory, tint: .green).frame(height: 30)
                }
                VStack(alignment: .leading) {
                    Label(String(format: "%.2f MB/s", tx), systemImage: "arrow.up").font(.callout.monospacedDigit())
                    Sparkline(values: monitor.txHistory, tint: .orange).frame(height: 30)
                }
            }
            let active = (s.network ?? []).filter { !($0.ip ?? "").isEmpty }
            HStack {
                ForEach(active.prefix(3)) { n in stat(n.name ?? "", n.ip ?? "") }
                if let p = s.proxy, p.enabled == true { stat("Proxy", "\(p.type ?? "") \(p.host ?? "")") }
            }
        }
    }

    private func processCard(_ s: StatusSnapshot) -> some View {
        Card(title: "Processes", icon: "list.bullet.rectangle") {
            ForEach(s.top_processes ?? []) { p in
                HStack {
                    Text(p.name ?? "?").lineLimit(1)
                    Text("\(p.pid ?? 0)").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                    Spacer()
                    Text(String(format: "%.1f%%", p.cpu ?? 0)).font(.callout.monospacedDigit())
                        .frame(width: 60, alignment: .trailing)
                    Text(ByteFormat.string(p.memory_bytes ?? 0)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 70, alignment: .trailing)
                }
            }
            HStack {
                stat("Total", "\(s.procs ?? 0)")
                if let z = s.zombie_count { stat("Zombies", "\(z)") }
            }
            if let z = s.zombie_parents, !z.isEmpty {
                Text("Zombie parents: " + z.map { "\($0.name ?? "?") (\($0.pid ?? 0)) ×\($0.count ?? 0)" }.joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            ForEach(s.process_alerts ?? []) { a in
                Label("\(a.name ?? "?") (\(a.pid ?? 0)) above \(Int(a.threshold ?? 0))% CPU for \(a.window ?? "")",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func bluetoothCard(_ devices: [StatusSnapshot.Bluetooth]) -> some View {
        Card(title: "Bluetooth", icon: "dot.radiowaves.left.and.right") {
            ForEach(devices.sorted { ($0.connected ?? false) && !($1.connected ?? false) }.prefix(6)) { d in
                HStack {
                    Circle().fill(d.connected == true ? .green : .gray.opacity(0.4)).frame(width: 7, height: 7)
                    Text(d.name ?? "?")
                    Spacer()
                    if let b = d.battery, !b.isEmpty { Text(b).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private func sensorCard(_ sensors: [StatusSnapshot.Sensor]) -> some View {
        Card(title: "Sensors", icon: "thermometer.medium") {
            ForEach(sensors.prefix(8)) { s in
                HStack {
                    Text(s.label ?? "")
                    Spacer()
                    Text(String(format: "%.1f %@", s.value ?? 0, s.unit ?? "")).font(.callout.monospacedDigit())
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.weight(.medium)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HealthBadge: View {
    var score: Int
    var message: String
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 5)
                Circle().trim(from: 0, to: Double(score) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(score)").font(.system(size: 13, weight: .bold).monospacedDigit())
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text("Health").font(.caption2).foregroundStyle(.secondary)
                Text(message).font(.callout.weight(.semibold))
            }
        }
        .padding(.trailing, 6)
    }
    private var color: Color { score >= 80 ? .green : score >= 60 ? .yellow : score >= 40 ? .orange : .red }
}

/// Compact readout shown from the menu bar.
struct MenuBarStatus: View {
    @Environment(AppModel.self) private var app
    private let monitor = StatusMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let s = monitor.snapshot {
                HStack {
                    Text(monitor.hardware?.model ?? s.host ?? "Mac").font(.headline)
                    Spacer()
                    if let h = s.health_score { HealthBadge(score: h, message: s.health_score_msg ?? "").scaleEffect(0.8) }
                }
                Meter(label: "CPU", fraction: (s.cpu?.usage ?? 0) / 100, value: String(format: "%.0f%%", s.cpu?.usage ?? 0))
                Meter(label: "Memory", fraction: (s.memory?.used_percent ?? 0) / 100, value: String(format: "%.0f%%", s.memory?.used_percent ?? 0))
                if let d = s.disks?.first {
                    Meter(label: "Disk", fraction: (d.used_percent ?? 0) / 100, value: "\(ByteFormat.string((d.total ?? 0) - (d.used ?? 0))) free")
                }
                if let b = s.batteries?.first {
                    Meter(label: "Battery", fraction: (b.percent ?? 0) / 100, value: String(format: "%.0f%%", b.percent ?? 0), tint: .green)
                }
                HStack {
                    Label(String(format: "%.2f", monitor.rxHistory.last ?? 0), systemImage: "arrow.down")
                    Label(String(format: "%.2f MB/s", monitor.txHistory.last ?? 0), systemImage: "arrow.up")
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Divider()
            HStack {
                Button("Open Burrow") {
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { monitor.attach(binary: app.binary) }
        .onDisappear { monitor.detach() }
    }
}
