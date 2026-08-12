import AppKit
import AVKit
import SwiftUI

/// Full-resolution zoomable media viewer and Lightbox window supporting photos, looping GIFs, and videos,
/// observing per-file `FileTransferSlot` directly and decoding full-resolution bitmaps off `@MainActor`.
public struct MediaLightboxWindowView: View {
    @Bindable public var controller: MediaLightboxController

    @State private var zoomScale: CGFloat = 1.0
    @State private var steadyZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var steadyPanOffset: CGSize = .zero
    @State private var rotationDegrees: Double = 0
    @State private var decodedFullPhoto: NSImage?
    @FocusState private var isViewerFocused: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    public init(controller: MediaLightboxController = .shared) {
        self.controller = controller
    }

    private var activeSlotURL: URL? {
        guard let item = controller.currentItem else { return nil }
        return item.localFileURL ?? controller.slot(for: item.fileID)?.localURL
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let item = controller.currentItem {
                stageContent(for: item, resolvedURL: activeSlotURL)
                    .id(item.id)
            } else {
                ContentUnavailableView(
                    "No Media Selected",
                    systemImage: "photo.on.rectangle.angled",
                    description: Text("Select a photo, animation, or video in chat to inspect it at full resolution.")
                )
                .foregroundStyle(.white)
            }

            VStack(spacing: 0) {
                topFloatingBar
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.top, GramgramSpacing.xl)

                Spacer()

                if controller.items.count > 1 {
                    albumNavigationRow
                        .padding(.horizontal, GramgramSpacing.lg)
                    Spacer()
                }

                if let feedback = controller.transientFeedbackMessage {
                    Text(feedback)
                        .font(GramgramTypography.controlLabel)
                        .foregroundStyle(.white)
                        .padding(.horizontal, GramgramSpacing.md)
                        .padding(.vertical, GramgramSpacing.xs)
                        .modifier(ClearMediaGlassCapsuleModifier(
                            reduceTransparency: reduceTransparency,
                            highContrast: contrast == .increased
                        ))
                        .padding(.bottom, GramgramSpacing.sm)
                        .transition(.opacity)
                }

                bottomFloatingToolbar
                    .padding(.horizontal, GramgramSpacing.lg)
                    .padding(.bottom, GramgramSpacing.lg)
            }
        }
        .focusable()
        .focused($isViewerFocused)
        .onAppear {
            isViewerFocused = true
        }
        .onDisappear {
            decodedFullPhoto = nil
        }
        .task(id: activeSlotURL) {
            if let url = activeSlotURL, controller.currentItem?.kind == .photo {
                decodedFullPhoto = await MinithumbnailImageDecoder.decodeAsync(at: url, maxPixelSize: 1600)
            } else {
                decodedFullPhoto = nil
            }
        }
        .onChange(of: controller.selectedItemID) { _, _ in
            decodedFullPhoto = nil
            resetTransform(animated: false)
        }
        .onKeyPress(.escape) {
            controller.dismiss()
            return .handled
        }
        .onKeyPress(.space) {
            controller.openQuickLook()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            guard controller.items.count > 1 else { return .ignored }
            controller.selectPrevious()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard controller.items.count > 1 else { return .ignored }
            controller.selectNext()
            return .handled
        }
    }

    // MARK: - Media Stage

    @ViewBuilder
    private func stageContent(for item: MediaLightboxItem, resolvedURL: URL?) -> some View {
        switch item.kind {
        case .photo:
            let fullImage = decodedFullPhoto ?? MinithumbnailImageDecoder.cachedImage(at: resolvedURL, maxPixelSize: 1600)
            if let fullImage {
                zoomableImageStage(image: fullImage, isBlurredPreview: false)
            } else if let previewImage = MinithumbnailImageDecoder.decode(data: item.minithumbnailData) {
                ZStack {
                    zoomableImageStage(image: previewImage, isBlurredPreview: true)
                    ProgressView("Downloading full resolution…")
                        .tint(.white)
                        .foregroundStyle(.white)
                        .padding(GramgramSpacing.md)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            } else {
                ProgressView("Loading photo…")
                    .tint(.white)
                    .foregroundStyle(.white)
            }

        case .animation:
            NativeLoopingGifView(
                localFileURL: resolvedURL,
                minithumbnailData: item.minithumbnailData,
                contentMode: .fit,
                showsGifBadge: true
            )
            .padding(40)

        case .video:
            if resolvedURL != nil || (item.fileID ?? 0) > 0 {
                LightboxAVPlayerRepresentable(
                    localURL: resolvedURL,
                    streamFileID: item.fileID,
                    expectedBytes: controller.slot(for: item.fileID)?.state.expectedSize ?? 0
                )
                    .padding(.horizontal, GramgramSpacing.xxl)
                    .padding(.vertical, 64)
            } else {
                VStack(spacing: GramgramSpacing.sm) {
                    if let preview = MinithumbnailImageDecoder.decode(data: item.minithumbnailData) {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 480, maxHeight: 360)
                            .blur(radius: 12)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    ProgressView("Downloading video…")
                        .tint(.white)
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private func zoomableImageStage(image: NSImage, isBlurredPreview: Bool) -> some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .blur(radius: isBlurredPreview ? 14 : 0)
            .rotationEffect(.degrees(rotationDegrees))
            .scaleEffect(zoomScale)
            .offset(panOffset)
            .padding(40)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        zoomScale = min(max(1.0, steadyZoomScale * value.magnification), 5.0)
                    }
                    .onEnded { _ in
                        steadyZoomScale = zoomScale
                        if zoomScale <= 1.02 {
                            resetTransform(animated: true)
                        }
                    }
            )
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        guard zoomScale > 1.01 else { return }
                        panOffset = CGSize(
                            width: steadyPanOffset.width + value.translation.width,
                            height: steadyPanOffset.height + value.translation.height
                        )
                    }
                    .onEnded { _ in
                        steadyPanOffset = panOffset
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 1.0)) {
                    if zoomScale > 1.05 {
                        zoomScale = 1.0
                        steadyZoomScale = 1.0
                        panOffset = .zero
                        steadyPanOffset = .zero
                    } else {
                        zoomScale = 2.0
                        steadyZoomScale = 2.0
                    }
                }
            }
    }

    // MARK: - Floating Functional Chrome

    private var topFloatingBar: some View {
        GlassEffectContainer(spacing: GramgramSpacing.sm) {
            HStack(spacing: GramgramSpacing.sm) {
                if let item = controller.currentItem {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: GramgramSpacing.xs) {
                            Text(item.senderName ?? "Shared Media")
                                .font(GramgramTypography.rowTitle)
                                .foregroundStyle(.white)
                            if controller.items.count > 1, let idx = controller.currentIndex {
                                Text("\(idx + 1) of \(controller.items.count)")
                                    .font(GramgramTypography.tabularMeta)
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                        if let timestamp = item.timestamp {
                            Text(timestamp, format: .dateTime.month(.abbreviated).day().hour().minute())
                                .font(GramgramTypography.tabularMeta)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.vertical, GramgramSpacing.xs)
                    .modifier(ClearMediaGlassCapsuleModifier(
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    ))
                }

                Spacer()

                Button("Close Media Viewer", systemImage: "xmark") {
                    controller.dismiss()
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .buttonStyle(.plain)
                .modifier(ClearMediaGlassCapsuleModifier(
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                ))
                .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var albumNavigationRow: some View {
        GlassEffectContainer(spacing: GramgramSpacing.md) {
            HStack {
                if let idx = controller.currentIndex, idx > 0 {
                    Button("Previous Media", systemImage: "chevron.left") {
                        controller.selectPrevious()
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .buttonStyle(.plain)
                    .modifier(ClearMediaGlassCapsuleModifier(
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    ))
                }

                Spacer()

                if let idx = controller.currentIndex, idx + 1 < controller.items.count {
                    Button("Next Media", systemImage: "chevron.right") {
                        controller.selectNext()
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .buttonStyle(.plain)
                    .modifier(ClearMediaGlassCapsuleModifier(
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    ))
                }
            }
        }
    }

    private var bottomFloatingToolbar: some View {
        VStack(spacing: GramgramSpacing.sm) {
            if let caption = controller.currentItem?.caption, !caption.isEmpty {
                Text(caption)
                    .font(GramgramTypography.bodyMessage)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, GramgramSpacing.md)
                    .padding(.vertical, GramgramSpacing.xs)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: 640)
            }

            GlassEffectContainer(spacing: GramgramSpacing.xs) {
                HStack(spacing: GramgramSpacing.xs) {
                    if controller.currentItem?.kind == .photo {
                        toolbarIconButton("Zoom Out", symbol: "minus.magnifyingglass") {
                            adjustZoom(by: -0.5)
                        }
                        .keyboardShortcut("-", modifiers: .command)

                        Button {
                            resetTransform(animated: true)
                        } label: {
                            Text("\(Int((zoomScale * 100).rounded()))%")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .contentTransition(.numericText())
                                .foregroundStyle(.white)
                                .padding(.horizontal, GramgramSpacing.xs)
                                .frame(height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Reset zoom to 100 percent")
                        .keyboardShortcut("0", modifiers: .command)

                        toolbarIconButton("Zoom In", symbol: "plus.magnifyingglass") {
                            adjustZoom(by: 0.5)
                        }
                        .keyboardShortcut("+", modifiers: .command)

                        toolbarIconButton("Rotate Left", symbol: "rotate.left") {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1.0)) {
                                rotationDegrees -= 90
                            }
                        }

                        Divider()
                            .frame(height: 16)
                            .overlay(.white.opacity(0.25))
                    }

                    toolbarIconButton("Copy Image", symbol: "doc.on.doc") {
                        controller.copyCurrentMediaToPasteboard()
                    }
                    .keyboardShortcut("c", modifiers: .command)

                    toolbarIconButton("Save to Downloads", symbol: "arrow.down.circle") {
                        controller.saveCurrentMediaToDownloads()
                    }
                    .keyboardShortcut("s", modifiers: .command)

                    if activeSlotURL != nil {
                        toolbarIconButton("Quick Look", symbol: "eye") {
                            controller.openQuickLook()
                        }

                        toolbarIconButton("Show in Finder", symbol: "folder") {
                            controller.revealCurrentMediaInFinder()
                        }
                    }
                }
                .padding(.horizontal, GramgramSpacing.sm)
                .padding(.vertical, GramgramSpacing.xs)
                .modifier(ClearMediaGlassCapsuleModifier(
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                ))
            }
        }
    }

    private func toolbarIconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .buttonStyle(.plain)
            .help(title)
    }

    private func adjustZoom(by delta: CGFloat) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1.0)) {
            let next = min(max(1.0, zoomScale + delta), 4.0)
            zoomScale = next
            steadyZoomScale = next
            if next <= 1.01 {
                panOffset = .zero
                steadyPanOffset = .zero
            }
        }
    }

    private func resetTransform(animated: Bool) {
        let apply = {
            zoomScale = 1.0
            steadyZoomScale = 1.0
            panOffset = .zero
            steadyPanOffset = .zero
            rotationDegrees = 0
        }
        if animated && !reduceMotion {
            withAnimation(.spring(response: 0.25, dampingFraction: 1.0), apply)
        } else {
            apply()
        }
    }
}

