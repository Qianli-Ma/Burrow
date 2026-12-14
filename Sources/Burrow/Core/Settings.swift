import Foundation
import Observation

/// App-level preferences. These shape how Burrow invokes `mo`; Mole's own
/// configuration lives in ~/.config/mole and is edited through ConfigStore.
@Observable
final class Settings {
    static let shared = Settings()
    private let d = UserDefaults.standard

    var binaryOverride: String { didSet { d.set(binaryOverride, forKey: "binaryOverride") } }
    var debugMode: Bool { didSet { d.set(debugMode, forKey: "debugMode") } }
    var disableOperationLog: Bool { didSet { d.set(disableOperationLog, forKey: "disableOperationLog") } }
    var uninstallPermanent: Bool { didSet { d.set(uninstallPermanent, forKey: "uninstallPermanent") } }
    var purgeIncludeEmpty: Bool { didSet { d.set(purgeIncludeEmpty, forKey: "purgeIncludeEmpty") } }
    var statusInterval: Double { didSet { d.set(statusInterval, forKey: "statusInterval") } }
    var procAlertsEnabled: Bool { didSet { d.set(procAlertsEnabled, forKey: "procAlertsEnabled") } }
    var procCPUThreshold: Double { didSet { d.set(procCPUThreshold, forKey: "procCPUThreshold") } }
    var procCPUWindowMinutes: Double { didSet { d.set(procCPUWindowMinutes, forKey: "procCPUWindowMinutes") } }
    var historyLimit: Int { didSet { d.set(historyLimit, forKey: "historyLimit") } }
    var terminalFontSize: Double { didSet { d.set(terminalFontSize, forKey: "terminalFontSize") } }
    var launcherApp: String? { didSet { d.set(launcherApp, forKey: "launcherApp") } }

    private init() {
        d.register(defaults: [
            "statusInterval": 2.0,
            "procAlertsEnabled": true,
            "procCPUThreshold": 100.0,
            "procCPUWindowMinutes": 5.0,
            "historyLimit": 50,
            "terminalFontSize": 12.0,
        ])
        binaryOverride = d.string(forKey: "binaryOverride") ?? ""
        debugMode = d.bool(forKey: "debugMode")
        disableOperationLog = d.bool(forKey: "disableOperationLog")
        uninstallPermanent = d.bool(forKey: "uninstallPermanent")
        purgeIncludeEmpty = d.bool(forKey: "purgeIncludeEmpty")
        statusInterval = d.double(forKey: "statusInterval")
        procAlertsEnabled = d.bool(forKey: "procAlertsEnabled")
        procCPUThreshold = d.double(forKey: "procCPUThreshold")
        procCPUWindowMinutes = d.double(forKey: "procCPUWindowMinutes")
        historyLimit = d.integer(forKey: "historyLimit")
        terminalFontSize = d.double(forKey: "terminalFontSize")
        launcherApp = d.string(forKey: "launcherApp")
    }

    /// Flags forwarded to `mo status` so the native dashboard and the TUI
    /// share the same process-alert tuning.
    var statusFlags: [String] {
        var f = ["--proc-cpu-alerts=\(procAlertsEnabled)"]
        if procAlertsEnabled {
            f.append("--proc-cpu-threshold=\(Int(procCPUThreshold))")
            f.append("--proc-cpu-window=\(Int(procCPUWindowMinutes))m")
        }
        return f
    }
}
