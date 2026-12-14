import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(Settings.self) private var settings
    @State private var touchID: String?
    @State private var statusPrefs: [String: String] = [:]
    @State private var confirmRemove = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Mole CLI") {
                LabeledContent("Executable") {
                    HStack {
                        Text(app.binary.map(ConfigStore.abbreviate) ?? "Not found")
                            .foregroundStyle(app.binary == nil ? .orange : .primary)
                            .textSelection(.enabled)
                        Spacer()
                        if let b = app.binary { Button("Reveal") { Finder.reveal(b) } }
                    }
                }
                HStack {
                    TextField("Custom path (leave empty to auto-detect)", text: $settings.binaryOverride)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose…", action: chooseBinary)
                    Button("Detect") { app.refreshBinary(); StatusMonitor.shared.restart(binary: app.binary) }
                }
                if !app.versionInfo.isEmpty {
                    ForEach(app.versionInfo.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                        LabeledContent(k, value: v)
                    }
                }
                HStack {
                    Button("Update") { app.runInTerminal("Update Mole", ["update"]) { _ in app.refreshBinary() } }
                    Button("Force reinstall") { app.runInTerminal("Update Mole", ["update", "--force"]) { _ in app.refreshBinary() } }
                    Button("Update to nightly") { app.runInTerminal("Update Mole (nightly)", ["update", "--nightly"]) { _ in app.refreshBinary() } }
                        .help("Latest unreleased main build. Script installs only.")
                    Spacer()
                    if app.binary == nil {
                        Button("Install with Homebrew") { app.runShell("Install Mole", "brew install mole") { _ in app.refreshBinary() } }
                    }
                }
            }

            Section("Running commands") {
                Toggle("Debug logs (--debug)", isOn: $settings.debugMode)
                Toggle("Don't record operations (MO_NO_OPLOG=1)", isOn: $settings.disableOperationLog)
                    .help("Mole normally records cleanup activity in ~/Library/Logs/mole/operations.log")
                Toggle("Uninstall skips the Trash (--permanent)", isOn: $settings.uninstallPermanent)
                Toggle("Purge includes empty artifact folders (--include-empty)", isOn: $settings.purgeIncludeEmpty)
                Stepper("Terminal font size: \(Int(settings.terminalFontSize)) pt", value: $settings.terminalFontSize, in: 9...20)
            }

            Section {
                Stepper("Refresh every \(Int(settings.statusInterval)) s", value: $settings.statusInterval, in: 1...10)
                Toggle("Alert on sustained high-CPU processes", isOn: $settings.procAlertsEnabled)
                if settings.procAlertsEnabled {
                    Stepper("Threshold: \(Int(settings.procCPUThreshold))% CPU", value: $settings.procCPUThreshold, in: 10...800, step: 10)
                    Stepper("Window: \(Int(settings.procCPUWindowMinutes)) min", value: $settings.procCPUWindowMinutes, in: 1...60)
                }
                Toggle("Show cat in TUI", isOn: Binding(
                    get: { statusPrefs["cat_hidden"] != "true" },
                    set: { setPref("cat_hidden", $0 ? "false" : "true") }))
                Picker("CPU cores in TUI", selection: Binding(
                    get: { statusPrefs["cpu_cores"] ?? "2" },
                    set: { setPref("cpu_cores", $0) })) {
                    Text("2").tag("2"); Text("4").tag("4"); Text("8").tag("8"); Text("All").tag("0")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Status")
            } footer: {
                Text("Alert settings are passed to `mo status` as --proc-cpu-* flags. TUI display preferences live in ~/.config/mole/status_prefs.")
            }
            .onChange(of: settings.statusInterval) { StatusMonitor.shared.restart(binary: app.binary) }
            .onChange(of: settings.procAlertsEnabled) { StatusMonitor.shared.restart(binary: app.binary) }
            .onChange(of: settings.procCPUThreshold) { StatusMonitor.shared.restart(binary: app.binary) }
            .onChange(of: settings.procCPUWindowMinutes) { StatusMonitor.shared.restart(binary: app.binary) }

            Section("Touch ID for sudo") {
                LabeledContent("Status", value: touchID ?? "Checking…")
                HStack {
                    Button("Enable") { app.runInTerminal("Enable Touch ID for sudo", ["touchid", "enable"]) { _ in loadTouchID() } }
                    Button("Disable") { app.runInTerminal("Disable Touch ID for sudo", ["touchid", "disable"]) { _ in loadTouchID() } }
                    Button("Preview change") { app.runInTerminal("Touch ID (dry run)", ["touchid", "enable", "--dry-run"]) }
                }
            }

            Section("Shell & launchers") {
                HStack {
                    Text("Tab completion for zsh, bash and fish")
                    Spacer()
                    Button("Set up…") { app.runInTerminal("Shell completion", ["completion"]) }
                }
                HStack {
                    TextField("Terminal app for launchers (MO_LAUNCHER_APP)", text: Binding(
                        get: { settings.launcherApp ?? "" }, set: { settings.launcherApp = $0 }))
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("Raycast & Alfred quick launchers")
                    Spacer()
                    Button("Install…") {
                        app.runShell("Quick launchers",
                                     "curl -fsSL https://raw.githubusercontent.com/tw93/Mole/main/scripts/setup-quick-launchers.sh | bash")
                    }
                }
            }

            Section("Files") {
                HStack {
                    Button("Open ~/.config/mole") {
                        try? FileManager.default.createDirectory(at: ConfigStore.dir, withIntermediateDirectories: true)
                        Finder.open(ConfigStore.dir.path)
                    }
                    Button("Open logs") { Finder.reveal(ConfigStore.operationsLog.path) }
                    Button("Grant Full Disk Access…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                    .help("Lets Analyze and Clean read protected folders")
                }
            }

            Section("Danger zone") {
                HStack {
                    Text("Remove Mole CLI and its configuration from this Mac")
                    Spacer()
                    Button("Preview") { app.runInTerminal("Remove Mole (dry run)", ["remove", "--dry-run"]) }
                    Button("Remove Mole…", role: .destructive) { confirmRemove = true }
                }
            }

            Section {
                Text("Burrow is an unofficial front end for the open-source Mole CLI by tw93 (GPL-3.0). It is not affiliated with or endorsed by the Mole project.")
                    .font(.caption).foregroundStyle(.secondary)
                Link("github.com/tw93/mole", destination: URL(string: "https://github.com/tw93/mole")!).font(.caption)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            loadTouchID()
            statusPrefs = ConfigStore.readStatusPrefs()
        }
        .onChange(of: settings.binaryOverride) { app.refreshBinary() }
        .confirmationDialog("Remove Mole from this Mac?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { app.runInTerminal("Remove Mole", ["remove"]) { _ in app.refreshBinary() } }
        } message: { Text("Runs `mo remove`. Burrow needs the CLI to work.") }
    }

    private func setPref(_ key: String, _ value: String) {
        try? ConfigStore.setStatusPref(key, value)
        statusPrefs = ConfigStore.readStatusPrefs()
    }

    private func loadTouchID() {
        guard app.binary != nil else { touchID = "Mole not installed"; return }
        Task { @MainActor in
            let r = try? await app.capture(["touchid", "status"])
            touchID = r?.stdout.strippingANSI.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty }?
                .drop(while: { !$0.isLetter }).description ?? "Unknown"
        }
    }

    private func chooseBinary() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
        if panel.runModal() == .OK, let url = panel.url { settings.binaryOverride = url.path }
    }
}

