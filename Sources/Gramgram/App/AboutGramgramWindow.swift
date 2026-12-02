import AppKit
import SwiftUI

/// Dedicated native AppKit controller presenting the custom Gaussian-blur + Liquid Glass
/// `About Gramgram` window from `Gramgram > About Gramgram` on the macOS menu bar.
@MainActor
public final class AboutGramgramWindowController: NSObject {
    public static let shared = AboutGramgramWindowController()

    private var window: NSWindow?

    private override init() {
        super.init()
    }

    public func showWindow() {
        NSApp.activate(ignoringOtherApps: true)

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let contentRect = NSRect(x: 0, y: 0, width: 528, height: 272)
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

        let hosting = NSHostingView(rootView: AboutGramgramView())
        hosting.frame = contentRect
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        self.window = panel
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
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.state = .active
    }
}

/// Translucent Gaussian-blur + macOS 26 Tahoe Liquid Glass `About Gramgram` panel.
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
            // 1. Deep real-time behind-window Gaussian blur (`NSVisualEffectView`)
            if reduceTransparency {
                Rectangle()
                    .fill(GramgramPalette.windowBackground)
            } else {
                BehindWindowGaussianBlurView(
                    material: colorScheme == .dark ? .hudWindow : .popover
                )

                // Subtle dark/light optical veil + ambient sapphire bloom matching our new Liquid Glass icon
                Rectangle()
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

            // 2. Main 2-column horizontal composition (`1:1` Moc proportions + Liquid Glass)
            HStack(alignment: .center, spacing: 26) {
                // Left Hero Liquid Glass App Icon (`156 × 156pt`)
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

                // Right Column: Title, Version, Description & Action Pills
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

                    // Bottom Liquid Glass Buttons (`Acknowledgments` + `TDLib Core`)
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
