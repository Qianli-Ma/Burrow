import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var app
    @Environment(Settings.self) private var settings
    @State private var report: HistoryReport?
    @State private var loading = false
    @State private var error: String?
    @State private var tab = 0
    @State private var filter = ""

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            PaneHeader(icon: "clock.arrow.circlepath", title: "History",
                       blurb: "Every clean, purge, uninstall and optimize run is logged to ~/Library/Logs/mole. Review what was removed, trashed or skipped.",
                       tint: .gray) {
                Stepper("Last \(settings.historyLimit)", value: $settings.historyLimit, in: 10...200, step: 10)
                    .onChange(of: settings.historyLimit) { load() }
                Button { load() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                if let ops = report?.logs?.operations {
                    Button { Finder.reveal(ops) } label: { Label("Logs", systemImage: "folder") }
                }
            }
            Divider()
            HStack {
                Picker("", selection: $tab) {
                    Text("Sessions (\(report?.sessions?.count ?? 0))").tag(0)
                    Text("Deletions (\(report?.deletions?.count ?? 0))").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
                Spacer()
                if settings.disableOperationLog {
                    Label("Logging is off for runs started from Burrow", systemImage: "eye.slash").font(.caption).foregroundStyle(.orange)
                }
                TextField("Filter", text: $filter).textFieldStyle(.roundedBorder).frame(width: 180)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)

            if loading && report == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, report == nil {
                EmptyState(icon: "exclamationmark.triangle", title: "Couldn't load history", message: error)
            } else if tab == 0 {
                sessions
            } else {
                deletions
            }
        }
        .onAppear { if report == nil { load() } }
    }

    private var sessions: some View {
        let rows = (report?.sessions ?? []).filter { filter.isEmpty || ($0.command ?? "").localizedCaseInsensitiveContains(filter) }
        return Group {
            if rows.isEmpty {
                EmptyState(icon: "tray", title: "No sessions yet", message: "Run a clean, purge or optimize to see it here.")
            } else {
                Table(rows) {
                    TableColumn("Command") { s in
                        HStack {
                            Text(s.command ?? "?").font(.body.weight(.medium))
                            if s.attribution == "ambiguous" { Tag(text: "Ambiguous", color: .orange) }
                            if (s.ended_at ?? "").isEmpty { Tag(text: "No end marker", color: .gray) }
                        }
                    }
                    .width(min: 140, ideal: 180)
                    TableColumn("Started") { s in Text(s.started_at ?? "").monospacedDigit() }
                    TableColumn("Items") { s in Text("\(s.items ?? 0)").monospacedDigit() }.width(60)
                    TableColumn("Size") { s in Text(s.size ?? "").monospacedDigit() }.width(80)
                    TableColumn("Actions") { s in
                        let a = s.actions
                        Text([("removed", a?.removed), ("trashed", a?.trashed), ("skipped", a?.skipped),
                              ("failed", a?.failed), ("rebuilt", a?.rebuilt)]
                            .compactMap { k, v in (v ?? 0) > 0 ? "\(v!) \(k)" : nil }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var deletions: some View {
        let rows = (report?.deletions ?? []).filter { filter.isEmpty || ($0.path ?? "").localizedCaseInsensitiveContains(filter) }
        return Group {
            if rows.isEmpty {
                EmptyState(icon: "tray", title: "No deletions recorded", message: "Removed and trashed paths appear here.")
            } else {
                Table(rows) {
                    TableColumn("Time") { d in Text(d.timestamp ?? "").monospacedDigit() }.width(min: 140, ideal: 160)
                    TableColumn("Mode") { d in Text(d.mode ?? "") }.width(70)
                    TableColumn("Status") { d in
                        Text(d.status ?? "").foregroundStyle(d.status == "ok" || d.status == "removed" ? .green : .secondary)
                    }.width(80)
                    TableColumn("Size") { d in Text(d.size_kb.map { ByteFormat.string($0 * 1024) } ?? "–").monospacedDigit() }.width(80)
                    TableColumn("Path") { d in
                        Text(ConfigStore.abbreviate(d.path ?? "")).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func load() {
        loading = true
        Task { @MainActor in
            defer { loading = false }
            do {
                let r = try await app.capture(["history", "--json", "--limit", "\(settings.historyLimit)"])
                let start = r.stdout.firstIndex(of: "{") ?? r.stdout.startIndex
                report = try JSONDecoder().decode(HistoryReport.self, from: Data(r.stdout[start...].utf8))
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
