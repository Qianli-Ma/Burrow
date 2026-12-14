import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        NavigationSplitView {
            List(selection: $app.selection) {
                ForEach(Pane.groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { pane in
                            Label(pane.title, systemImage: pane.icon)
                                .tag(pane)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) { BinaryBadge().padding(10) }
        } detail: {
            Group {
                if app.binary == nil && app.selection != .settings {
                    MissingBinaryView()
                } else {
                    switch app.selection ?? .status {
                    case .status: StatusView()
                    case .clean: CleanView()
                    case .uninstall: UninstallView()
                    case .optimize: OptimizeView()
                    case .analyze: AnalyzeView()
                    case .purge: PurgeView()
                    case .installer: InstallerView()
                    case .history: HistoryView()
                    case .protection: ProtectionView()
                    case .terminal: InteractiveTerminalView()
                    case .settings: SettingsView()
                    }
                }
            }
            // A pane must never dictate the window's minimum height: if one over-reports
            // it, the split view grows past the window and slides under the titlebar.
            .frame(minHeight: 0, maxHeight: .infinity)
            .navigationTitle(app.selection?.title ?? "Burrow")
            .navigationSubtitle(app.selection?.subtitle ?? "")
        }
        .sheet(item: $app.job) { job in
            TerminalSheet(job: job)
                .environment(app)
        }
    }
}

private struct BinaryBadge: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(app.binary == nil ? Color.orange : Color.green).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.binary == nil ? "Mole not found" : "Mole \(app.version ?? "")")
                    .font(.caption.weight(.medium))
                if let b = app.binary {
                    Text(ConfigStore.abbreviate(b)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct MissingBinaryView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "shippingbox.and.arrow.backward")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.secondary)
            Text("Mole CLI not found").font(.title2.weight(.semibold))
            Text("Burrow is a graphical front end for the open-source Mole CLI (`mo`).\nInstall it, or point Burrow at an existing copy in Settings.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            HStack {
                Button("Install with Homebrew") {
                    app.runShell("Install Mole", "brew install mole") { _ in app.refreshBinary() }
                }
                .buttonStyle(.borderedProminent)
                Button("Install with script") {
                    app.runShell("Install Mole",
                                 "curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh | bash -s -- --prefix \"$HOME/.local/bin\"") { _ in
                        app.refreshBinary()
                    }
                }
                Button("Re-detect") { app.refreshBinary() }
            }
            Button("Choose location in Settings…") { app.selection = .settings }
                .buttonStyle(.link)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
