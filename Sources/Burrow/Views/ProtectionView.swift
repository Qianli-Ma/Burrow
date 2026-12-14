import SwiftUI

/// Native editors for Mole's protection rules: the clean whitelist, the
/// optimize whitelist and purge scan paths.
struct ProtectionView: View {
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(icon: "lock.shield", title: "Protection & Scan Paths",
                       blurb: "Choose what Mole must never touch. These are the same files `mo clean --whitelist`, `mo optimize --whitelist` and `mo purge --paths` edit.",
                       tint: .green) {
                Picker("", selection: $tab) {
                    Text("Clean").tag(0)
                    Text("Optimize").tag(1)
                    Text("Purge paths").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            Divider()
            switch tab {
            case 0: CleanWhitelistEditor()
            case 1: OptimizeWhitelistEditor()
            default:
                PathListEditor(title: "Purge scan paths",
                               footnote: "Saved to ~/.config/mole/purge_paths. When custom paths exist, Mole scans only those. Remove them all to go back to the defaults.",
                               load: { ConfigStore.readPatterns(ConfigStore.purgePaths) ?? [] },
                               save: ConfigStore.writePurgePaths,
                               display: { $0 })
            }
        }
    }
}

private struct CleanWhitelistEditor: View {
    @Environment(AppModel.self) private var app
    @State private var protected = Set<String>()
    @State private var custom: [String] = []
    @State private var usingDefaults = true
    @State private var dirty = false
    @State private var error: String?
    @State private var search = ""
    @State private var confirmReset = false
    @State private var newCustom = ""

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    TextField("Search caches", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                    Spacer()
                    Text("\(protected.count) of \(app.catalogs.clean.count) protected").font(.callout).foregroundStyle(.secondary)
                }
                .padding(12)
                List {
                    ForEach(grouped, id: \.0) { category, items in
                        Section(ConfigStore.categoryNames[category] ?? category.capitalized) {
                            ForEach(items) { item in
                                Toggle(isOn: binding(item.pattern)) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                        Text(item.pattern == ConfigStore.finderMetadataSentinel ? ".DS_Store and Finder metadata files"
                                             : ConfigStore.abbreviate(item.pattern))
                                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
            }
            .frame(minWidth: 420)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Custom protected paths").font(.headline)
                    Spacer()
                }
                List {
                    ForEach(custom, id: \.self) { p in
                        HStack {
                            Text(ConfigStore.abbreviate(p)).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button { custom.removeAll { $0 == p }; dirty = true } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                HStack {
                    TextField("~/path or glob/*", text: $newCustom).textFieldStyle(.roundedBorder).onSubmit(addCustom)
                    Button(action: addCustom) { Image(systemName: "plus") }.disabled(newCustom.isEmpty)
                    Button(action: browse) { Image(systemName: "folder.badge.plus") }
                }
                Text(usingDefaults
                     ? "No whitelist file yet: Mole is using its built-in defaults (shown checked). Saving creates ~/.config/mole/whitelist, which replaces the optional defaults. Built-in safety protections always apply."
                     : "Saved in ~/.config/mole/whitelist. Saved selections replace Mole's optional defaults; built-in safety protections always apply.")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1...6)
                if !app.catalogFromCLI {
                    Label("Showing Burrow's bundled list; couldn't read the catalog from your installed Mole.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
                Spacer()
                HStack {
                    Button("Reset to defaults…") { confirmReset = true }.disabled(usingDefaults)
                    Button("Open file") { Finder.open(ConfigStore.cleanWhitelist.path) }
                        .disabled(usingDefaults)
                    Spacer()
                    Button("Revert", action: load).disabled(!dirty)
                    Button("Save", action: save).buttonStyle(.borderedProminent).disabled(!dirty)
                }
            }
            .padding(14)
            .frame(minWidth: 320, idealWidth: 360)
        }
        .onAppear(perform: load)
        .onChange(of: app.catalogs.clean.count) { load() }
        .confirmationDialog("Reset clean whitelist to Mole's defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) {
                try? FileManager.default.trashItem(at: ConfigStore.cleanWhitelist, resultingItemURL: nil)
                load()
            }
        } message: { Text("Your whitelist file is moved to the Trash.") }
    }

    private var grouped: [(String, [ConfigStore.CatalogItem])] {
        let items = app.catalogs.clean.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.pattern.localizedCaseInsensitiveContains(search)
        }
        let order = ["system_cache", "browser_cache", "ide_cache", "compiler_cache", "package_manager", "ai_ml_cache", "container_cache", "network_tools"]
        return Dictionary(grouping: items, by: \.category)
            .sorted { (order.firstIndex(of: $0.key) ?? 99, $0.key) < (order.firstIndex(of: $1.key) ?? 99, $1.key) }
    }

    private func binding(_ pattern: String) -> Binding<Bool> {
        Binding(get: { protected.contains(pattern) },
                set: { on in
                    if on { protected.insert(pattern) } else { protected.remove(pattern) }
                    dirty = true
                })
    }

    private func load() {
        let filePatterns = ConfigStore.readPatterns(ConfigStore.cleanWhitelist)
        usingDefaults = filePatterns == nil
        let current = (filePatterns ?? app.catalogs.defaults).map(ConfigStore.expand)
        let catalog = Set(app.catalogs.clean.map(\.pattern))
        // Mole migrated the narrower Gradle build-cache rule to the whole cache root.
        let gradleRoot = NSHomeDirectory() + "/.gradle/caches/*"
        let normalized = current.map { $0.hasPrefix(NSHomeDirectory() + "/.gradle/caches/build-cache-") ? gradleRoot : $0 }
        protected = Set(normalized.filter { catalog.contains($0) })
        custom = normalized.filter { !catalog.contains($0) }
        dirty = false
        error = nil
    }

    private func addCustom() {
        let p = ConfigStore.expand(newCustom.trimmingCharacters(in: .whitespaces))
        guard !p.isEmpty, !custom.contains(p) else { return }
        custom.append(p)
        newCustom = ""
        dirty = true
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for u in panel.urls where !custom.contains(u.path) { custom.append(u.path) }
            dirty = true
        }
    }

