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


}
