import AppKit
import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. Sidebar Story Rings Strip (#2)

public struct SidebarStoryRingsStripView: View {
    @Bindable public var store: GramgramStore

    @State private var myStoryCelebratePulse: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // Quick "+ Story" ring if current user doesn't have an active story yet
                if !store.storyRings.contains(where: \.isMyStories) {
                    myNewStoryRingButton
                }

                ForEach(store.storyRings) { ring in
                    storyRingButton(for: ring)
                        .scaleEffect(ring.isMyStories && myStoryCelebratePulse ? 1.12 : 1.0)
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, 4)
        }
        .onChange(of: store.storyPostCelebrationTick) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.62)) {
                myStoryCelebratePulse = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                    myStoryCelebratePulse = false
                }
            }
        }
    }

    private var myNewStoryRingButton: some View {
        Button {
            store.isPostStorySheetPresented = true
        } label: {
            VStack(spacing: 3) {
                ZStack {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(GramgramPalette.iMessageBlue)
                        .frame(width: 48, height: 48)
                        .messagesCircularActionGlass()
                }
                .frame(width: 48, height: 48)

                Text("My Story")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
                    .frame(width: 52)
            }
        }
        .buttonStyle(TactilePressButtonStyle())
        .help("Post a New Story")
    }

    private func storyRingButton(for ring: StoryPeerRingSummary) -> some View {
        let slot = ring.avatarFileId.map { store.fileSlot(for: $0) }
        return VStack(spacing: 3) {
            ZStack(alignment: .bottomTrailing) {
                Button {
                    withAnimation(GramgramMotion.resolved(.spring(response: 0.30, dampingFraction: 0.88), reduceMotion: reduceMotion)) {
                        store.activeStoryViewerPeerId = ring.peerChatId
                    }
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(
                                ring.hasUnreadStories
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [
                                                GramgramPalette.iMessageBlue,
                                                Color(red: 0.22, green: 0.78, blue: 0.98)
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    : AnyShapeStyle(GramgramPalette.separator.opacity(0.65)),
                                lineWidth: 2.2
                            )
                            .frame(width: 48, height: 48)

                        PeerAvatarView(
                            peerID: ring.peerChatId,
                            title: ring.title,
                            avatarURL: slot?.localURL ?? store.fileURL(for: ring.avatarFileId),
                            size: 40,
                            overridePalette: TelegramPeerColor(slot: ring.colorSlot),
                            isDecorative: true
                        )
                    }
                }
                .buttonStyle(TactilePressButtonStyle())

                if ring.isMyStories {
                    Button {
                        store.activeStoryViewerPeerId = nil
                        store.isPostStorySheetPresented = true
                    } label: {
                        ZStack {
                            Circle()
                                .fill(GramgramPalette.iMessageBlue)
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 20, height: 20)
                        .overlay {
                            Circle()
                                .strokeBorder(GramgramPalette.windowBackground, lineWidth: 1.75)
                        }
                        .contentShape(Circle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .offset(x: 2, y: 2)
                    .help("Post New Story…")
                }
            }

            Text(ring.title)
                .font(.system(size: 10.5, weight: ring.hasUnreadStories ? .semibold : .regular))
                .foregroundStyle(ring.hasUnreadStories ? GramgramPalette.primaryLabel : GramgramPalette.secondaryLabel)
                .lineLimit(1)
                .frame(width: 52)
        }
        .contextMenu {
            if ring.isMyStories {
                Button("View My Story", systemImage: "play.circle") {
                    store.activeStoryViewerPeerId = ring.peerChatId
                }
                Button("Post New Story…", systemImage: "plus.circle") {
                    store.activeStoryViewerPeerId = nil
                    store.isPostStorySheetPresented = true
                }
            }
        }
    }
}

// MARK: - 2. Full-Window Apple Messages Liquid Glass Story Viewer Overlay (#2)

public struct LiquidGlassStoryViewerOverlay: View {
    @Bindable public var store: GramgramStore

    @State private var currentStoryIndex: Int = 0
    @State private var replyText: String = ""
    @State private var heartPopTrigger: Int = 0
    @State private var isViewersDrawerOpen: Bool = false
    @State private var isLoadingViewers: Bool = false
    @State private var storyViewers: [StoryViewerInteractionItem] = []

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore) {
        self.store = store
    }

    private var activeRingIndex: Int? {
        guard let pid = store.activeStoryViewerPeerId else { return nil }
        return store.storyRings.firstIndex { $0.peerChatId == pid }
    }

    private var activeRing: StoryPeerRingSummary? {
        guard let idx = activeRingIndex, idx < store.storyRings.count else { return nil }
        return store.storyRings[idx]
    }

    private var currentStory: TelegramStoryItem? {
        guard let ring = activeRing, !ring.stories.isEmpty else { return nil }
        let safeIdx = min(max(0, currentStoryIndex), ring.stories.count - 1)
        return ring.stories[safeIdx]
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.82)
                .ignoresSafeArea()
                .onTapGesture {
                    dismissViewer()
                }

            if let ring = activeRing, let story = currentStory {
                storyStageCard(ring: ring, story: story)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .onAppear {
            syncInitialUnreadIndex()
        }
        .onChange(of: store.activeStoryViewerPeerId) { _, _ in
            syncInitialUnreadIndex()
        }
        .onKeyPress(.escape) {
            dismissViewer()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            stepStory(forward: false)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            stepStory(forward: true)
            return .handled
        }
    }


}
