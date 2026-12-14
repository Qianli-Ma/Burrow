import AppKit

/// Development aid: `open Burrow.app --args -snapshotDir /tmp/shots [-snapshotPanes clean,analyze]`
/// visits each pane and renders the main window to PNG, then quits. Uses the
/// app's own view hierarchy, so it needs no Screen Recording permission.
enum Snapshotter {
    static func run(into dir: String) {
        let names = UserDefaults.standard.string(forKey: "snapshotPanes")?.split(separator: ",").map(String.init)
        let panes = names?.compactMap(Pane.init(rawValue:)) ?? Pane.allCases
        let delay = UserDefaults.standard.double(forKey: "snapshotDelay").nonZero ?? 7
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        step(panes[...], dir: dir, delay: delay)
    }

    private static func step(_ panes: ArraySlice<Pane>, dir: String, delay: Double) {
        guard let pane = panes.first else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
            return
        }
        AppModel.shared.selection = pane
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
               let view = window.contentView?.superview ?? window.contentView {
                window.displayIfNeeded()
                let scale = window.backingScaleFactor
                let size = view.bounds.size
                if let layer = view.layer,
                   let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                       bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.scaleBy(x: scale, y: scale)
                    if !view.isFlipped {
                        // CALayer.render draws in layer coordinates; match AppKit's origin.
                    }
                    layer.render(in: ctx)
                    if let image = ctx.makeImage() {
                        let rep = NSBitmapImageRep(cgImage: image)
                        try? rep.representation(using: .png, properties: [:])?
                            .write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(pane.rawValue).png"))
                    }
                }
            }
            step(panes.dropFirst(), dir: dir, delay: delay)
        }
    }
}

private extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}