private struct ClearMediaGlassCapsuleModifier: ViewModifier {
    let reduceTransparency: Bool
    let highContrast: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(nsColor: .darkGray), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(.white.opacity(highContrast ? 0.6 : 0.2), lineWidth: 1)
                }
        } else {
            #if arch(x86_64)
            content.glassEffect(.regular, in: Capsule())
            #else
            content.glassEffect(.regular.interactive(), in: Capsule())
            #endif
        }
    }
}

private struct LightboxAVPlayerRepresentable: NSViewRepresentable {
    let localURL: URL?
    let streamFileID: Int32?
    let expectedBytes: Int64

    final class Coordinator {
        var activeKey: String = ""
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let playerView = AVPlayerView()
        playerView.controlsStyle = .floating
        playerView.allowsPictureInPicturePlayback = true
        playerView.speeds = AVPlaybackSpeed.systemDefaultSpeeds
        bind(on: playerView, coordinator: context.coordinator)
        return playerView
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        bind(on: nsView, coordinator: context.coordinator)
    }

    private func bind(on playerView: AVPlayerView, coordinator: Coordinator) {
        let key: String
        if let localURL {
            key = "local:\(localURL.path)"
        } else if let fid = streamFileID, fid > 0 {
            key = "stream:\(fid)"
        } else {
            return
        }
        if coordinator.activeKey.hasPrefix("stream:"), playerView.player?.rate ?? 0 > 0 {
            return
        }
        guard coordinator.activeKey != key else { return }
        coordinator.activeKey = key

        playerView.player?.pause()
        playerView.player?.replaceCurrentItem(with: nil)

        if let localURL {
            let next = AVPlayer(url: localURL)
            playerView.player = next
            next.play()
        } else if let fid = streamFileID, fid > 0,
                  let streamItem = TDLibMediaStreamLoader.shared.makeStreamingPlayerItem(
                      fileId: fid,
                      expectedSize: expectedBytes,
                      mimeType: "video/mp4",
                      fileName: "video.mp4"
                  )
        {
            let next = AVPlayer(playerItem: streamItem)
            next.automaticallyWaitsToMinimizeStalling = true
            playerView.player = next
            next.play()
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        nsView.player?.pause()
        nsView.player?.replaceCurrentItem(with: nil)
        nsView.player = nil
    }
}
