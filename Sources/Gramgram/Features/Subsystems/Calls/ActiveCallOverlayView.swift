import AppKit
import SwiftUI

/// Genuine behind-window macOS `NSVisualEffectView` clipped to continuous `28pt` corners so the floating
/// call pill blurs live desktop wallpaper behind the window without any WindowServer black shadow border.
private struct CallPillBehindWindowBlurView: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
        nsView.layer?.masksToBounds = true
    }
}

/// AppKit drag handle placed strictly behind the top caller/waveform header row inside the floating `NSPanel`
/// so dragging the top half moves the window via `performDrag(with:)` while the 5 bottom buttons receive instant first-mouse clicks.
private struct CallHeaderWindowDragRegion: NSViewRepresentable {
    final class DragNSView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
            true
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragNSView {
        DragNSView()
    }


}
