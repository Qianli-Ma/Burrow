import AppKit
import SwiftUI

struct AnalyzeView: View {
    @Environment(AppModel.self) private var app
    @State private var stack: [String?] = [nil]   // nil = Mole's overview
    @State private var cache: [String: AnalyzeResult] = [:]
    @State private var loading = false
    @State private var error: String?
    @State private var selection: String?
    @State private var trashTarget: TrashTarget?
    @State private var task: Task<Void, Never>?
    @State private var filter = ""

    private struct TrashTarget: Identifiable { var id: String { path }; var path: String; var size: Int64 }

    private var current: String? { stack.last ?? nil }
    private var key: String { current ?? "__overview__" }
    private var result: AnalyzeResult? { cache[key] }

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(icon: "chart.pie", title: "Analyze Disk",
                       blurb: "Explore what takes up space. Double-click a folder to drill in; move items to the Trash after confirmation.",
                       tint: .orange) {
                Menu {
                    Button("Home") { open(NSHomeDirectory()) }
                    Button("Applications") { open("/Applications") }
                    Button("Downloads") { open(NSHomeDirectory() + "/Downloads") }
                    Button("User Library") { open(NSHomeDirectory() + "/Library") }
                    Button("Temporary files (/private/tmp)") { open("/private/tmp") }
                    Divider()
                    Button("External volumes (/Volumes)") { open("/Volumes") }
                    Divider()
                    Button("Choose folder…", action: chooseFolder)
                } label: { Label("Location", systemImage: "folder") }
                .fixedSize()
                Button { refresh() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                    .disabled(loading)
                Button { app.runInTerminal("Analyze (TUI)", ["analyze"] + (current.map { [$0] } ?? [])) } label: {
                    Label("Open TUI", systemImage: "terminal")
                }
            }
            Divider()
            breadcrumb
            Divider()
            content
        }
        .onAppear { if result == nil { load() } }
        .confirmationDialog("Move to Trash?", isPresented: Binding(get: { trashTarget != nil }, set: { if !$0 { trashTarget = nil } }),
                            presenting: trashTarget) { t in
            Button("Move to Trash", role: .destructive) { moveToTrash(t.path) }
        } message: { t in
            Text("\(ConfigStore.abbreviate(t.path))\n\(ByteFormat.string(t.size))\n\nYou can restore it from the Trash.")
        }
    }

    private var breadcrumb: some View {
        HStack(spacing: 4) {
            Button { if stack.count > 1 { stack.removeLast(); load() } } label: { Image(systemName: "chevron.left") }
                .disabled(stack.count <= 1)
            Button("Overview") { stack = [nil]; load() }.buttonStyle(.link)
            if let current {
                let parts = pathComponents(current)
                ForEach(parts, id: \.1) { name, full in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    Button(name) { stack.append(full); load() }.buttonStyle(.link)
                }
            }
            Spacer()
            if let r = result {
                if r.scan_status == "partial" {
                    Label("Partial scan", systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(.orange)
                        .help("Some folders could not be read. Grant Full Disk Access to Burrow for complete results.")
                }
                Text([r.total_size.map { ByteFormat.string($0) }, r.total_files.map { "\($0) files" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(width: 150)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder
    private var content: some View {
        if loading && result == nil {
            VStack(spacing: 10) {
                ProgressView()
                Text("Scanning \(current.map(ConfigStore.abbreviate) ?? "your disk")…").foregroundStyle(.secondary)
                Button("Cancel") { task?.cancel(); loading = false }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error, result == nil {
            EmptyState(icon: "exclamationmark.triangle", title: "Scan failed", message: error)
        } else if let r = result {
            let entries = (r.entries ?? []).filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
            let maxSize = max(entries.map(\.size).max() ?? 1, 1)
            let total = max(r.total_size ?? entries.reduce(0) { $0 + $1.size }, 1)
            List(selection: $selection) {
                Section(r.overview == true ? "Locations" : "Contents") {
                    ForEach(entries) { e in
                        EntryRow(entry: e, fraction: Double(e.size) / Double(maxSize), share: Double(e.size) / Double(total))
                            .tag(e.path)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { if e.is_dir == true { open(e.path) } else { Finder.open(e.path) } }
                            .contextMenu { menu(path: e.path, size: e.size, isDir: e.is_dir == true) }
                    }
                }
                if let large = r.large_files, !large.isEmpty {
                    Section("Largest files") {
                        ForEach(large.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }) { f in
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 18, height: 18)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(f.name).lineLimit(1)
                                    Text(ConfigStore.abbreviate((f.path as NSString).deletingLastPathComponent))
                                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Text(ByteFormat.string(f.size)).monospacedDigit()
                            }
                            .tag(f.path)
                            .contextMenu { menu(path: f.path, size: f.size, isDir: false) }
                        }
                    }
                }
            }
            .overlay(alignment: .top) { if loading { ProgressView().controlSize(.small).padding(6) } }
            .safeAreaInset(edge: .bottom) { selectionBar(r) }
        }
    }

    @ViewBuilder
    private func selectionBar(_ r: AnalyzeResult) -> some View {
        if let sel = selection {
            let size = r.entries?.first { $0.path == sel }?.size ?? r.large_files?.first { $0.path == sel }?.size ?? 0
            HStack {
                Text(ConfigStore.abbreviate(sel)).font(.callout).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Reveal") { Finder.reveal(sel) }
                Button("Quick Look") { Finder.quickLook(sel) }
                Button("Move to Trash", role: .destructive) { trashTarget = TrashTarget(path: sel, size: size) }
                    .disabled(!Self.canTrash(sel))
            }
            .padding(10)
            .background(.bar)
        }
    }

    @ViewBuilder
    private func menu(path: String, size: Int64, isDir: Bool) -> some View {
        if isDir { Button("Open") { open(path) } }
        Button("Reveal in Finder") { Finder.reveal(path) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        }
        Divider()
        Button("Move to Trash…", role: .destructive) { trashTarget = TrashTarget(path: path, size: size) }
            .disabled(!Self.canTrash(path))
    }

    // MARK: Loading

    private func open(_ path: String) {
        stack.append(path)
        selection = nil
        load()
    }

    private func refresh() {
        cache[key] = nil
        load()
    }

    private func load() {
        guard cache[key] == nil else { return }
        task?.cancel()
        loading = true
        error = nil
        let k = key
        let args = ["analyze", "--json"] + (current.map { [$0] } ?? [])
        task = Task { @MainActor in
            defer { if k == key { loading = false } }
            do {
                let r = try await app.capture(args)
                guard !Task.isCancelled else { return }
                guard let start = r.stdout.firstIndex(of: "{") else {
                    throw BurrowError.decode(r.stderr.strippingANSI.isEmpty ? "no JSON output" : r.stderr.strippingANSI)
                }
                cache[k] = try JSONDecoder().decode(AnalyzeResult.self, from: Data(r.stdout[start...].utf8))
            } catch {
                if k == key { self.error = error.localizedDescription }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url.path) }
    }

    private func moveToTrash(_ path: String) {
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            // Invalidate this view and its ancestors so sizes refresh.
            for k in cache.keys where k == "__overview__" || path.hasPrefix(k) { cache[k] = nil }
            selection = nil
            load()
        } catch {
            self.error = error.localizedDescription
            NSAlert(error: error).runModal()
        }
    }

    private func pathComponents(_ path: String) -> [(String, String)] {
        var out: [(String, String)] = []
        var acc = ""
        for part in path.split(separator: "/") {
            acc += "/" + part
            out.append((String(part), acc))
        }
        return Array(out.suffix(5))
    }

    /// Mirrors the TUI's caution: never trash roots or system locations.
    static func canTrash(_ path: String) -> Bool {
        let home = NSHomeDirectory()
        let blocked: Set<String> = ["/", "/System", "/Library", "/Applications", "/Users", "/Volumes", "/private", "/usr", "/bin",
                                    "/sbin", "/etc", "/var", "/opt", "/private/tmp", home, home + "/Library", home + "/Desktop",
                                    home + "/Documents", home + "/Downloads"]
        if blocked.contains(path) { return false }
        if path.hasPrefix("/System/") || path.hasPrefix("/usr/") || path.hasPrefix("/bin/") || path.hasPrefix("/sbin/") { return false }
        return FileManager.default.fileExists(atPath: path)
    }
}

private struct EntryRow: View {
    var entry: AnalyzeResult.Entry
    var fraction: Double
    var share: Double

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.path)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name).lineLimit(1)
                    if entry.insight == true { Tag(text: "Insight", color: .purple) }
                    if entry.cleanable == true { Tag(text: "Cleanable", color: .green) }
                    if entry.scan_status == "partial" { Tag(text: "Partial", color: .orange) }
                    if entry.scan_status == "unavailable" { Tag(text: "Unreadable", color: .red) }
                    if let a = entry.last_access, !a.isEmpty { Text(a).font(.caption2).foregroundStyle(.tertiary) }
                }
                GeometryReader { g in
                    Capsule().fill(.orange.gradient.opacity(0.75))
                        .frame(width: max(2, g.size.width * fraction))
                }
                .frame(height: 5)
            }
            Text(String(format: "%.1f%%", share * 100)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
            Text(entry.scan_status == "unavailable" ? "unknown" : ByteFormat.string(entry.size) + (entry.scan_status == "partial" ? "+" : ""))
                .monospacedDigit()
                .frame(width: 84, alignment: .trailing)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(entry.is_dir == true ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.clear))
        }
        .padding(.vertical, 2)
    }
}

struct Tag: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

extension Finder {
    static func quickLook(_ path: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        p.arguments = ["-p", path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
