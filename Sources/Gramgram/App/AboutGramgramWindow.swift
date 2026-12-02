import AppKit
import SwiftUI

/// Dedicated native AppKit controller presenting the custom Gaussian-blur + Liquid Glass
/// `About Gramgram` window from `Gramgram > About Gramgram` on the macOS menu bar,
/// AND rendering the guaranteed Retina Apple-Red unread badge onto `NSDockTile`!
@MainActor
public final class AboutGramgramWindowController: NSObject {
    public static let shared = AboutGramgramWindowController()

    private var window: NSWindow?

    private override init() {
        super.init()
    }

    /// Focuses the single existing `Gramgram` workspace window (deminiaturizing if needed)
    /// without EVER spawning a duplicate window!
    public static func focusExistingMainWorkspaceWindow(openWindowFallback: (() -> Void)? = nil) {
        NSApp.activate(ignoringOtherApps: true)
        if let mainWin = NSApp.windows.first(where: { win in
            win.className.contains("AppKitWindow")
                && win.title != "About Gramgram"
                && win.frame.width >= 560
        }) {
            if mainWin.isMiniaturized {
                mainWin.deminiaturize(nil)
            }
            mainWin.makeKeyAndOrderFront(nil)
            return
        }
        openWindowFallback?()
    }

    public func showWindow() {
        NSApp.activate(ignoringOtherApps: true)

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let contentRect = NSRect(x: 0, y: 0, width: 528, height: 272)
        // Borderless + custom traffic lights OR titled fullSizeContentView with masked 16pt continuous layer corners
        // so ALL FOUR CORNERS (top-left, top-right, bottom-left, bottom-right) are 100% smoothly rounded!
        let panel = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "About Gramgram"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.standardWindowButton(.zoomButton)?.isEnabled = false

        let container = RoundedAboutContainerView(frame: contentRect)
        let hosting = NSHostingView(rootView: AboutGramgramView())
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        panel.contentView = container
        // Ensure `NSThemeFrame` clips bottom corners too
        panel.contentView?.superview?.wantsLayer = true
        panel.contentView?.superview?.layer?.cornerRadius = 16
        panel.contentView?.superview?.layer?.cornerCurve = .continuous
        panel.contentView?.superview?.layer?.masksToBounds = true

        panel.center()
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        self.window = panel
    }
}

/// Clips all 4 corners (including bottom-left and bottom-right) of the `NSVisualEffectView` + SwiftUI host
/// to a continuous `16pt` Apple window squircle with a crisp `0.8pt` specular rim.
private final class RoundedAboutContainerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.75
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }
}

// MARK: - Guaranteed Native Apple-HIG Retina Red Dock Tile Badge (`NSDockTile.contentView`)

/// Renders the live Dock icon + bright Apple System Red (`#FF3B30`) unread count capsule directly onto `NSDockTile.contentView`.
/// Bypasses macOS `usernoted` suppression of `badgeLabel` on ad-hoc signed SwiftPM bundles so the red unread badge
/// is 100% guaranteed to appear in the Dock at launch and on every live TDLib message update!
@MainActor
public enum MacDockBadgeRenderer {
    private static var cachedLightIcon: NSImage?
    private static var cachedDarkIcon: NSImage?
    private static var lastRenderedLabel: String? = "__uninitialized__"

    private static func loadBaseDockIcon() -> NSImage? {
        if cachedLightIcon == nil {
            if let url = Bundle.main.url(forResource: "gramgram-icon", withExtension: "png"),
               let img = NSImage(contentsOf: url)
            {
                cachedLightIcon = img
            } else if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                      let img = NSImage(contentsOf: icnsURL)
            {
                cachedLightIcon = img
            }
        }
        return cachedLightIcon ?? NSApp?.applicationIconImage
    }

