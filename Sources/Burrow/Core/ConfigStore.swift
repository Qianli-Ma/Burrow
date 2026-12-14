import Foundation

/// Reads and writes Mole's own configuration under ~/.config/mole, keeping
/// the exact file formats the CLI's interactive managers produce.
enum ConfigStore {
    static let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".config/mole")
    static let cleanWhitelist = dir.appendingPathComponent("whitelist")
    static let optimizeWhitelist = dir.appendingPathComponent("whitelist_optimize")
    static let purgePaths = dir.appendingPathComponent("purge_paths")
    static let statusPrefs = dir.appendingPathComponent("status_prefs")
    static let operationsLog = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/mole/operations.log")
    static let finderMetadataSentinel = "FINDER_METADATA"

    struct CatalogItem: Identifiable, Hashable {
        var id: String { pattern }
        var name: String
        var pattern: String
        var category: String
        var detail: String = ""
    }

    // MARK: Pattern files

    /// Returns nil when the file does not exist (Mole then uses its defaults).
    static func readPatterns(_ url: URL) -> [String]? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    static func writeCleanWhitelist(_ patterns: [String]) throws {
        let header = """
        # Mole Whitelist - Protected paths won't be deleted
        # Saved selections replace optional defaults; built-in safety protections still apply.
        # Add one pattern per line to keep items safe.
        """
        try write(cleanWhitelist, header: header, lines: patterns)
    }

    static func writeOptimizeWhitelist(_ patterns: [String]) throws {
        try write(optimizeWhitelist,
                  header: "# Mole Optimization Whitelist - These checks will be skipped during optimization",
                  lines: patterns)
    }

    static func writePurgePaths(_ paths: [String]) throws {
        let header = """
        # Mole Purge Paths - Directories to scan for project artifacts
        # Add one path per line (supports ~ for home directory)
        # Delete all paths or this file to use defaults
        #
        # Example:
        # ~/Documents/MyProjects
        # ~/Work/ClientA
        """
        try write(purgePaths, header: header, lines: paths)
    }

    private static func write(_ url: URL, header: String, lines: [String]) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var seen = Set<String>()
        let unique = lines.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert(expand($0)).inserted }
        var text = header + "\n"
        if !unique.isEmpty { text += "\n" + unique.joined(separator: "\n") + "\n" }
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    static func expand(_ p: String) -> String {
        if p.hasPrefix("~") { return (p as NSString).expandingTildeInPath }
        return p.replacingOccurrences(of: "$HOME", with: NSHomeDirectory())
    }

    static func abbreviate(_ p: String) -> String {
        let home = NSHomeDirectory()
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }

    // MARK: status_prefs (key=value)

    static func readStatusPrefs() -> [String: String] {
        guard let text = try? String(contentsOf: statusPrefs, encoding: .utf8) else { return [:] }
        var out: [String: String] = [:]
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, !t.hasPrefix("#"), let eq = t.firstIndex(of: "=") else { continue }
            out[t[..<eq].trimmingCharacters(in: .whitespaces)] = t[t.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        }
        return out
    }

    static func setStatusPref(_ key: String, _ value: String) throws {
        var prefs = readStatusPrefs()
        prefs[key] = value
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let text = prefs.keys.sorted().map { "\($0)=\(prefs[$0]!)" }.joined(separator: "\n") + "\n"
        try text.write(to: statusPrefs, atomically: true, encoding: .utf8)
    }

    // MARK: Catalogs

    /// Asks the installed Mole for its whitelist and optimize catalogs so the
    /// lists stay in sync with the CLI version. Falls back to a bundled copy.
    static func loadCatalogs(binary: String?) -> (clean: [CatalogItem], optimize: [CatalogItem], defaults: [String]) {
        if let binary, let root = MoleCLI.libraryRoot(forBinary: binary) {
            let script = #"""
            source "$1/lib/manage/whitelist.sh" >/dev/null 2>&1 || exit 1
            echo "@@CLEAN"; get_all_cache_items
            echo "@@OPT"
            for ((i = 0; i < ${#MOLE_OPTIMIZE_ACTIONS[@]}; i++)); do
                printf '%s|%s|optimize_task|%s\n' "${MOLE_OPTIMIZE_WHITELIST_NAMES[$i]}" "${MOLE_OPTIMIZE_ACTIONS[$i]}" "${MOLE_OPTIMIZE_DESCRIPTIONS[$i]}"
            done
            echo "@@DEFAULTS"; printf '%s\n' "${DEFAULT_WHITELIST_PATTERNS[@]}"
            """#
            if let out = try? MoleCLI.runSync("/bin/bash", ["-c", script, "_", root]), out.contains("@@OPT") {
                var clean: [CatalogItem] = [], opt: [CatalogItem] = [], defaults: [String] = []
                var mode = ""
                for line in out.components(separatedBy: .newlines) where !line.isEmpty {
                    if line.hasPrefix("@@") { mode = line; continue }
                    let f = line.components(separatedBy: "|")
                    switch mode {
                    case "@@CLEAN" where f.count >= 3:
                        clean.append(CatalogItem(name: f[0], pattern: expand(f[1]), category: f[2]))
                    case "@@OPT" where f.count >= 3:
                        opt.append(CatalogItem(name: f[0], pattern: f[1], category: f[2], detail: f.count > 3 ? f[3] : ""))
                    case "@@DEFAULTS":
                        defaults.append(line)
                    default: break
                    }
                }
                if !clean.isEmpty { return (clean, opt, defaults) }
            }
        }
        return (FallbackCatalog.clean, FallbackCatalog.optimize, FallbackCatalog.defaults)
    }

    static let categoryNames: [String: String] = [
        "system_cache": "System",
        "ide_cache": "IDEs & Editors",
        "ai_ml_cache": "AI & ML",
        "compiler_cache": "Build & Compiler",
        "package_manager": "Package Managers",
        "browser_cache": "Browsers",
        "network_tools": "Network Tools",
        "container_cache": "Containers",
        "optimize_task": "Tasks",
    ]
}

/// Snapshot of Mole 1.61's catalogs, used only when the installed CLI's
/// library cannot be read.
enum FallbackCatalog {
    static let clean: [ConfigStore.CatalogItem] = [
        ("Apple Mail cache", "$HOME/Library/Caches/com.apple.mail/*", "system_cache"),
        ("Gradle build cache", "$HOME/.gradle/caches/*", "ide_cache"),
        ("Gradle daemon processes cache", "$HOME/.gradle/daemon/*", "ide_cache"),
        ("Xcode DerivedData", "$HOME/Library/Developer/Xcode/DerivedData/*", "ide_cache"),
        ("Xcode internal cache files", "$HOME/Library/Caches/com.apple.dt.Xcode/*", "ide_cache"),
        ("JetBrains IDEs data", "$HOME/Library/Application Support/JetBrains/*", "ide_cache"),
        ("JetBrains IDEs cache", "$HOME/Library/Caches/JetBrains/*", "ide_cache"),
        ("VS Code runtime cache", "$HOME/Library/Application Support/Code/Cache/*", "ide_cache"),
        ("LM Studio app cache", "$HOME/Library/Caches/com.lmstudio.lmstudio/*", "ai_ml_cache"),
        ("Rust Cargo registry cache", "$HOME/.cargo/registry/cache/*", "compiler_cache"),
        ("Swift Package Manager cache", "$HOME/.cache/swift-package-manager/*", "compiler_cache"),
        ("CocoaPods cache", "$HOME/Library/Caches/CocoaPods/*", "package_manager"),
        ("npm package cache", "$HOME/.npm/_cacache/*", "package_manager"),
        ("pip Python package cache", "$HOME/Library/Caches/pip/*", "package_manager"),
        ("Homebrew downloaded packages", "$HOME/Library/Caches/Homebrew/*", "package_manager"),
        ("Playwright browser binaries", "$HOME/Library/Caches/ms-playwright*", "ai_ml_cache"),
        ("Safari web browser cache", "$HOME/Library/Caches/com.apple.Safari/*", "browser_cache"),
        ("Chrome browser cache", "$HOME/Library/Caches/Google/Chrome/*", "browser_cache"),
        ("Firefox browser cache", "$HOME/Library/Caches/Firefox/*", "browser_cache"),
        ("Docker BuildX cache", "$HOME/.docker/buildx/cache/*", "container_cache"),
        ("Font cache", "$HOME/Library/Caches/com.apple.FontRegistry/*", "system_cache"),
        ("Spotlight metadata cache", "$HOME/Library/Caches/com.apple.spotlight/*", "system_cache"),
        ("Trash", "$HOME/.Trash", "system_cache"),
        ("Finder metadata, .DS_Store", "FINDER_METADATA", "system_cache"),
    ].map { ConfigStore.CatalogItem(name: $0.0, pattern: ConfigStore.expand($0.1), category: $0.2) }

    static let optimize: [ConfigStore.CatalogItem] = [
        ("Finder Cache Refresh", "cache_refresh", "Refresh QuickLook thumbnails & icon services cache"),
        ("App State Cleanup", "saved_state_cleanup", "Remove old saved application states (30+ days)"),
        ("Broken Config Repair", "fix_broken_configs", "Fix corrupted preferences files"),
        ("Network Cache Refresh", "network_optimization", "Refresh DNS cache"),
        ("Database Optimization", "sqlite_vacuum", "Compress SQLite databases for Mail, Safari & Messages"),
        ("Prevent Finder .DS_Store", "prevent_network_dsstore", "Stop writing .DS_Store on network and USB volumes"),
        ("Legacy Overrides", "legacy_overrides_audit", "Remove hidden overrides left by old tweak tools"),
        ("Network Stack Refresh", "network_stack_optimize", "Flush routing table and ARP cache"),
        ("Permission Repair", "disk_permissions_repair", "Fix user directory permission issues"),
        ("Spotlight Optimization", "spotlight_index_optimize", "Rebuild index if search is slow"),
        ("Spotlight Orphan Rules", "spotlight_orphan_rules_cleanup", "Remove rules for uninstalled apps"),
        ("Periodic Maintenance", "periodic_maintenance", "Run macOS maintenance scripts if stale"),
        ("Shared File Lists", "shared_file_list_repair", "Repair Finder favorites and recent documents"),
        ("Disk Health", "disk_verify", "Verify filesystem integrity"),
        ("Login Items Audit", "login_items_audit", "Audit login items for broken entries"),
        ("Quarantine Database Cleanup", "quarantine_cleanup", "Clear Gatekeeper download tracking history"),
        ("Launch Agents Cleanup", "launch_agents_cleanup", "Remove broken launch agents"),
    ].map { ConfigStore.CatalogItem(name: $0.0, pattern: $0.1, category: "optimize_task", detail: $0.2) }

    static let defaults: [String] = [
        "$HOME/Library/Caches/ms-playwright*", "$HOME/.gradle/caches/*", "$HOME/.gradle/daemon/*",
        "$HOME/.ollama/models/*", "$HOME/Library/Caches/JetBrains*", "$HOME/Library/Application Support/JetBrains*",
        "$HOME/Library/Caches/com.apple.finder", "$HOME/Library/Mobile Documents*", "FINDER_METADATA",
    ].map(ConfigStore.expand)
}
