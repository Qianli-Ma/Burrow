import SwiftUI

struct CleanView: View {
    @Environment(AppModel.self) private var app
    @State private var preview = ReportTask()
    @State private var showFileList = false
    @State private var fileList = ""
    @State private var externalVolume: String?
    @State private var volumes: [URL] = []

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(icon: "sparkles", title: "Deep Clean",
                       blurb: "Removes known-safe caches, logs, temp files, developer junk and leftovers from apps you already uninstalled. Empties the Trash unless it's protected.",
                       tint: .blue) {
                RunControls(scanning: preview.running, runLabel: "Clean", runIcon: "sparkles",
                            onScan: { preview.run(app, ["clean", "--dry-run"]) },
                            onRun: runClean,
                            onCancel: { preview.cancel() })
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if preview.running {
                        HStack { ProgressView().controlSize(.small); Text(preview.lastLine).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    if let err = preview.error {
                        Label(err, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if let report = preview.report {
                        SummaryBanner(lines: report.summary.filter { !$0.hasPrefix("Use mo clean") })
                        HStack {
                            if let list = report.detailListPath {
                                Button { loadFileList(list) } label: { Label("Show every file", systemImage: "doc.text.magnifyingglass") }
                                Button { Finder.reveal(list) } label: { Label("Reveal list", systemImage: "folder") }
                            }
                            Spacer()
                            Button { app.selection = .protection } label: { Label("Protect caches…", systemImage: "lock.shield") }
                        }
                        let notes = report.preamble.filter { $0.contains("sudo") || $0.contains("Admin") }
                        ForEach(notes, id: \.self) { n in
                            HStack {
                                Label(n.trimmingCharacters(in: CharacterSet(charactersIn: "◎ ")), systemImage: "lock")
                                    .font(.callout).foregroundStyle(.secondary)
                                if n.contains("need sudo"), let bin = app.binary {
                                    Button("Full preview with admin…") {
                                        app.runShell("Clean preview (admin)", "sudo -v && \"\(bin)\" clean --dry-run")
                                    }
                                }
                            }
                        }
                        ReportView(report: report)
                        RawOutput(text: preview.raw)
                    } else if !preview.running {
                        intro
                    }
                    externalCard
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $showFileList) { FileListSheet(text: fileList) }
        .onAppear(perform: loadVolumes)
    }

    private var intro: some View {
        Card(title: "How it works", icon: "info.circle") {
            Text("1. **Preview** runs `mo clean --dry-run` and lists what would be removed. Nothing is deleted.")
            Text("2. **Clean** runs the real cleanup in a terminal. If system caches need admin rights, Mole asks for your password there.")
            Text("Protected caches and custom paths are managed under **Protection**. Every action is recorded in **History**.")
        }
        .font(.callout)
    }

    private var externalCard: some View {
        Card(title: "External volume", icon: "externaldrive") {
            Text("Remove macOS metadata (.DS_Store, ._ files, .Spotlight-V100, .fseventsd, .Trashes) from a mounted external drive.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Picker("Volume", selection: $externalVolume) {
                    Text("Choose…").tag(String?.none)
                    ForEach(volumes, id: \.path) { v in Text(v.lastPathComponent).tag(Optional(v.path)) }
                }
                .frame(maxWidth: 260)
                Button("Refresh", action: loadVolumes)
                Spacer()
                Button("Preview") {
                    if let v = externalVolume { app.runInTerminal("Clean external volume (preview)", ["clean", "--external", v, "--dry-run"]) }
                }
                .disabled(externalVolume == nil)
                Button("Clean volume") {
                    if let v = externalVolume { app.runInTerminal("Clean external volume", ["clean", "--external", v]) }
                }
                .disabled(externalVolume == nil)
            }
        }
    }

    private func runClean() {
        app.runInTerminal("Clean", ["clean"]) { _ in preview.report = nil }
    }

    private func loadFileList(_ path: String) {
        fileList = (try? String(contentsOfFile: path, encoding: .utf8)) ?? "Could not read \(path)"
        showFileList = true
    }

    private func loadVolumes() {
        let keys: [URLResourceKey] = [.volumeIsInternalKey, .volumeIsRootFileSystemKey]
        volumes = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? [])
            .filter { url in
                let v = try? url.resourceValues(forKeys: Set(keys))
                return url.path.hasPrefix("/Volumes/") && v?.volumeIsRootFileSystem != true
            }
    }
}

struct FileListSheet: View {
    var text: String
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Cleanup file list").font(.headline)
                Spacer()
                TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(width: 220)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
            Divider()
            ScrollView {
                Text(filtered)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
        }
        .frame(minWidth: 760, minHeight: 520)
    }

    private var filtered: String {
        guard !filter.isEmpty else { return text }
        return text.components(separatedBy: .newlines).filter { $0.localizedCaseInsensitiveContains(filter) }.joined(separator: "\n")
    }
}