    public static func applyUnreadCount(_ count: Int) {
        guard let app = NSApp else { return }
        let label: String? = if count <= 0 {
            nil
        } else if count < 10_000 {
            String(count)
        } else {
            GramgramStore.formatCompactCount(count)
        }

        // Also set standard `badgeLabel` for systems with Apple Developer notification entitlements
        app.dockTile.badgeLabel = label

        guard let label, !label.isEmpty else {
            if lastRenderedLabel != nil {
                lastRenderedLabel = nil
                app.dockTile.contentView = nil
                app.dockTile.display()
            }
            return
        }

        if lastRenderedLabel == label && app.dockTile.contentView != nil {
            return
        }
        lastRenderedLabel = label

        guard let baseIcon = loadBaseDockIcon() else {
            app.dockTile.display()
            return
        }

        let tileSize = app.dockTile.size.width > 16 ? app.dockTile.size : NSSize(width: 128, height: 128)
        let tileView = DockBadgedIconView(frame: NSRect(origin: .zero, size: tileSize), icon: baseIcon, badgeText: label)
        app.dockTile.contentView = tileView
        app.dockTile.display()
    }
}

private final class DockBadgedIconView: NSView {
    private let icon: NSImage
    private let badgeText: String

    init(frame frameRect: NSRect, icon: NSImage, badgeText: String) {
        self.icon = icon
        self.badgeText = badgeText
        super.init(frame: frameRect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let b = bounds
        guard b.width > 8, b.height > 8 else { return }

        // 1. Draw standard macOS Dock icon footprint (`~82.5%` centered inside the `128×128` Dock tile, exact Apple HIG!)
        let iconMargin = b.width * 0.088
        let iconRect = b.insetBy(dx: iconMargin, dy: iconMargin)
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1.0)

        // 2. Draw authentic Apple HIG System Red (`#FF3B30` -> `#E02019`) capsule badge at top-right of the Dock tile!
        let badgeHeight = round(b.height * 0.265)
        let fontSize = round(badgeHeight * 0.62)
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let nsStr = badgeText as NSString
        let textSize = nsStr.size(withAttributes: attrs)
        let horizontalPad = round(badgeHeight * 0.36)
        let badgeWidth = max(badgeHeight, ceil(textSize.width) + horizontalPad * 2)

        let badgeX = min(b.maxX - badgeWidth - b.width * 0.02, iconRect.maxX - badgeWidth * 0.62 + badgeWidth * 0.36)
        let badgeY = min(b.maxY - badgeHeight - b.height * 0.02, iconRect.maxY - badgeHeight * 0.64)
        let badgeRect = NSRect(x: badgeX, y: badgeY, width: badgeWidth, height: badgeHeight)
        let radius = badgeHeight * 0.5

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.36)
        shadow.shadowBlurRadius = b.width * 0.035
        shadow.shadowOffset = NSSize(width: 0, height: -b.height * 0.016)
        shadow.set()

        let pillPath = NSBezierPath(roundedRect: badgeRect, xRadius: radius, yRadius: radius)
        let redTop = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.22, alpha: 1.0)
        let redBottom = NSColor(srgbRed: 0.91, green: 0.13, blue: 0.10, alpha: 1.0)
        if let grad = NSGradient(starting: redTop, ending: redBottom) {
            grad.draw(in: pillPath, angle: -90)
        } else {
            redTop.setFill()
            pillPath.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        // Crisp subtle top inner highlight on the red capsule
        let rimPath = NSBezierPath(roundedRect: badgeRect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        NSColor.white.withAlphaComponent(0.22).setStroke()
        rimPath.lineWidth = 0.8
        rimPath.stroke()

        let textOrigin = NSPoint(
            x: badgeRect.midX - textSize.width * 0.5,
            y: badgeRect.midY - textSize.height * 0.5 + 0.5
        )
        nsStr.draw(at: textOrigin, withAttributes: attrs)
    }
}

/// Behind-window AppKit `NSVisualEffectView` delivering authentic macOS Gaussian desktop/chat blur
/// directly underneath the Liquid Glass About surface.
private struct BehindWindowGaussianBlurView: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = material
        view.state = .active
        view.isEmphasized = true
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.state = .active
    }
}

/// Translucent Gaussian-blur + macOS 26 Tahoe Liquid Glass `About Gramgram` panel with all 4 corners smoothly rounded.
public struct AboutGramgramView: View {
    @State private var isAcknowledgmentsPresented = false
    @State private var didCopyBuildInfo = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var versionLine: String {
        let shortVer = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let buildNum = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(shortVer) (\(buildNum)) · TDLib 1.8.71 Universal"
    }

