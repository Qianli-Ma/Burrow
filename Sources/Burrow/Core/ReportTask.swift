import Foundation
import Observation

/// Runs a non-interactive `mo` command (usually a --dry-run), streams its
/// progress and parses the final output into a Report.
@Observable
final class ReportTask {
    var running = false
    var report: Report?
    var raw = ""
    var lastLine = ""
    var error: String?
    var finishedAt: Date?

    @ObservationIgnored private var task: Task<Void, Never>?

    /// `answers` is fed to stdin, which some previews need to get past a
    /// confirmation prompt. Only allowed for --dry-run, where nothing changes.
    func run(_ app: AppModel, _ args: [String], answers: String? = nil) {
        precondition(answers == nil || args.contains("--dry-run"), "stdin answers are only allowed for dry runs")
        cancel()
        running = true
        error = nil
        lastLine = "Starting…"
        var args = args
        if Settings.shared.debugMode { args.append("--debug") }
        task = Task { @MainActor [weak self] in
            do {
                let result = try await app.capture(args, input: answers) { line in
                    let clean = line.strippingANSI.trimmingCharacters(in: .whitespaces)
                    guard !clean.isEmpty else { return }
                    Task { @MainActor in self?.lastLine = clean }
                }
                guard let self, !Task.isCancelled else { return }
                self.raw = result.stdout + (result.stderr.isEmpty ? "" : "\n" + result.stderr)
                self.report = Report.parse(result.stdout)
                if result.status != 0 && self.report?.sections.isEmpty != false && self.report?.summary.isEmpty != false {
                    // Surface Mole's own explanation (it often prints it on stdout).
                    let tail = (result.stdout + "\n" + result.stderr).strippingANSI
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty && !$0.contains("DRY RUN MODE") }
                        .suffix(3)
                    self.error = tail.isEmpty ? "mo exited with status \(result.status)" : tail.joined(separator: "\n")
                }
                self.finishedAt = Date()
            } catch {
                self?.error = error.localizedDescription
            }
            self?.running = false
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        running = false
    }
}
