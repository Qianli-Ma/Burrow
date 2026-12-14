import AppKit

/// Development aid: `Burrow.app/Contents/MacOS/Burrow -selftest YES` exercises
/// every read-only integration with the installed `mo` and prints a summary.
/// Never runs anything that modifies the system.
enum SelfTest {
    static func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        Task { @MainActor in
            var failures = 0
            func check(_ name: String, _ body: () async throws -> String) async {
                do {
                    let detail = try await body()
                    print("PASS \(name): \(detail)")
                } catch {
                    failures += 1
                    print("FAIL \(name): \(error)")
                }
            }
            let override = Settings.shared.binaryOverride
            guard let bin = MoleCLI.locate(override: override) else {
                print("FAIL locate: mo not found"); exit(1)
            }
            print("binary: \(bin)")
            print("library root: \(MoleCLI.libraryRoot(forBinary: bin) ?? "nil")")

            await check("catalogs") {
                let c = ConfigStore.loadCatalogs(binary: bin)
                guard c.clean.count > 20, c.optimize.count > 10 else { throw BurrowError.decode("catalog too small") }
                return "clean=\(c.clean.count) optimize=\(c.optimize.count) defaults=\(c.defaults.count)"
            }
            await check("status --json") {
                let r = try await MoleCLI.capture(bin, ["status", "--json"] + Settings.shared.statusFlags)
                let s = try JSONDecoder().decode(StatusSnapshot.self, from: Data(r.stdout.utf8))
                return "health=\(s.health_score ?? -1) cpu=\(s.cpu?.usage ?? -1) disks=\(s.disks?.count ?? 0) procs=\(s.top_processes?.count ?? 0)"
            }
            await check("uninstall --list") {
                let r = try await MoleCLI.capture(bin, ["uninstall", "--list"])
                let start = r.stdout.firstIndex(of: "[") ?? r.stdout.startIndex
                let apps = try JSONDecoder().decode([InstalledApp].self, from: Data(r.stdout[start...].utf8))
                return "\(apps.count) apps, largest=\(apps.max { $0.sizeBytes < $1.sizeBytes }.map { "\($0.name) \($0.size ?? "")" } ?? "-")"
            }
            await check("analyze --json ~/Downloads") {
                let r = try await MoleCLI.capture(bin, ["analyze", "--json", NSHomeDirectory() + "/Downloads"])
                let start = r.stdout.firstIndex(of: "{") ?? r.stdout.startIndex
                let a = try JSONDecoder().decode(AnalyzeResult.self, from: Data(r.stdout[start...].utf8))
                return "entries=\(a.entries?.count ?? 0) large=\(a.large_files?.count ?? 0) total=\(ByteFormat.string(a.total_size ?? 0))"
            }
            await check("history --json") {
                let r = try await MoleCLI.capture(bin, ["history", "--json", "--limit", "20"])
                let start = r.stdout.firstIndex(of: "{") ?? r.stdout.startIndex
                let h = try JSONDecoder().decode(HistoryReport.self, from: Data(r.stdout[start...].utf8))
                return "sessions=\(h.sessions?.count ?? 0) deletions=\(h.deletions?.count ?? 0)"
            }
            await check("touchid status") {
                let r = try await MoleCLI.capture(bin, ["touchid", "status"])
                return r.stdout.strippingANSI.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).first ?? ""
            }
            for args in [["optimize", "--dry-run"], ["clean", "--dry-run"], ["purge", "--dry-run"], ["installer", "--dry-run"]] {
                await check(args.joined(separator: " ")) {
                    let r = try await MoleCLI.capture(bin, args)
                    let rep = Report.parse(r.stdout)
                    let items = rep.sections.reduce(0) { $0 + $1.items.count }
                    return "exit=\(r.status) sections=\(rep.sections.count) items=\(items) actionable=\(rep.actionableCount) summary=\(rep.summary.prefix(2).joined(separator: " / "))"
                }
            }
            await check("parser: purge flat output") {
                let rep = Report.parse("""
                → DRY RUN MODE, No project artifacts will be removed
                ✓ [DRY RUN] ~/Projects/webapp/node_modules, 5.2MB
                ✓ [DRY RUN] ~/Projects/rustapp/target, 3.1MB
                ======================================================================
                Dry run complete - no changes made
                Would free approximately: 8.4MB | Items: 2 | Free: 343.20GB
                ======================================================================
                """)
                guard rep.sections.first?.items.count == 2, rep.sections[0].items[0].detail == "5.2MB",
                      rep.summary.count == 2 else { throw BurrowError.decode("\(rep)") }
                return "ok"
            }
            await check("parser: clean siblings after skipped row") {
                let rep = Report.parse("""
                ➤ Developer tools
                  ◎ Codex daemon old releases · skipped (open-file check unavailable)
                  → Homebrew cache · 171 items, 1.17GB dry
                  → Homebrew cleanup · would free 7.5MB
                    ~/Library/Caches/Homebrew/bootsnap/abc · 7.5MB
                """)
                let items = rep.sections.first?.items ?? []
                guard items.count == 3, items[2].children.count == 1, items[1].bytes > 1e9 else { throw BurrowError.decode("\(items)") }
                return "ok"
            }
            if let app = try? await MoleCLI.capture(bin, ["uninstall", "--list"]),
               let first = (try? JSONDecoder().decode([InstalledApp].self,
                                                      from: Data(app.stdout[(app.stdout.firstIndex(of: "[") ?? app.stdout.startIndex)...].utf8)))?
                   .min(by: { $0.sizeBytes < $1.sizeBytes }) {
                await check("uninstall --dry-run \(first.uninstall_name) (preview only)") {
                    let r = try await MoleCLI.capture(bin, ["uninstall", "--dry-run", first.uninstall_name], input: "y\n\n\n")
                    let rep = Report.parse(r.stdout)
                    let files = rep.sections.first { $0.title == "Files to be removed" }
                    guard let files, !files.items.isEmpty else { throw BurrowError.decode(r.stdout.strippingANSI) }
                    return "sections=\(rep.sections.map(\.title)) files=\(files.items.map { "\($0.title)[\($0.children.count)]" }) summary=\(rep.summary.first ?? "")"
                }
            }
            await check("embedded terminal (pty) runs mo --version") {
                let done = AsyncStream<Int32?>.makeStream()
                let controller = TerminalController(job: TerminalJob(title: "t", args: ["--version"]) { code in
                    done.continuation.yield(code)
                })
                controller.start(binary: bin)
                var code: Int32?
                for await c in done.stream { code = c; break }
                let text = String(decoding: controller.view.getTerminal().getBufferAsData(), as: UTF8.self)
                guard code == 0, text.contains("Mole version") else { throw BurrowError.decode("exit=\(String(describing: code)) text=\(text.prefix(200))") }
                return "exit=0, saw '\(text.components(separatedBy: .newlines).first { $0.contains("Mole version") }?.trimmingCharacters(in: .whitespaces) ?? "")'"
            }
            await check("embedded terminal answers tty checks (mo touchid status)") {
                let done = AsyncStream<Int32?>.makeStream()
                let controller = TerminalController(job: TerminalJob(title: "t", args: ["touchid", "status"]) { code in
                    done.continuation.yield(code)
                })
                controller.start(binary: bin)
                var code: Int32?
                for await c in done.stream { code = c; break }
                let text = String(decoding: controller.view.getTerminal().getBufferAsData(), as: UTF8.self)
                guard text.contains("Touch ID") else { throw BurrowError.decode("exit=\(String(describing: code)) text=\(text.prefix(200))") }
                return "exit=\(code.map(String.init) ?? "nil")"
            }
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
    }
}