    private func save() {
        do {
            let ordered = app.catalogs.clean.map(\.pattern).filter { protected.contains($0) }
            try ConfigStore.writeCleanWhitelist(ordered + custom)
            load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct OptimizeWhitelistEditor: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HSplitView {
            OptimizeTaskToggles()
                .frame(minWidth: 380)
            PathListEditor(title: "Path exclusions",
                           footnote: "Path patterns optimize should leave alone, e.g. a long-lived disk image at /Volumes/mail that shouldn't be offered for detaching. Stored with the task list in ~/.config/mole/whitelist_optimize.",
                           load: { customOptimizePatterns() },
                           save: { paths in
                               let tasks = (ConfigStore.readPatterns(ConfigStore.optimizeWhitelist) ?? []).filter(isTask)
                               try ConfigStore.writeOptimizeWhitelist(tasks + paths)
                           },
                           display: { $0 },
                           allowPatterns: true)
                .frame(minWidth: 300)
        }
    }

    private func isTask(_ p: String) -> Bool { app.catalogs.optimize.contains { $0.pattern == p } }
    private func customOptimizePatterns() -> [String] {
        (ConfigStore.readPatterns(ConfigStore.optimizeWhitelist) ?? []).filter { !isTask($0) }
    }
}

private struct OptimizeTaskToggles: View {
    @Environment(AppModel.self) private var app
    @State private var skipped = Set<String>()
    @State private var dirty = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Tasks to run").font(.headline)
                Spacer()
                if dirty {
                    Button("Revert", action: load)
                    Button("Save", action: save).buttonStyle(.borderedProminent)
                }
            }
            .padding(12)
            List(app.catalogs.optimize) { item in
                Toggle(isOn: Binding(get: { !skipped.contains(item.pattern) },
                                     set: { if $0 { skipped.remove(item.pattern) } else { skipped.insert(item.pattern) }; dirty = true })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name)
                        Text(item.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        skipped = Set(ConfigStore.readPatterns(ConfigStore.optimizeWhitelist) ?? [])
        dirty = false
    }

    private func save() {
        let all = ConfigStore.readPatterns(ConfigStore.optimizeWhitelist) ?? []
        let known = Set(app.catalogs.optimize.map(\.pattern))
        let paths = all.filter { !known.contains($0) }
        let tasks = app.catalogs.optimize.map(\.pattern).filter { skipped.contains($0) }
        try? ConfigStore.writeOptimizeWhitelist(tasks + paths)
        dirty = false
    }
}
