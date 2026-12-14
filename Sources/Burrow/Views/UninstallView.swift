import AppKit
import SwiftUI

struct UninstallView: View {
    @Environment(AppModel.self) private var app
    @Environment(Settings.self) private var settings
    @State private var apps: [InstalledApp] = []
    @State private var loading = false
    @State private var error: String?
    @State private var search = ""
    @State private var source = "All"
    @State private var selection = Set<InstalledApp.ID>()
    @State private var sortOrder = [KeyPathComparator(\InstalledApp.sizeBytes, order: .reverse)]
    @State private var preview = ReportTask()
    @State private var showPreview = false
    @State private var confirm = false

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            PaneHeader(icon: "trash.square", title: "Uninstall Apps",
                       blurb: "Removes apps with their launch agents, caches, preferences and leftovers. Personal data is kept unless you choose otherwise in the review step.",
                       tint: .red) {
                Toggle("Skip Trash", isOn: $settings.uninstallPermanent)
                    .toggleStyle(.checkbox)
                    .help("--permanent: delete immediately instead of moving to the Trash")
                Button { loadApps() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(loading)
            }
            Divider()
            HStack {
                TextField("Search apps", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Picker("", selection: $source) {
                    ForEach(sources, id: \.self) { Text($0) }
                }
                .frame(width: 140)
                Spacer()
                Text("\(selection.count) selected · \(ByteFormat.string(selectedBytes))")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Preview") { runPreview() }
                    .disabled(selection.isEmpty)
                Button(role: .destructive) { confirm = true } label: { Label("Uninstall", systemImage: "trash") }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(selection.isEmpty)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)

            if loading && apps.isEmpty {
                VStack { ProgressView(); Text("Scanning installed apps…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, apps.isEmpty {
                EmptyState(icon: "exclamationmark.triangle", title: "Couldn't list apps", message: error)
            } else {
                Table(filtered, selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("Name", value: \.name) { a in
                        HStack(spacing: 8) {
                            AppIcon(path: a.path)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(a.name)
                                Text(a.bundle_id ?? "").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .width(min: 220, ideal: 300)
                    TableColumn("Source", value: \.sourceLabel) { a in
                        Text(a.sourceLabel).foregroundStyle(a.source == "Homebrew" ? .orange : .secondary)
                    }
                    .width(90)
                    TableColumn("Size", value: \.sizeBytes) { a in
                        Text(a.size ?? "–").monospacedDigit()
                    }
                    .width(80)
                    TableColumn("Location", value: \.pathLabel) { a in
                        Text(a.pathLabel).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                .contextMenu(forSelectionType: InstalledApp.ID.self) { ids in
                    if let id = ids.first, let a = apps.first(where: { $0.id == id }), let p = a.path {
                        Button("Reveal in Finder") { Finder.reveal(p) }
                    }
                    Button("Preview removal") { selection = ids; runPreview() }
                    Button("Uninstall…", role: .destructive) { selection = ids; confirm = true }
                }
            }
        }
        .onAppear { if apps.isEmpty { loadApps() } }
        .sheet(isPresented: $showPreview) {
            UninstallPreviewSheet(task: preview, names: selectedApps.map(\.name)) {
                showPreview = false
                runUninstall()
            }
        }
        .confirmationDialog("Uninstall \(selection.count) app(s)?", isPresented: $confirm) {
            Button("Continue in Terminal", role: .destructive) { runUninstall() }
        } message: {
            Text(selectedApps.map(\.name).joined(separator: ", ") +
                 "\n\nMole will show a final review and ask you to confirm. " +
                 (settings.uninstallPermanent ? "Files will be deleted permanently." : "Files go to the Trash."))
        }
    }

    private var sources: [String] { ["All"] + Array(Set(apps.map(\.sourceLabel))).sorted() }

    private var filtered: [InstalledApp] {
        apps.filter { a in
            (source == "All" || a.sourceLabel == source) &&
                (search.isEmpty || a.name.localizedCaseInsensitiveContains(search) ||
                    (a.bundle_id ?? "").localizedCaseInsensitiveContains(search))
        }
        .sorted(using: sortOrder)
    }

    private var selectedApps: [InstalledApp] { apps.filter { selection.contains($0.id) } }
    private var selectedBytes: Double { selectedApps.reduce(0) { $0 + $1.sizeBytes } }

    private func loadApps() {
        loading = true
        error = nil
        Task { @MainActor in
            defer { loading = false }
            do {
                let r = try await app.capture(["uninstall", "--list"])
                let start = r.stdout.firstIndex(of: "[") ?? r.stdout.startIndex
                apps = try JSONDecoder().decode([InstalledApp].self, from: Data(r.stdout[start...].utf8))
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private var uninstallArgs: [String] {
        var args = ["uninstall"]
        if settings.uninstallPermanent { args.append("--permanent") }
        return args + selectedApps.map(\.uninstall_name)
    }

    private func runPreview() {
        // Dry run still asks "Proceed?" and waits at the review; answer both.
        preview.run(app, ["uninstall", "--dry-run"] + selectedApps.map(\.uninstall_name), answers: "y\n\n\n")
        showPreview = true
    }

    private func runUninstall() {
        app.runInTerminal("Uninstall \(selectedApps.map(\.name).joined(separator: ", "))", uninstallArgs) { _ in
            selection.removeAll()
            loadApps()
        }
    }
}

private extension InstalledApp {
    var sourceLabel: String { source ?? "App" }
    var pathLabel: String { path.map(ConfigStore.abbreviate) ?? "" }
}

struct AppIcon: View {
    var path: String?
    var body: some View {
        Image(nsImage: path.map { NSWorkspace.shared.icon(forFile: $0) } ?? NSImage(named: NSImage.applicationIconName)!)
            .resizable()
            .frame(width: 22, height: 22)
    }
}

struct UninstallPreviewSheet: View {
    var task: ReportTask
    var names: [String]
    var onUninstall: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Removal preview").font(.headline)
                Text(names.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button("Close") { task.cancel(); dismiss() }
                Button("Uninstall…", role: .destructive, action: onUninstall)
                    .buttonStyle(.borderedProminent).tint(.red)
                    .disabled(task.running)
            }
            .padding(12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if task.running {
                        HStack { ProgressView().controlSize(.small); Text(task.lastLine).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    if let e = task.error { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    if let r = task.report {
                        SummaryBanner(lines: r.summary)
                        ReportView(report: r, hideEmptySections: false)
                        if r.sections.isEmpty {
                            Text(task.raw.strippingANSI)
                                .font(.caption.monospaced()).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            RawOutput(text: task.raw)
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(minWidth: 720, minHeight: 500)
    }
}
