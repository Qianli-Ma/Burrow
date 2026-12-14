import Foundation

/// Locates the `mo` executable and runs it, either captured (non-interactive,
/// stdin closed) or streamed line by line.
enum MoleCLI {
    static let extraPaths: [String] = {
        let home = NSHomeDirectory()
        return [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.local/bin",
            "\(home)/.nix-profile/bin",
            "/run/current-system/sw/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
    }()

    /// Resolve the `mo` binary: explicit override first, then well-known install
    /// locations, then the user's login shell PATH.
    static func locate(override: String?) -> String? {
        let fm = FileManager.default
        if let override, !override.isEmpty {
            let expanded = (override as NSString).expandingTildeInPath
            return fm.isExecutableFile(atPath: expanded) ? expanded : nil
        }
        for dir in extraPaths.prefix(5) {
            for name in ["mo", "mole"] {
                let path = "\(dir)/\(name)"
                if fm.isExecutableFile(atPath: path) { return path }
            }
        }
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        if let out = try? runSync(shell, ["-lc", "command -v mo || command -v mole"]),
           let line = out.split(separator: "\n").last.map(String.init),
           line.hasPrefix("/"), fm.isExecutableFile(atPath: line) {
            return line
        }
        return nil
    }

    /// The directory holding Mole's `lib/` folder, used to read the live
    /// whitelist and optimize catalogs from the installed version.
    static func libraryRoot(forBinary binary: String) -> String? {
        let fm = FileManager.default
        let resolved = URL(fileURLWithPath: binary).resolvingSymlinksInPath()
        let dir = resolved.deletingLastPathComponent()
        var candidates = [dir.path, dir.appendingPathComponent("../libexec").standardized.path]
        if let text = try? String(contentsOf: resolved, encoding: .utf8) {
            // install.sh pins SCRIPT_DIR to an absolute path with sed.
            for line in text.split(separator: "\n") where line.contains("SCRIPT_DIR=\"/") {
                if let start = line.range(of: "SCRIPT_DIR=\"")?.upperBound,
                   let end = line[start...].firstIndex(of: "\"") {
                    candidates.append(String(line[start..<end]))
                }
            }
        }
        return candidates.first { fm.fileExists(atPath: "\($0)/lib/manage/whitelist.sh") }
    }

    static func environment(debug: Bool = false, terminal: Bool = false) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let current = env["PATH"]?.split(separator: ":").map(String.init) ?? []
        var path = current
        for p in extraPaths where !path.contains(p) { path.append(p) }
        env["PATH"] = path.joined(separator: ":")
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        if terminal {
            env["TERM"] = "xterm-256color"
            env["COLORTERM"] = "truecolor"
        } else {
            env["TERM"] = "dumb"
            env["NO_COLOR"] = "1"
        }
        if Settings.shared.disableOperationLog { env["MO_NO_OPLOG"] = "1" } else { env.removeValue(forKey: "MO_NO_OPLOG") }
        if debug || Settings.shared.debugMode { env["MO_DEBUG"] = "1" }
        if let launcher = Settings.shared.launcherApp, !launcher.isEmpty { env["MO_LAUNCHER_APP"] = launcher }
        return env
    }

    @discardableResult
    static func runSync(_ exe: String, _ args: [String], env: [String: String]? = nil) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.environment = env ?? environment()
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    struct Result {
        var stdout: String
        var stderr: String
        var status: Int32
        var cancelled = false
    }

    /// Runs a process to completion off the main thread. Cancelling the
    /// surrounding Task terminates the child.
    static func capture(_ exe: String, _ args: [String], env: [String: String]? = nil, input: String? = nil,
                        onLine: (@Sendable (String) -> Void)? = nil) async throws -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.environment = env ?? environment()
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        let inPipe: Pipe? = input == nil ? nil : Pipe()
        p.standardInput = inPipe ?? FileHandle.nullDevice

        let box = OutputBox(onLine: onLine)
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { box.appendOut(d) }
        }
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil } else { box.appendErr(d) }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Result, Error>) in
                p.terminationHandler = { proc in
                    // Drain anything left in the pipes after exit.
                    out.fileHandleForReading.readabilityHandler = nil
                    err.fileHandleForReading.readabilityHandler = nil
                    box.appendOut(out.fileHandleForReading.readDataToEndOfFile())
                    box.appendErr(err.fileHandleForReading.readDataToEndOfFile())
                    box.flush()
                    cont.resume(returning: Result(stdout: box.stdout, stderr: box.stderr,
                                                  status: proc.terminationStatus,
                                                  cancelled: proc.terminationReason == .uncaughtSignal))
                }
                do {
                    try p.run()
                    if let inPipe, let input {
                        inPipe.fileHandleForWriting.write(Data(input.utf8))
                        try? inPipe.fileHandleForWriting.close()
                    }
                } catch { cont.resume(throwing: error) }
            }
        } onCancel: {
            if p.isRunning { p.terminate() }
        }
    }
}

/// Thread-safe accumulator for process output with optional per-line callback.
private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()
    private var pending = Data()
    private let onLine: (@Sendable (String) -> Void)?

    init(onLine: (@Sendable (String) -> Void)?) { self.onLine = onLine }

    func appendOut(_ d: Data) {
        guard !d.isEmpty else { return }
        lock.lock()
        out.append(d)
        var lines: [String] = []
        if onLine != nil {
            pending.append(d)
            while let idx = pending.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                let lineData = pending[pending.startIndex..<idx]
                pending.removeSubrange(pending.startIndex...idx)
                lines.append(String(decoding: lineData, as: UTF8.self))
            }
        }
        lock.unlock()
        for l in lines { onLine?(l) }
    }

    func appendErr(_ d: Data) {
        guard !d.isEmpty else { return }
        lock.lock(); err.append(d); lock.unlock()
    }

    func flush() {
        lock.lock()
        let rest = pending
        pending = Data()
        lock.unlock()
        if !rest.isEmpty { onLine?(String(decoding: rest, as: UTF8.self)) }
    }

    var stdout: String { lock.lock(); defer { lock.unlock() }; return String(decoding: out, as: UTF8.self) }
    var stderr: String { lock.lock(); defer { lock.unlock() }; return String(decoding: err, as: UTF8.self) }
}

extension String {
    /// Removes ANSI escape sequences and carriage-return spinner frames.
    var strippingANSI: String {
        var s = replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\u{1B}\\][^\u{07}]*\u{07}", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\u{1B}[()][A-Z0-9]", with: "", options: .regularExpression)
        return s
    }
}
