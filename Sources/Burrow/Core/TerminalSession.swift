import AppKit
import SwiftTerm
import SwiftUI

/// A request to run `mo` inside an embedded terminal. Used for anything that
/// can prompt: sudo passwords, confirmation keys, and Mole's own TUIs.
struct TerminalJob: Identifiable {
    let id = UUID()
    var title: String
    var args: [String]
    /// Runs the binary through the user's shell instead of `mo` (e.g. brew install).
    var shellCommand: String? = nil
    var onFinish: ((Int32?) -> Void)? = nil
}

/// Owns one pseudo-terminal process and reports when it exits.
final class TerminalController: NSObject, LocalProcessTerminalViewDelegate, ObservableObject {
    @Published var running = false
    @Published var exitCode: Int32?
    @Published var title = ""
    let view: LocalProcessTerminalView
    private let job: TerminalJob
    private var started = false
    private var finished = false
    private var watchdog: Timer?

    init(job: TerminalJob) {
        self.job = job
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        super.init()
        view.processDelegate = self
        view.font = NSFont.monospacedSystemFont(ofSize: Settings.shared.terminalFontSize, weight: .regular)
        view.nativeBackgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1)
        view.nativeForegroundColor = NSColor(calibratedWhite: 0.92, alpha: 1)
        view.caretColor = .systemGreen
        view.optionAsMetaKey = true
    }

    func start(binary: String?) {
        guard !started else { return }
        started = true
        running = true
        let env = MoleCLI.environment(terminal: true).map { "\($0.key)=\($0.value)" }
        let home = NSHomeDirectory()
        if let cmd = job.shellCommand {
            let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
            view.startProcess(executable: shell, args: ["-lc", cmd], environment: env,
                              execName: nil, currentDirectory: home)
        } else if let binary {
            view.startProcess(executable: binary, args: job.args, environment: env,
                              execName: nil, currentDirectory: home)
        } else {
            view.feed(text: "Mole (mo) was not found. Install it from Settings → General.\r\n")
            running = false
        }
        DispatchQueue.main.async { self.view.window?.makeFirstResponder(self.view) }
        startWatchdog()
    }

    /// SwiftTerm activates its exit monitor before installing the handler, so
    /// a process that exits quickly can go unnoticed. Reap it ourselves.
    private func startWatchdog() {
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, !self.finished else { return }
            let pid = self.view.process.shellPid
            guard pid > 0 else { return }
            var status: Int32 = 0
            let r = waitpid(pid, &status, WNOHANG)
            if r == pid {
                let exited = (status & 0x7f) == 0
                self.finish(exitCode: exited ? (status >> 8) & 0xff : nil)
            } else if r == -1 && errno == ECHILD && !self.view.process.running {
                self.finish(exitCode: nil)
            }
        }
    }

    private func finish(exitCode: Int32?) {
        guard !finished else { return }
        finished = true
        watchdog?.invalidate()
        watchdog = nil
        running = false
        self.exitCode = exitCode
        let code = exitCode.map { String($0) } ?? "?"
        // Let any output still in flight land before the footer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.view.feed(text: "\r\n\u{1B}[2m── process exited (\(code)) ──\u{1B}[0m\r\n")
            self.job.onFinish?(exitCode)
        }
    }

    func terminate() {
        if running {
            let pid = view.process.shellPid
            view.process.terminate()
            if pid > 0 { kill(pid, SIGTERM) }
        }
    }

    func sendInterrupt() {
        view.send([0x03])
    }

    // MARK: LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        DispatchQueue.main.async { self.title = title }
    }
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { self.finish(exitCode: exitCode) }
    }
}

struct TerminalHost: NSViewRepresentable {
    let controller: TerminalController
    func makeNSView(context: Context) -> LocalProcessTerminalView { controller.view }
    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}
}

/// Sheet that runs a TerminalJob and stays open so the user can read the result.
struct TerminalSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller: TerminalController
    let job: TerminalJob

    init(job: TerminalJob) {
        self.job = job
        _controller = StateObject(wrappedValue: TerminalController(job: job))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(job.title).font(.headline)
                    Text(commandLine).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if controller.running {
                    ProgressView().controlSize(.small)
                    Button("Interrupt") { controller.sendInterrupt() }
                        .help("Send Ctrl-C to Mole")
                } else if let code = controller.exitCode {
                    Label(code == 0 ? "Finished" : "Exited \(code)",
                          systemImage: code == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(code == 0 ? .green : .orange)
                }
                Button(controller.running ? "Stop" : "Done") {
                    controller.terminate()
                    dismiss()
                }
                .keyboardShortcut(controller.running ? .cancelAction : .defaultAction)
            }
            .padding(12)
            Divider()
            TerminalHost(controller: controller)
                .frame(minWidth: 820, minHeight: 480)
            HStack {
                Text("Keyboard input goes straight to Mole: use arrow keys, Space, Enter, and type your password when sudo asks.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .onAppear { controller.start(binary: app.binary) }
    }

    private var commandLine: String {
        if let c = job.shellCommand { return c }
        return (["mo"] + job.args).map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }
}
