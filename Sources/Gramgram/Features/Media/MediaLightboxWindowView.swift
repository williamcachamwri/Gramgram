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


}
