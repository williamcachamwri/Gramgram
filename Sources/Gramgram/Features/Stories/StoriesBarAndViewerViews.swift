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

    private func storyStageCard(ring: StoryPeerRingSummary, story: TelegramStoryItem) -> some View {
        let mediaSlot = (story.videoFileId ?? story.photoFileId).map { store.fileSlot(for: $0) }
        let thumbSlot = story.thumbnailFileId.map { store.fileSlot(for: $0) }
        let mediaURL = mediaSlot?.localURL ?? store.fileURL(for: story.videoFileId ?? story.photoFileId)
        let thumbURL = thumbSlot?.localURL ?? store.fileURL(for: story.thumbnailFileId)

        return HStack(spacing: 18) {
            Button {
                stepStory(forward: false)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(TactilePressButtonStyle())
            .messagesCircularActionGlass()

            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(white: 0.08))

                // Media canvas
                if story.isVideo, let videoURL = mediaURL {
                    StoryInlineAVPlayerRepresentable(url: videoURL)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                } else if let imgURL = mediaURL ?? thumbURL,
                          let img = MinithumbnailImageDecoder.cachedImage(at: imgURL, maxPixelSize: 1200)
                              ?? NSImage(contentsOf: imgURL)
                {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                } else {
                    ProgressView()
                        .controlSize(.regular)
                        .tint(.white)
                }

                // Top & bottom Liquid Glass HUD
                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        HStack(spacing: 4) {
                            ForEach(Array(ring.stories.enumerated()), id: \.element.id) { idx, _ in
                                Capsule()
                                    .fill(idx <= currentStoryIndex ? Color.white : Color.white.opacity(0.32))
                                    .frame(height: 2.5)
                            }
                        }

                        HStack(spacing: 9) {
                            PeerAvatarView(
                                peerID: ring.peerChatId,
                                title: ring.title,
                                avatarURL: store.fileURL(for: ring.avatarFileId),
                                size: 32,
                                overridePalette: TelegramPeerColor(slot: ring.colorSlot),
                                isDecorative: true
                            )

                            VStack(alignment: .leading, spacing: 1) {
                                Text(ring.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(FastTimeFormatter.shortTime(for: story.date))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.75))
                            }

                            Spacer()

                            if ring.isMyStories {
                                Button {
                                    store.activeStoryViewerPeerId = nil
                                    DispatchQueue.main.async {
                                        store.isPostStorySheetPresented = true
                                    }
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .messagesCircularActionGlass()
                                .help("Post Another Story")

                                Button {
                                    let pid = ring.peerChatId
                                    let sid = story.id
                                    Task {
                                        await store.deleteMyStory(posterChatId: pid, storyId: sid)
                                        if store.storyRings.first(where: { $0.peerChatId == pid }) == nil {
                                            dismissViewer()
                                        }
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .messagesCircularActionGlass()
                                .help("Delete Story")
                            }

                            if ring.isMyStories || story.viewCount > 0 {
                                Button {
                                    openViewersDrawer(ring: ring, story: story)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "eye.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("\(max(story.viewCount, storyViewers.count))")
                                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .frame(height: 28)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .adaptiveFunctionalGlass(
                                    in: Capsule(),
                                    interactive: true,
                                    reduceTransparency: reduceTransparency,
                                    highContrast: contrast == .increased
                                )
                                .help("See who viewed this story")
                            }

                            Button {
                                dismissViewer()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                        }
                    }
                    .padding(14)

                    Spacer()

                    if !story.caption.isEmpty {
                        Text(story.caption)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.black.opacity(0.45))
                            )
                            .padding(.horizontal, 14)
                            .padding(.bottom, 8)
                    }

                    if ring.isMyStories {
                        HStack {
                            Button {
                                openViewersDrawer(ring: ring, story: story)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "eye.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(story.viewCount == 1 ? "1 Viewer" : "\(story.viewCount) Viewers")
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 10, weight: .bold))
                                        .opacity(0.8)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .adaptiveFunctionalGlass(
                                in: Capsule(),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: contrast == .increased
                            )
                            Spacer()
                        }
                        .padding(14)
                    } else {
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                TextField("Reply to story…", text: $replyText)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white)
                                    .onSubmit {
                                        submitReply(ring: ring, story: story)
                                    }

                                if !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button {
                                        submitReply(ring: ring, story: story)
                                    } label: {
                                        Image(systemName: "arrow.up.circle.fill")
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, GramgramPalette.iMessageBlue)
                                            .font(.system(size: 21, weight: .semibold))
                                    }
                                    .buttonStyle(TactilePressButtonStyle())
                                }
                            }
                            .padding(.leading, 13)
                            .padding(.trailing, 6)
                            .frame(height: 34)
                            .adaptiveFunctionalGlass(
                                in: Capsule(),
                                interactive: true,
                                reduceTransparency: reduceTransparency,
                                highContrast: contrast == .increased
                            )

                            Button {
                                heartPopTrigger &+= 1
                                Task {
                                    await store.toggleStoryLike(posterChatId: ring.peerChatId, storyId: story.id)
                                }
                            } label: {
                                Image(systemName: story.isLikedByMe ? "heart.fill" : "heart")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(story.isLikedByMe ? Color(red: 1.0, green: 0.23, blue: 0.32) : .white)
                                    .symbolEffect(.bounce, value: heartPopTrigger)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                        }
                        .padding(14)
                    }
                }

                if isViewersDrawerOpen {
                    storyViewersLiquidGlassDrawer(ring: ring, story: story)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(20)
                }
            }
            .frame(width: 372, height: 644)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onChange(of: story.id) { _, _ in
                isViewersDrawerOpen = false
                storyViewers = []
            }
            .task(id: "\(ring.peerChatId)-\(story.id)") {
                store.markStoryViewed(posterChatId: ring.peerChatId, storyId: story.id)
            }

            Button {
                stepStory(forward: true)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(TactilePressButtonStyle())
            .messagesCircularActionGlass()
        }
    }

    private func syncInitialUnreadIndex() {
        guard let ring = activeRing else { return }
        if let firstUnread = ring.stories.firstIndex(where: { $0.id > ring.maxReadStoryId }) {
            currentStoryIndex = firstUnread
        } else {
            currentStoryIndex = 0
        }
    }

    private func stepStory(forward: Bool) {
        guard let rIdx = activeRingIndex else { return }
        let ring = store.storyRings[rIdx]
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            if forward {
                if currentStoryIndex + 1 < ring.stories.count {
                    currentStoryIndex += 1
                } else if rIdx + 1 < store.storyRings.count {
                    store.activeStoryViewerPeerId = store.storyRings[rIdx + 1].peerChatId
                    currentStoryIndex = 0
                } else {
                    dismissViewer()
                }
            } else {
                if currentStoryIndex > 0 {
                    currentStoryIndex -= 1
                } else if rIdx > 0 {
                    let prevRing = store.storyRings[rIdx - 1]
                    store.activeStoryViewerPeerId = prevRing.peerChatId
                    currentStoryIndex = max(0, prevRing.stories.count - 1)
                }
            }
        }
    }

    private func submitReply(ring: StoryPeerRingSummary, story: TelegramStoryItem) {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        replyText = ""
        Task {
            await store.sendReplyToStory(posterChatId: ring.peerChatId, storyId: story.id, text: text)
        }
    }

    private func dismissViewer() {
        withAnimation(GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.88), reduceMotion: reduceMotion)) {
            isViewersDrawerOpen = false
            store.activeStoryViewerPeerId = nil
        }
    }

    private func openViewersDrawer(ring: StoryPeerRingSummary, story: TelegramStoryItem) {
        withAnimation(GramgramMotion.resolved(.spring(response: 0.30, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
            isViewersDrawerOpen = true
        }
        isLoadingViewers = true
        Task {
            let loaded = await store.fetchStoryViewers(posterChatId: ring.peerChatId, storyId: story.id)
            await MainActor.run {
                storyViewers = loaded
                isLoadingViewers = false
            }
        }
    }

    private func storyViewersLiquidGlassDrawer(ring: StoryPeerRingSummary, story: TelegramStoryItem) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 140)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                        Text("\(max(story.viewCount, storyViewers.count)) Viewers")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    Button {
                        withAnimation(GramgramMotion.resolved(.spring(response: 0.26, dampingFraction: 0.88), reduceMotion: reduceMotion)) {
                            isViewersDrawerOpen = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .messagesCircularActionGlass()
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)

                Divider().overlay(Color.white.opacity(0.16))

                if isLoadingViewers && storyViewers.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().controlSize(.small).tint(.white)
                        Spacer()
                    }
                    .padding(.vertical, 36)
                } else if storyViewers.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(story.viewCount > 0 ? "Viewers list is private or expired" : "No views yet")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(storyViewers) { viewer in
                                let avSlot = viewer.avatarFileId.map { store.fileSlot(for: $0) }
                                Button {
                                    let uid = viewer.userId
                                    let cid = viewer.peerChatId
                                    dismissViewer()
                                    Task {
                                        if let uid, uid != 0 {
                                            _ = await store.openPrivateChat(userId: uid)
                                        } else if cid != 0 {
                                            store.selectedChatId = cid
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        PeerAvatarView(
                                            peerID: viewer.peerChatId,
                                            title: viewer.title,
                                            avatarURL: avSlot?.localURL ?? store.fileURL(for: viewer.avatarFileId),
                                            size: 36,
                                            overridePalette: TelegramPeerColor(slot: viewer.colorSlot),
                                            isDecorative: true
                                        )

                                        VStack(alignment: .leading, spacing: 1.5) {
                                            Text(viewer.title)
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)

                                            Text(FastTimeFormatter.shortTime(for: viewer.viewedAt))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.white.opacity(0.72))
                                        }

                                        Spacer()

                                        if let emoji = viewer.reactionEmoji, !emoji.isEmpty {
                                            Text(emoji)
                                                .font(.system(size: 17))
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.bottom, 12)
                    }
                    .frame(maxHeight: 340)
                }
            }
            .adaptiveFunctionalGlass(
                in: UnevenRoundedRectangle(
                    topLeadingRadius: 22,
                    bottomLeadingRadius: 24,
                    bottomTrailingRadius: 24,
                    topTrailingRadius: 22,
                    style: .continuous
                ),
                interactive: true,
                reduceTransparency: reduceTransparency,
                highContrast: contrast == .increased
            )
        }
    }
}

private struct StoryInlineAVPlayerRepresentable: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspectFill
        let player = AVPlayer(url: url)
        view.player = player
        player.play()
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if (nsView.player?.currentItem?.asset as? AVURLAsset)?.url != url {
            nsView.player?.pause()
            let next = AVPlayer(url: url)
            nsView.player = next
            next.play()
        }
    }
}

// MARK: - 3. Post New Story Liquid Glass Sheet (#2)

public struct PostStorySheetView: View {
    @Bindable public var store: GramgramStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedMediaURL: URL?
    @State private var isSelectedVideo: Bool = false
    @State private var previewImage: NSImage?
    @State private var caption: String = ""
    @State private var privacyChoice: StoryPrivacyChoice = .everyone
    @State private var activePeriodSeconds: Int = 86400
    @State private var pinToProfile: Bool = false

    @State private var senderOptions: [StoryPostSenderOption] = []

}