    private var heroIconImage: NSImage? {
        if let url = Bundle.main.url(forResource: "gramgram-icon", withExtension: "png"),
           let img = NSImage(contentsOf: url)
        {
            return img
        }
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: icnsURL)
        {
            return img
        }
        return NSApp.applicationIconImage
    }

    public var body: some View {
        ZStack {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(GramgramPalette.windowBackground)
            } else {
                BehindWindowGaussianBlurView(
                    material: colorScheme == .dark ? .hudWindow : .popover
                )

                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color(red: 0.06, green: 0.07, blue: 0.10).opacity(0.42)
                            : Color.white.opacity(0.26)
                    )

                RadialGradient(
                    colors: [
                        Color(red: 0.17, green: 0.32, blue: 0.98).opacity(colorScheme == .dark ? 0.30 : 0.16),
                        Color(red: 0.12, green: 0.22, blue: 0.78).opacity(colorScheme == .dark ? 0.12 : 0.05),
                        Color.clear
                    ],
                    center: UnitPoint(x: 0.50, y: 0.88),
                    startRadius: 12,
                    endRadius: 250
                )
                .allowsHitTesting(false)
            }

            HStack(alignment: .center, spacing: 26) {
                Group {
                    if let img = heroIconImage {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .scaledToFit()
                    } else {
                        RoundedRectangle(cornerRadius: 36, style: .continuous)
                            .fill(GramgramPalette.iMessageBlue.gradient)
                    }
                }
                .frame(width: 156, height: 156)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.38 : 0.18),
                    radius: 18,
                    x: 0,
                    y: 10
                )

                VStack(alignment: .leading, spacing: 0) {
                    Text("Gramgram")
                        .font(.system(size: 33, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(GramgramPalette.primaryLabel)

                    Text(versionLine)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(GramgramPalette.secondaryLabel)
                        .padding(.top, 3)
                        .onTapGesture {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("Gramgram \(versionLine)", forType: .string)
                            withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                didCopyBuildInfo = true
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                withAnimation(GramgramMotion.resolved(GramgramMotion.hover, reduceMotion: reduceMotion)) {
                                    didCopyBuildInfo = false
                                }
                            }
                        }
                        .help("Click to copy version info")

                    Text(
                        didCopyBuildInfo
                            ? "Copied version & build diagnostics to clipboard."
                            : "A native macOS Liquid Glass client for Telegram, built with Swift 6 and TDLib for high-volume communities and personal messaging."
                    )
                    .font(.system(size: 12.5, weight: .regular))
                    .lineSpacing(2.5)
                    .foregroundStyle(GramgramPalette.primaryLabel.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)

                    Spacer(minLength: 16)

                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                isAcknowledgmentsPresented.toggle()
                            } label: {
                                Text("Acknowledgments")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .padding(.horizontal, 14)
                                    .frame(height: 26)
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .adaptiveFunctionalGlass(
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: false
                            )
                            .popover(isPresented: $isAcknowledgmentsPresented, arrowEdge: .bottom) {
                                acknowledgmentsPopoverContent
                            }

                            Button {
                                if let url = URL(string: "https://core.telegram.org/tdlib") {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Text("TDLib Engine")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 26)
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .adaptiveFunctionalGlass(
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: false
                            )
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 4)
            }
            .padding(.leading, 28)
            .padding(.trailing, 28)
            .padding(.top, 34)
            .padding(.bottom, 22)
        }
        .frame(width: 528, height: 272)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .ignoresSafeArea()
    }

    private var acknowledgmentsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Open-Source Acknowledgments")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(GramgramPalette.primaryLabel)

            acknowledgmentRow(
                name: "TDLib 1.8.71",
                license: "Boost Software License 1.0",
                role: "Official cross-platform MTProto 2.0 client engine."
            )
            Divider().opacity(0.35)
            acknowledgmentRow(
                name: "Telegram Desktop",
                license: "GPLv3 w/ OpenSSL Exception",
                role: "Reference desktop messaging architecture & layouts."
            )
            Divider().opacity(0.35)
            acknowledgmentRow(
                name: "lottie-ios",
                license: "Apache License 2.0",
                role: "Hardware-accelerated vector TGS sticker rendering."
            )
        }
        .padding(14)
        .frame(width: 312)
    }

    private func acknowledgmentRow(name: String, license: String, role: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)
                Spacer()
                Text(license)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
            Text(role)
                .font(.system(size: 11))
                .foregroundStyle(GramgramPalette.secondaryLabel)
        }
    }
}
