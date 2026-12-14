import AppKit
import SwiftUI

struct PurgeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Settings.self) private var settings
    @State private var preview = ReportTask()
    @State private var confirmYes = false

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            PaneHeader(icon: "hammer", title: "Purge Project Artifacts",
                       blurb: "Finds rebuildable folders such as node_modules, target, .build, build and dist, grouped by project. Anything touched in the last 7 days starts unselected.",
                       tint: .brown) {
                Toggle("Include empty", isOn: $settings.purgeIncludeEmpty)
                    .toggleStyle(.checkbox)
                    .help("--include-empty: also list artifact folders that are empty")
                RunControls(scanning: preview.running, runLabel: "Purge…", runIcon: "hammer.fill",
                            onScan: { preview.run(app, ["purge", "--dry-run"] + extraFlags) },
                            onRun: { app.runInTerminal("Purge", ["purge"] + extraFlags) { _ in preview.report = nil } },
                            onCancel: { preview.cancel() })
            }
            Divider()
            HSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if preview.running {
                            HStack { ProgressView().controlSize(.small); Text(preview.lastLine).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        if let e = preview.error { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                        if let r = preview.report {
                            SummaryBanner(lines: r.summary)
                            Text("The preview lists what a non-interactive purge would remove: artifacts older than 7 days. Recent ones still appear, unselected, in the Purge… picker.")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(r.preamble.filter { $0.hasPrefix("◎") || $0.contains("incomplete") }, id: \.self) {
                                Label($0, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                            }
                            ReportView(report: r, hideEmptySections: false)
                            RawOutput(text: preview.raw)
                        } else if !preview.running {
                            Card(title: "How it works", icon: "info.circle") {
                                Text("**Preview** lists the artifacts Mole would offer (`mo purge --dry-run`).")
                                Text("**Purge…** opens Mole's selector in a terminal: Space toggles, `[`/`]` jump between projects, `/` searches, Enter reviews the final paths.")
                                Text("Directories with deployment keys, nested Git repos or Git-tracked files are always protected.")
                            }
                            .font(.callout)
                        }
                        Card(title: "Non-interactive purge", icon: "bolt") {
                            Text("Purge every artifact that is selected by default (older than 7 days and verifiable) without the selector. Deletion is permanent.")
                                .font(.callout).foregroundStyle(.secondary)
                            Button("Purge defaults (--yes)…", role: .destructive) { confirmYes = true }
                        }
                    }
                    .padding(20)
                }
                .frame(minWidth: 420)
                PathListEditor(title: "Scan paths",
                               footnote: "Saved to ~/.config/mole/purge_paths. When the list is empty, Mole scans its defaults (~/Projects, ~/GitHub, ~/dev, ~/Code, …). Scans reach six levels deep.",
                               load: { ConfigStore.readPatterns(ConfigStore.purgePaths) ?? [] },
                               save: ConfigStore.writePurgePaths,
                               display: { $0 })
                    .frame(minWidth: 280, idealWidth: 320, maxWidth: 420)
            }
        }
        .confirmationDialog("Purge default selections permanently?", isPresented: $confirmYes) {
            Button("Purge", role: .destructive) {
                app.runInTerminal("Purge (--yes)", ["purge", "--yes"] + extraFlags) { _ in preview.report = nil }
            }
        } message: {
            Text("Runs `mo purge --yes`. Use Preview first if you haven't.")
        }
    }

    private var extraFlags: [String] { settings.purgeIncludeEmpty ? ["--include-empty"] : [] }
}

struct InstallerView: View {
    @Environment(AppModel.self) private var app

    private let locations: [(String, String)] = [
        ("arrow.down.circle", "Downloads"), ("menubar.dock.rectangle", "Desktop"), ("mug", "Homebrew caches"),
        ("icloud", "iCloud Drive"), ("envelope", "Mail downloads"), ("paperplane", "Telegram"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(icon: "shippingbox", title: "Installer Files",
                       blurb: "Finds DMG, PKG, MPKG, ISO, XIP and installer ZIP files left behind after installing apps, and shows each file's size and source before removal.",
                       tint: .mint) {
                Button { app.runInTerminal("Installers (dry run)", ["installer", "--dry-run"]) } label: {
                    Label("Preview", systemImage: "eye")
                }
                .help("Open the picker with --dry-run: nothing is deleted")
                Button { app.runInTerminal("Installers", ["installer"]) } label: {
                    Label("Select & Remove…", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Card(title: "Where Mole looks", icon: "magnifyingglass") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), alignment: .leading)], alignment: .leading, spacing: 10) {
                            ForEach(locations, id: \.1) { icon, name in Label(name, systemImage: icon) }
                        }
                        Text("…and other supported app download folders. Symlinked scan roots are followed; symlinks inside them are not.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Card(title: "Choosing files", icon: "checklist") {
                        Text("Mole opens an interactive picker in the terminal. Nothing is selected by default.")
                        Text("**↑↓** move · **Space** toggle · **A** select all · **I** invert · **Enter** confirm · **Q** quit")
                            .font(.callout.monospaced())
                        Text("Selected files are checked again against the identity you confirmed right before deletion. If a scan times out (for example a folder Mole cannot read), Mole discards the list instead of guessing.")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    Card(title: "Can't see some folders?", icon: "lock") {
                        Text("Give Burrow Full Disk Access so Mole can read Documents, Mail and iCloud folders.")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("Open Privacy Settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        }
                    }
                }
                .padding(20)
            }
        }
    }
}

/// Editable list of paths backed by a Mole config file.
struct PathListEditor: View {
    var title: String
    var footnote: String
    var load: () -> [String]
    var save: ([String]) throws -> Void
    var display: (String) -> String
    var allowPatterns = false

    @State private var items: [String] = []
    @State private var selection = Set<String>()
    @State private var newItem = ""
    @State private var dirty = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if dirty {
                    Button("Revert") { reload() }
                    Button("Save", action: commit).buttonStyle(.borderedProminent)
                }
            }
            List(selection: $selection) {
                ForEach(items, id: \.self) { item in
                    Text(display(item)).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                        .help(item)
                }
                .onMove { items.move(fromOffsets: $0, toOffset: $1); dirty = true }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if items.isEmpty { Text("Using Mole defaults").foregroundStyle(.secondary) }
            }
            HStack {
                TextField(allowPatterns ? "Path or glob, e.g. ~/Library/Caches/Foo/*" : "~/path/to/folder", text: $newItem)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addTyped)
                Button(action: addTyped) { Image(systemName: "plus") }.disabled(newItem.isEmpty)
                Button(action: browse) { Image(systemName: "folder.badge.plus") }.help("Choose folders…")
                Button {
                    items.removeAll { selection.contains($0) }
                    selection.removeAll()
                    dirty = true
                } label: { Image(systemName: "minus") }
                .disabled(selection.isEmpty)
            }
            Text(footnote).font(.caption).foregroundStyle(.secondary).lineLimit(1...6)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(14)
        .onAppear(perform: reload)
    }

    private func reload() {
        items = load()
        dirty = false
        error = nil
    }

    private func addTyped() {
        let t = newItem.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !items.contains(t) else { return }
        items.append(t)
        newItem = ""
        dirty = true
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = allowPatterns
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                let p = ConfigStore.abbreviate(url.path)
                if !items.contains(p) { items.append(p) }
            }
            dirty = true
        }
    }

    private func commit() {
        do {
            try save(items)
            dirty = false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
