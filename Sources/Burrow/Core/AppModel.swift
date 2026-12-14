import Foundation
import Observation

enum Pane: String, CaseIterable, Identifiable {
    case status, clean, uninstall, optimize, analyze, purge, installer, history, protection, terminal, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .status: "Status"
        case .clean: "Clean"
        case .uninstall: "Uninstall"
        case .optimize: "Optimize"
        case .analyze: "Analyze"
        case .purge: "Purge"
        case .installer: "Installers"
        case .history: "History"
        case .protection: "Protection"
        case .terminal: "Terminal"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .status: "gauge.with.dots.needle.67percent"
        case .clean: "sparkles"
        case .uninstall: "trash.square"
        case .optimize: "wrench.and.screwdriver"
        case .analyze: "chart.pie"
        case .purge: "hammer"
        case .installer: "shippingbox"
        case .history: "clock.arrow.circlepath"
        case .protection: "lock.shield"
        case .terminal: "terminal"
        case .settings: "gearshape"
        }
    }

    var subtitle: String {
        switch self {
        case .status: "Live system health"
        case .clean: "Caches, logs, leftovers"
        case .uninstall: "Apps and their leftovers"
        case .optimize: "Refresh caches & services"
        case .analyze: "Explore disk usage"
        case .purge: "Project build artifacts"
        case .installer: "DMG, PKG, ISO files"
        case .history: "Cleanup activity"
        case .protection: "Whitelists & scan paths"
        case .terminal: "Interactive mo menu"
        case .settings: "Mole & Burrow options"
        }
    }

    static let groups: [(String, [Pane])] = [
        ("Monitor", [.status, .analyze]),
        ("Clean Up", [.clean, .uninstall, .purge, .installer]),
        ("Maintain", [.optimize, .history]),
        ("Customize", [.protection, .terminal, .settings]),
    ]
}

@Observable
final class AppModel {
    static let shared = AppModel()
    var selection: Pane? = .status
    var binary: String?
    var version: String?
    var versionInfo: [String: String] = [:]
    var job: TerminalJob?
    var catalogs: (clean: [ConfigStore.CatalogItem], optimize: [ConfigStore.CatalogItem], defaults: [String]) =
        (FallbackCatalog.clean, FallbackCatalog.optimize, FallbackCatalog.defaults)
    var catalogFromCLI = false

    init() { refreshBinary() }

    func refreshBinary() {
        let override = Settings.shared.binaryOverride
        DispatchQueue.global(qos: .userInitiated).async {
            let bin = MoleCLI.locate(override: override)
            var info: [String: String] = [:]
            if let bin, let out = try? MoleCLI.runSync(bin, ["--version"]) {
                for line in out.strippingANSI.components(separatedBy: .newlines) {
                    if let r = line.range(of: "Mole version ") {
                        info["Version"] = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                    } else if let c = line.firstIndex(of: ":") {
                        let k = line[..<c].trimmingCharacters(in: .whitespaces)
                        let v = line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
                        if !k.isEmpty, !v.isEmpty { info[k] = v }
                    }
                }
            }
            let catalogs = ConfigStore.loadCatalogs(binary: bin)
            let fromCLI = bin.flatMap(MoleCLI.libraryRoot(forBinary:)) != nil
            DispatchQueue.main.async {
                self.binary = bin
                self.versionInfo = info
                self.version = info["Version"]
                self.catalogs = catalogs
                self.catalogFromCLI = fromCLI
            }
        }
    }

    /// Run `mo <args>` in the embedded terminal sheet.
    func runInTerminal(_ title: String, _ args: [String], onFinish: ((Int32?) -> Void)? = nil) {
        var args = args
        if Settings.shared.debugMode, !args.contains("--debug"), args.first != "update", args.first != "remove",
           args.first != "touchid", args.first != "completion" {
            args.append("--debug")
        }
        job = TerminalJob(title: title, args: args, onFinish: onFinish)
    }

    func runShell(_ title: String, _ command: String, onFinish: ((Int32?) -> Void)? = nil) {
        job = TerminalJob(title: title, args: [], shellCommand: command, onFinish: onFinish)
    }

    /// Run `mo <args>` non-interactively and return its output.
    func capture(_ args: [String], input: String? = nil, onLine: (@Sendable (String) -> Void)? = nil) async throws -> MoleCLI.Result {
        guard let binary else { throw BurrowError.missingBinary }
        return try await MoleCLI.capture(binary, args, input: input, onLine: onLine)
    }
}

enum BurrowError: LocalizedError {
    case missingBinary
    case decode(String)
    var errorDescription: String? {
        switch self {
        case .missingBinary: "Mole (mo) is not installed or could not be found."
        case .decode(let s): "Could not read Mole's output: \(s)"
        }
    }
}
