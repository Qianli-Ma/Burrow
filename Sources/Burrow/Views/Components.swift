import AppKit
import SwiftUI

/// Large header at the top of each pane: icon, title, blurb and actions.
struct PaneHeader<Actions: View>: View {
    var icon: String
    var title: String
    var blurb: String
    var tint: Color = .accentColor
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.weight(.semibold))
                // No vertical fixedSize: squeezed by the actions, it would report a huge
                // height and stretch the whole window past the screen.
                Text(blurb).font(.callout).foregroundStyle(.secondary).lineLimit(1...3)
            }
            .layoutPriority(1)
            Spacer(minLength: 12)
            HStack(spacing: 8) { actions() }.fixedSize()
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
    }
}

struct Card<Content: View>: View {
    var title: String?
    var icon: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Label {
                    Text(title).font(.headline)
                } icon: {
                    if let icon { Image(systemName: icon).foregroundStyle(.secondary) }
                }
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.5)))
    }
}

/// Horizontal usage bar with label and value.
struct Meter: View {
    var label: String
    var fraction: Double
    var value: String
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 54, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill((tint ?? Meter.color(for: fraction)).gradient)
                        .frame(width: max(3, geo.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 7)
            Text(value).font(.caption.monospacedDigit()).frame(minWidth: 70, alignment: .trailing)
        }
    }

    static func color(for f: Double) -> Color {
        f > 0.85 ? .red : f > 0.65 ? .orange : .green
    }
}

/// Tiny line chart for network history.
struct Sparkline: View {
    var values: [Double]
    var tint: Color = .accentColor

    var body: some View {
        GeometryReader { geo in
            let maxV = max(values.max() ?? 0, 0.0001)
            let pts = values.enumerated().map { i, v in
                CGPoint(x: values.count < 2 ? 0 : geo.size.width * CGFloat(i) / CGFloat(values.count - 1),
                        y: geo.size.height * (1 - CGFloat(v / maxV)))
            }
            ZStack {
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: CGPoint(x: f.x, y: geo.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: pts.last!.x, y: geo.size.height))
                }
                .fill(tint.opacity(0.15))
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
    }
}

struct EmptyState: View {
    var icon: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40, weight: .light)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Collapsible raw log of what Mole printed.
struct RawOutput: View {
    var text: String
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            ScrollView {
                Text(text.strippingANSI)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(maxHeight: 260)
            .background(.background, in: RoundedRectangle(cornerRadius: 6))
        } label: {
            Text("Raw output").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Shared "Dry run / Run" toolbar used by the report-style panes.
struct RunControls: View {
    var scanning: Bool
    var scanLabel = "Preview"
    var runLabel: String
    var runIcon = "play.fill"
    var onScan: () -> Void
    var onRun: () -> Void
    var onCancel: () -> Void

    var body: some View {
        if scanning {
            ProgressView().controlSize(.small)
            Button("Cancel", action: onCancel)
        } else {
            Button(action: onScan) { Label(scanLabel, systemImage: "eye") }
                .help("Run with --dry-run: nothing is changed")
        }
        Button(action: onRun) { Label(runLabel, systemImage: runIcon) }
            .buttonStyle(.borderedProminent)
            .disabled(scanning)
    }
}

/// Renders a parsed Report as grouped sections.
struct ReportView: View {
    var report: Report
    var hideEmptySections = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(report.sections.filter { !hideEmptySections || !$0.isEmpty }) { section in
                Card {
                    HStack {
                        Text(section.title).font(.headline)
                        Spacer()
                        if section.totalBytes > 0 {
                            Text(ByteFormat.string(section.totalBytes))
                                .font(.callout.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(section.items) { item in
                        ReportRow(item: item)
                    }
                }
            }
            let empty = report.sections.filter(\.isEmpty)
            if hideEmptySections && !empty.isEmpty {
                Text("Nothing to do in: " + empty.map(\.title).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ReportRow: View {
    var item: Report.Item
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 16)
                Text(item.title)
                if !item.children.isEmpty {
                    Button { open.toggle() } label: {
                        Image(systemName: open ? "chevron.down" : "chevron.right").font(.caption)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Spacer()
                Text(item.detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
            }
            if open {
                ForEach(item.children, id: \.self) { c in
                    Text(c).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        .padding(.leading, 24)
                }
            }
        }
    }

    private var icon: String {
        switch item.kind {
        case .action: "arrow.right.circle.fill"
        case .ok: "checkmark.circle"
        case .skipped: "minus.circle"
        case .warning: "exclamationmark.triangle.fill"
        case .info, .detail: "info.circle"
        }
    }

    private var color: Color {
        switch item.kind {
        case .action: .accentColor
        case .ok: .green
        case .skipped: .secondary
        case .warning: .orange
        case .info, .detail: .secondary
        }
    }
}

struct SummaryBanner: View {
    var lines: [String]
    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(lines.first ?? "").font(.headline)
                ForEach(lines.dropFirst(), id: \.self) { l in
                    Text(l).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

enum Finder {
    static func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
    static func open(_ path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}