/// Full-pane embedded terminal running Mole's interactive main menu.
struct InteractiveTerminalView: View {
    @Environment(AppModel.self) private var app
    @State private var session = UUID()
    @State private var command = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "terminal").foregroundStyle(.secondary)
                Text("mo").font(.headline.monospaced())
                TextField("arguments, e.g. analyze ~/Downloads  ·  clean --whitelist  ·  --help", text: $command)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .onSubmit { session = UUID() }
                Button("Run") { session = UUID() }
                Menu("Presets") {
                    Button("Main menu") { command = ""; session = UUID() }
                    Button("Clean whitelist manager") { command = "clean --whitelist"; session = UUID() }
                    Button("Optimize whitelist manager") { command = "optimize --whitelist"; session = UUID() }
                    Button("Purge paths") { command = "purge --paths"; session = UUID() }
                    Button("Touch ID menu") { command = "touchid"; session = UUID() }
                    Button("History") { command = "history"; session = UUID() }
                    Button("Help") { command = "--help"; session = UUID() }
                }
                .fixedSize()
            }
            .padding(10)
            Divider()
            EmbeddedTerminal(args: splitArgs(command))
                .id(session)
        }
    }

    /// Splits on spaces while honoring simple single/double quotes.
    private func splitArgs(_ s: String) -> [String] {
        var out: [String] = [], cur = "", quote: Character?
        for c in s {
            if let q = quote {
                if c == q { quote = nil } else { cur.append(c) }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == " " {
                if !cur.isEmpty { out.append(cur); cur = "" }
            } else {
                cur.append(c)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out.map { $0.hasPrefix("~") ? ($0 as NSString).expandingTildeInPath : $0 }
    }
}

private struct EmbeddedTerminal: View {
    @Environment(AppModel.self) private var app
    @StateObject private var controller: TerminalController

    init(args: [String]) {
        _controller = StateObject(wrappedValue: TerminalController(job: TerminalJob(title: "mo", args: args)))
    }

    var body: some View {
        TerminalHost(controller: controller)
            .onAppear { controller.start(binary: app.binary) }
            .onDisappear { controller.terminate() }
            .overlay(alignment: .bottomTrailing) {
                if !controller.running {
                    Text("Session ended. Press Run to start again.")
                        .font(.caption).padding(8)
                        .background(.regularMaterial, in: Capsule())
                        .padding(12)
                }
            }
    }
}
