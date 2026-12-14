import SwiftUI

struct OptimizeView: View {
    @Environment(AppModel.self) private var app
    @State private var preview = ReportTask()
    @State private var skipped = Set<String>()
    @State private var customPatterns: [String] = []
    @State private var dirty = false
    @State private var saveError: String?

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(icon: "wrench.and.screwdriver", title: "Optimize",
                       blurb: "Runs bounded maintenance for Finder, network, databases and macOS services. Tasks that aren't needed or safe right now are skipped with a reason.",
                       tint: .indigo) {
                RunControls(scanning: preview.running, runLabel: "Optimize", runIcon: "bolt.fill",
                            onScan: { preview.run(app, ["optimize", "--dry-run"]) },
                            onRun: { app.runInTerminal("Optimize", ["optimize"]) { _ in preview.report = nil } },
                            onCancel: { preview.cancel() })
            }
            Divider()
            HSplitView {
                tasksList
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if preview.running {
                            HStack { ProgressView().controlSize(.small); Text(preview.lastLine).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        if let e = preview.error { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                        if let r = preview.report {
                            SummaryBanner(lines: r.summary)
                            ReportView(report: r, hideEmptySections: false)
                            RawOutput(text: preview.raw)
                        } else if !preview.running {
                            EmptyState(icon: "eye", title: "Preview optimization",
                                       message: "Click Preview to see what each task would do on this Mac (`mo optimize --dry-run`).")
                        }
                    }
                    .padding(20)
                }
                .frame(minWidth: 400)
            }
        }
        .onAppear(perform: load)
    }

    private var tasksList: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Tasks").font(.headline)
                Spacer()
                if dirty {
                    Button("Revert", action: load)
                    Button("Save", action: save).buttonStyle(.borderedProminent)
                }
            }
            .padding(12)
            List {
                Section {
                    ForEach(app.catalogs.optimize) { item in
                        Toggle(isOn: Binding(
                            get: { !skipped.contains(item.pattern) },
                            set: { on in
                                if on { skipped.remove(item.pattern) } else { skipped.insert(item.pattern) }
                                dirty = true
                            })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                if !item.detail.isEmpty {
                                    Text(item.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }
                } footer: {
                    Text("Turned-off tasks are written to ~/.config/mole/whitelist_optimize and skipped by `mo optimize`.")
                        .font(.caption)
                }
                if !customPatterns.isEmpty {
                    Section("Path exclusions") {
                        ForEach(customPatterns, id: \.self) { Text($0).font(.caption.monospaced()) }
                        Button("Edit in Protection…") { app.selection = .protection }
                    }
                }
            }
            if let saveError { Text(saveError).font(.caption).foregroundStyle(.red).padding(8) }
        }
    }

    private func load() {
        let known = Set(app.catalogs.optimize.map(\.pattern))
        let patterns = ConfigStore.readPatterns(ConfigStore.optimizeWhitelist) ?? []
        skipped = Set(patterns.filter { known.contains($0) })
        customPatterns = patterns.filter { !known.contains($0) }
        dirty = false
    }

    private func save() {
        do {
            let ordered = app.catalogs.optimize.map(\.pattern).filter { skipped.contains($0) }
            try ConfigStore.writeOptimizeWhitelist(ordered + customPatterns)
            dirty = false
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}
