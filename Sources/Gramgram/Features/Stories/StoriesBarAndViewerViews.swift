import AppKit
import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Sidebar Story Rings Strip

public struct SidebarStoryRingsStripView: View {
    @Bindable public var store: GramgramStore

    @State private var myStoryCelebratePulse: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        stripBody
            .task(id: store.storyRings.map(\.peerChatId)) {
                store.prefetchStoryRingOpenings()
            }
    }

    private var stripBody: some View {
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
        let me = store.currentUser
        let myAvatarSlot = me?.avatarFileId.map { store.fileSlot(for: $0) }
        let myAvatarURL = myAvatarSlot?.localURL ?? store.fileURL(for: me?.avatarFileId)

        return Button {
            store.isPostStorySheetPresented = true
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .bottomTrailing) {
                    PeerAvatarView(
                        peerID: me?.id ?? 0,
                        title: me?.fullName ?? "My Story",
                        avatarURL: myAvatarURL,
                        size: 44,
                        overridePalette: TelegramPeerColor(slot: me?.colorSlot ?? .blue),
                        isDecorative: true
                    )
                    .frame(width: 48, height: 48)

                    ZStack {
                        Circle()
                            .fill(GramgramPalette.iMessageBlue)
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 19, height: 19)
                    .overlay {
                        Circle()
                            .strokeBorder(GramgramPalette.windowBackground, lineWidth: 1.75)
                    }
                    .offset(x: 1, y: 1)
                }
                .frame(width: 48, height: 48)

                Text("My Story")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)
                    .frame(width: 54)
            }
        }
        .buttonStyle(TactilePressButtonStyle())
        .task(id: me?.avatarFileId) {
            if let fid = me?.avatarFileId, myAvatarURL == nil {
                store.downloadFile(fileId: fid, priority: 14)
            }
        }
        .help("Post a New Story")
    }

    private func storyRingStrokeStyle(for ring: StoryPeerRingSummary) -> AnyShapeStyle {
        switch ring.ringDisplayState {
        case .live:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 1.0, green: 0.21, blue: 0.45),
                        Color(red: 0.96, green: 0.34, blue: 0.72)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .closeFriends:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.20, green: 0.84, blue: 0.44),
                        Color(red: 0.16, green: 0.76, blue: 0.54)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .unread:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        GramgramPalette.iMessageBlue,
                        Color(red: 0.22, green: 0.78, blue: 0.98)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .read, .none:
            return AnyShapeStyle(Color.gray.opacity(0.62))
        }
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
                    ZStack(alignment: .bottom) {
                        ZStack {
                            Circle()
                                .strokeBorder(
                                    storyRingStrokeStyle(for: ring),
                                    lineWidth: 2.3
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

                        if ring.hasLiveStories && !ring.isMyStories {
                            Text("LIVE")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color(red: 1.0, green: 0.21, blue: 0.42)))
                                .offset(y: 3)
                        }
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
                        .frame(width: 19, height: 19)
                        .overlay {
                            Circle()
                                .strokeBorder(GramgramPalette.windowBackground, lineWidth: 1.75)
                        }
                        .contentShape(Circle())
                    }
                    .buttonStyle(TactilePressButtonStyle())
                    .offset(x: 1, y: 1)
                    .help("Post New Story…")
                }
            }

            Text(ring.title)
                .font(.system(size: 10.5, weight: ring.hasUnreadStories ? .semibold : .regular))
                .foregroundStyle(ring.hasUnreadStories ? GramgramPalette.primaryLabel : GramgramPalette.secondaryLabel)
                .lineLimit(1)
                .frame(width: 54)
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

// MARK: - Full-Window Apple Messages Liquid Glass Story Viewer Overlay

public struct LiquidGlassStoryViewerOverlay: View {
    @Bindable public var store: GramgramStore

    @State private var currentStoryIndex: Int = 0
    @State private var replyText: String = ""
    @State private var heartPopTrigger: Int = 0
    @State private var showDoubleTapHeartBurst: Bool = false
    @State private var showQuickReactionsStrip: Bool = false

    // Live `tdesktop` Story Progress & Countdown State (Photos & Videos)
    @State private var storyProgress: Double = 0
    @State private var storyRemainingSeconds: Double = 5.0
    @State private var isPausedByUser: Bool = false
    @State private var isPressHoldingCanvas: Bool = false
    @State private var isVideoMuted: Bool = false
    @FocusState private var isReplyFieldFocused: Bool

    // Viewers & Share Drawers
    @State private var isViewersDrawerOpen: Bool = false
    @State private var isLoadingViewers: Bool = false
    @State private var storyViewers: [StoryViewerInteractionItem] = []
    @State private var isShareDrawerOpen: Bool = false
    @State private var shareFilterQuery: String = ""
    @State private var selectedShareChatIds: Set<Int64> = []
    @State private var shareCommentText: String = ""
    @State private var isSendingShare: Bool = false
    @State private var isVideoBuffering: Bool = false

    private let photoStoryDuration: Double = 5.0
    private let quickStoryReactionEmojis = ["❤️", "🔥", "😍", "👏", "😂", "😮"]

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

    private var isEffectivePaused: Bool {
        isPausedByUser
            || isPressHoldingCanvas
            || isReplyFieldFocused
            || !replyText.isEmpty
            || isViewersDrawerOpen
            || isShareDrawerOpen
    }

    private var formattedRemainingCountdown: String {
        let totalSecs = max(0, Int(ceil(storyRemainingSeconds)))
        let mins = totalSecs / 60
        let secs = totalSecs % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public var body: some View {
        GeometryReader { geo in
            let cardHeight = min(656, max(396, geo.size.height - 36))
            let cardWidth = round(cardHeight * 0.576)

            ZStack {
                Color.black.opacity(0.84)
                    .ignoresSafeArea()
                    .onTapGesture {
                        dismissViewer()
                    }

                if let ring = activeRing, let story = currentStory {
                    storyStageCard(ring: ring, story: story, cardWidth: cardWidth, cardHeight: cardHeight)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear {
            syncInitialUnreadIndex()
            prefetchUpcomingStories()
        }
        .onChange(of: currentStoryIndex) { _, _ in
            prefetchUpcomingStories()
        }
        .onChange(of: store.activeStoryViewerPeerId) { _, _ in
            syncInitialUnreadIndex()
            prefetchUpcomingStories()
        }
        .onKeyPress(.escape) {
            if isShareDrawerOpen {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) { isShareDrawerOpen = false }
                return .handled
            }
            if isViewersDrawerOpen {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) { isViewersDrawerOpen = false }
                return .handled
            }
            dismissViewer()
            return .handled
        }
        .onKeyPress(.space) {
            guard !isReplyFieldFocused else { return .ignored }
            isPausedByUser.toggle()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            guard !isReplyFieldFocused else { return .ignored }
            stepStory(forward: false)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard !isReplyFieldFocused else { return .ignored }
            stepStory(forward: true)
            return .handled
        }
    }

    private func storyStageCard(
        ring: StoryPeerRingSummary,
        story: TelegramStoryItem,
        cardWidth: CGFloat,
        cardHeight: CGFloat
    ) -> some View {
        let mediaSlot = (story.videoFileId ?? story.photoFileId).map { store.fileSlot(for: $0) }
        let thumbSlot = story.thumbnailFileId.map { store.fileSlot(for: $0) }
        let mediaURL = mediaSlot?.localURL ?? store.fileURL(for: story.videoFileId ?? story.photoFileId)
        let thumbURL = thumbSlot?.localURL ?? store.fileURL(for: story.thumbnailFileId)
        let resolvedPhotoImage: NSImage? = if !story.isVideo, let imgURL = mediaURL ?? thumbURL {
            MinithumbnailImageDecoder.cachedImage(at: imgURL, maxPixelSize: 1200) ?? NSImage(contentsOf: imgURL)
        } else {
            nil
        }
        let isPhotoReady = !story.isVideo && resolvedPhotoImage != nil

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

                // Media canvas (with progressive A/V-synced `tgstream://` Story video streaming, double-tap ❤️ burst & press-hold.
                Group {
                    if story.isVideo, let vFileId = story.videoFileId, vFileId != 0 {
                        ZStack {
                            if let tURL = thumbURL,
                               let tImg = MinithumbnailImageDecoder.cachedImage(at: tURL, maxPixelSize: 480) ?? NSImage(contentsOf: tURL)
                            {
                                Image(nsImage: tImg)
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: 16)
                                    .overlay(Color.black.opacity(0.28))
                            }

                            StoryInlineAVPlayerRepresentable(
                                storyKey: "\(ring.peerChatId):\(story.id)",
                                completedFileURL: mediaURL,
                                streamFileId: vFileId,
                                expectedByteSize: max(story.videoExpectedByteSize, mediaSlot?.state.expectedSize ?? 0),
                                mimeType: story.videoMimeType,
                                isPaused: isEffectivePaused,
                                isMuted: isVideoMuted,
                                fallbackDuration: story.videoDurationSeconds > 0 ? story.videoDurationSeconds : 15.0,
                                onBufferingChanged: { buffering in
                                    if isVideoBuffering != buffering {
                                        isVideoBuffering = buffering
                                    }
                                },
                                onProgress: { elapsed, duration in
                                    guard duration > 0.1 else { return }
                                    let frac = min(max(elapsed / duration, 0), 1)
                                    storyProgress = frac
                                    storyRemainingSeconds = max(0, duration - elapsed)
                                },
                                onEnded: {
                                    stepStory(forward: true)
                                }
                            )

                            if isVideoBuffering && !isEffectivePaused {
                                ProgressView()
                                    .controlSize(.regular)
                                    .tint(.white)
                                    .padding(12)
                                    .background(.black.opacity(0.38), in: Circle())
                                    .allowsHitTesting(false)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    } else if let img = resolvedPhotoImage {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    } else {
                        ZStack {
                            if let tURL = thumbURL,
                               let tImg = MinithumbnailImageDecoder.cachedImage(at: tURL, maxPixelSize: 400) ?? NSImage(contentsOf: tURL)
                            {
                                Image(nsImage: tImg)
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: 18)
                                    .overlay(Color.black.opacity(0.35))
                            }
                            ProgressView()
                                .controlSize(.regular)
                                .tint(.white)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard !ring.isMyStories else { return }
                    triggerDoubleTapHeartBurst(ring: ring, story: story)
                }

                // Double-tap floating ❤️ burst
                if showDoubleTapHeartBurst {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 76, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(red: 1.0, green: 0.26, blue: 0.42), Color(red: 1.0, green: 0.14, blue: 0.28)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: .black.opacity(0.38), radius: 16, y: 6)
                        .transition(.scale(scale: 0.45).combined(with: .opacity))
                        .allowsHitTesting(false)
                }

                // Top & bottom gradient scrims for guaranteed legibility over bright photos/videos
                VStack {
                    LinearGradient(
                        colors: [Color.black.opacity(0.52), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 92)
                    Spacer()
                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.56)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 112)
                }
                .allowsHitTesting(false)

                // Top & bottom Liquid Glass HUD
                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        // `tdesktop` Animated Multi-Segment Progress Bar (runs smoothly for BOTH Photos & Videos)
                        HStack(spacing: 4) {
                            ForEach(Array(ring.stories.enumerated()), id: \.element.id) { idx, _ in
                                GeometryReader { barGeo in
                                    let fillFraction: CGFloat = if idx < currentStoryIndex {
                                        1.0
                                    } else if idx == currentStoryIndex {
                                        CGFloat(min(max(storyProgress, 0), 1))
                                    } else {
                                        0.0
                                    }
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.white.opacity(0.30))
                                        Capsule()
                                            .fill(Color.white)
                                            .frame(width: max(0, barGeo.size.width * fillFraction))
                                    }
                                }
                                .frame(height: 2.8)
                            }
                        }

                        HStack(spacing: 9) {
                            Button {
                                let cid = ring.peerChatId
                                dismissViewer()
                                store.selectedChatId = cid
                            } label: {
                                HStack(spacing: 8) {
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
                                            .lineLimit(1)

                                        HStack(spacing: 4) {
                                            Text(FastTimeFormatter.shortTime(for: story.date))
                                            Text("·")
                                            Text(formattedRemainingCountdown)
                                                .monospacedDigit()
                                                .contentTransition(.numericText(countsDown: true))
                                        }
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.82))
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer(minLength: 4)

                            if story.isVideo {
                                Button {
                                    isVideoMuted.toggle()
                                } label: {
                                    Image(systemName: isVideoMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(TactilePressButtonStyle())
                                .messagesCircularActionGlass()
                                .help(isVideoMuted ? "Unmute Video" : "Mute Video")
                            }

                            Button {
                                isPausedByUser.toggle()
                            } label: {
                                Image(systemName: isEffectivePaused ? "play.fill" : "pause.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                            .help(isEffectivePaused ? "Resume Story (Space)" : "Pause Story (Space)")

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
                        ScrollView(.vertical, showsIndicators: false) {
                            FormattedTextView(
                                content: story.formattedCaption.text.isEmpty
                                    ? FormattedTextContent(text: story.caption)
                                    : story.formattedCaption,
                                isOutgoingBubble: true,
                                baseFont: .system(size: 13.5, weight: .regular),
                                baseFontSize: 13.5,
                                lineSpacing: 2,
                                cacheKey: "story-cap-\(story.posterChatId)-\(story.id)",
                                enablesTextSelection: true,
                                onEntityAction: { action in
                                    switch action {
                                    case .url(let url):
                                        Task { await store.openTelegramOrExternalURL(url) }
                                    case .mention(let handle):
                                        let clean = handle.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
                                        dismissViewer()
                                        Task { await store.openTelegramUsernameInApp(clean) }
                                    case .mentionUser(let uid, _):
                                        dismissViewer()
                                        Task { _ = await store.openPrivateChat(userId: uid) }
                                    default:
                                        break
                                    }
                                }
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 100)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .adaptiveFunctionalGlass(
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                            reduceTransparency: reduceTransparency,
                            highContrast: contrast == .increased
                        )
                        .padding(.horizontal, 14)
                        .padding(.bottom, 6)
                    }

                    // Quick Reaction Emoji Strip (when Reply focused or Heart hovered)
                    if !ring.isMyStories && (isReplyFieldFocused || showQuickReactionsStrip) {
                        HStack(spacing: 8) {
                            ForEach(quickStoryReactionEmojis, id: \.self) { emoji in
                                let isChosen = story.isLikedByMe && (story.chosenReactionEmoji == emoji)
                                Button {
                                    heartPopTrigger &+= 1
                                    showQuickReactionsStrip = false
                                    Task {
                                        await store.toggleStoryLike(
                                            posterChatId: ring.peerChatId,
                                            storyId: story.id,
                                            emoji: emoji
                                        )
                                    }
                                } label: {
                                    Text(emoji)
                                        .font(.system(size: 19))
                                        .scaleEffect(isChosen ? 1.18 : 1.0)
                                        .frame(width: 34, height: 34)
                                        .background(
                                            Circle()
                                                .fill(isChosen ? Color.white.opacity(0.26) : Color.clear)
                                        )
                                }
                                .buttonStyle(TactilePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .adaptiveFunctionalGlass(
                            in: Capsule(),
                            interactive: true,
                            reduceTransparency: reduceTransparency,
                            highContrast: contrast == .increased
                        )
                        .padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // Bottom Action Bar: Viewers / Reply + ❤️ Tim Story + ↗ Share Story
                    if ring.isMyStories {
                        HStack(spacing: 8) {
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

                            Button {
                                Task {
                                    await store.copyStoryShareLink(posterChatId: ring.peerChatId, storyId: story.id)
                                }
                            } label: {
                                Image(systemName: "link")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                            .help("Copy Story Link")

                            Button {
                                openShareDrawer()
                            } label: {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                            .help("Share Story")
                        }
                        .padding(14)
                    } else {
                        HStack(spacing: 8) {
                            HStack(spacing: 6) {
                                TextField("Reply to story…", text: $replyText)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white)
                                    .focused($isReplyFieldFocused)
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

                            // ❤️ Tim Story (Click to Like/Unlike, Right-Click or Hover for Quick Emoji Reactions)
                            Button {
                                heartPopTrigger &+= 1
                                Task {
                                    await store.toggleStoryLike(
                                        posterChatId: ring.peerChatId,
                                        storyId: story.id,
                                        emoji: story.chosenReactionEmoji ?? "❤️"
                                    )
                                }
                            } label: {
                                Group {
                                    if story.isLikedByMe,
                                       let customEmoji = story.chosenReactionEmoji,
                                       customEmoji != "❤️"
                                    {
                                        Text(customEmoji)
                                            .font(.system(size: 16))
                                    } else {
                                        Image(systemName: story.isLikedByMe ? "heart.fill" : "heart")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(story.isLikedByMe ? Color(red: 1.0, green: 0.23, blue: 0.32) : .white)
                                            .symbolEffect(.bounce, value: heartPopTrigger)
                                    }
                                }
                                .frame(width: 34, height: 34)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                            .onHover { hovering in
                                if hovering {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                                        showQuickReactionsStrip = true
                                    }
                                }
                            }
                            .help(story.isLikedByMe ? "Remove Reaction" : "Like Story (Double-click story)")

                            // ↗ Share / Forward Story
                            Button {
                                openShareDrawer()
                            } label: {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(TactilePressButtonStyle())
                            .messagesCircularActionGlass()
                            .help("Share Story")
                        }
                        .padding(14)
                    }
                }

                if isViewersDrawerOpen {
                    storyViewersLiquidGlassDrawer(ring: ring, story: story)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(20)
                }

                if isShareDrawerOpen {
                    storyShareLiquidGlassDrawer(ring: ring, story: story)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(22)
                }
            }
            .frame(width: cardWidth, height: cardHeight)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .onChange(of: "\(ring.peerChatId)-\(story.id)") { _, _ in
                resetTimerForStory(story)
                isViewersDrawerOpen = false
                isShareDrawerOpen = false
                showQuickReactionsStrip = false
                storyViewers = []
            }
            .task(id: "\(ring.peerChatId)-\(story.id)-\(isPhotoReady)") {
                store.markStoryViewed(posterChatId: ring.peerChatId, storyId: story.id)
                guard !story.isVideo else { return }
                // Wait until photo image is ready before ticking down the 5.0s timer (`tdesktop`)
                guard isPhotoReady else {
                    storyProgress = 0
                    storyRemainingSeconds = photoStoryDuration
                    return
                }
                var elapsed = storyProgress * photoStoryDuration
                let stepSec: Double = 1.0 / 60.0
                var lastTick = CACurrentMediaTime()
                while !Task.isCancelled && elapsed < photoStoryDuration {
                    try? await Task.sleep(for: .milliseconds(16))
                    guard !Task.isCancelled else { return }
                    let now = CACurrentMediaTime()
                    let dt = min(0.08, max(0, now - lastTick))
                    lastTick = now
                    if !isEffectivePaused {
                        elapsed += max(stepSec * 0.5, dt)
                        storyProgress = min(1.0, elapsed / photoStoryDuration)
                        storyRemainingSeconds = max(0, photoStoryDuration - elapsed)
                    }
                }
                if !Task.isCancelled && elapsed >= photoStoryDuration {
                    stepStory(forward: true)
                }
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

    private func resetTimerForStory(_ story: TelegramStoryItem) {
        storyProgress = 0
        isPausedByUser = false
        isVideoBuffering = story.isVideo
        storyRemainingSeconds = story.isVideo
            ? (story.videoDurationSeconds > 0 ? story.videoDurationSeconds : 15.0)
            : photoStoryDuration
    }

    private func triggerDoubleTapHeartBurst(ring: StoryPeerRingSummary, story: TelegramStoryItem) {
        heartPopTrigger &+= 1
        withAnimation(.spring(response: 0.28, dampingFraction: 0.64)) {
            showDoubleTapHeartBurst = true
        }
        Task {
            await store.toggleStoryLike(
                posterChatId: ring.peerChatId,
                storyId: story.id,
                emoji: "❤️",
                forceSet: true
            )
            try? await Task.sleep(for: .milliseconds(720))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.22)) {
                    showDoubleTapHeartBurst = false
                }
            }
        }
    }

    /// Warms the next three stories of this ring and the first two of the next ring.
    private func prefetchUpcomingStories() {
        guard let rIdx = activeRingIndex, rIdx < store.storyRings.count else { return }
        let ring = store.storyRings[rIdx]
        var upcoming = Array(ring.stories.dropFirst(currentStoryIndex + 1).prefix(3))
        if rIdx + 1 < store.storyRings.count {
            upcoming += store.storyRings[rIdx + 1].stories.prefix(2)
        }
        store.prefetchStoryMedia(upcoming)
    }

    private func syncInitialUnreadIndex() {
        guard let ring = activeRing else { return }
        if let explicitId = store.activeStoryViewerInitialStoryId,
           let idx = ring.stories.firstIndex(where: { $0.id == explicitId })
        {
            currentStoryIndex = idx
            store.activeStoryViewerInitialStoryId = nil
        } else if let firstUnread = ring.stories.firstIndex(where: { $0.id > ring.maxReadStoryId }) {
            currentStoryIndex = firstUnread
        } else {
            currentStoryIndex = 0
        }
        if let s = currentStory {
            resetTimerForStory(s)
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
                } else {
                    storyProgress = 0
                }
            }
        }
        if let s = currentStory {
            resetTimerForStory(s)
        }
    }

    private func submitReply(ring: StoryPeerRingSummary, story: TelegramStoryItem) {
        let text = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        replyText = ""
        isReplyFieldFocused = false
        Task {
            await store.sendReplyToStory(posterChatId: ring.peerChatId, storyId: story.id, text: text)
        }
    }

    private func dismissViewer() {
        withAnimation(GramgramMotion.resolved(.spring(response: 0.28, dampingFraction: 0.88), reduceMotion: reduceMotion)) {
            isViewersDrawerOpen = false
            isShareDrawerOpen = false
            store.activeStoryViewerInitialStoryId = nil
            store.activeStoryViewerPeerId = nil
        }
    }

    private func openShareDrawer() {
        shareFilterQuery = ""
        shareCommentText = ""
        selectedShareChatIds.removeAll()
        withAnimation(GramgramMotion.resolved(.spring(response: 0.30, dampingFraction: 0.86), reduceMotion: reduceMotion)) {
            isViewersDrawerOpen = false
            isShareDrawerOpen = true
        }
    }

    private func storyShareLiquidGlassDrawer(ring: StoryPeerRingSummary, story: TelegramStoryItem) -> some View {
        let writableDialogs = store.dialogs.filter { d in
            guard store.effectivePermissions(for: d.id).canSendBasicMessages else { return false }
            let q = shareFilterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            return q.isEmpty || d.title.localizedCaseInsensitiveContains(q) || d.handle.localizedCaseInsensitiveContains(q)
        }

        return VStack(spacing: 0) {
            Spacer(minLength: 100)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Share Story")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()

                    Button {
                        Task {
                            await store.copyStoryShareLink(posterChatId: ring.peerChatId, storyId: story.id)
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
                                isShareDrawerOpen = false
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "link")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Copy Link")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
                            isShareDrawerOpen = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)

                TextField("Search chats…", text: $shareFilterQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.12))
                    )
                    .padding(.horizontal, 14)

                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(writableDialogs.prefix(40)) { d in
                            let isChosen = selectedShareChatIds.contains(d.id)
                            Button {
                                if isChosen {
                                    selectedShareChatIds.remove(d.id)
                                } else {
                                    selectedShareChatIds.insert(d.id)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    PeerAvatarView(
                                        dialog: d,
                                        avatarURL: d.avatarLocalURL,
                                        size: 34,
                                        isDecorative: true
                                    )

                                    Text(d.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)

                                    Spacer()

                                    Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(isChosen ? GramgramPalette.iMessageBlue : .white.opacity(0.45))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 230)

                HStack(spacing: 8) {
                    TextField("Add a comment…", text: $shareCommentText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(
                            Capsule().fill(Color.white.opacity(0.12))
                        )

                    Button {
                        guard !selectedShareChatIds.isEmpty, !isSendingShare else { return }
                        isSendingShare = true
                        let targets = Array(selectedShareChatIds)
                        let comment = shareCommentText
                        Task {
                            await store.shareStoryToChats(
                                posterChatId: ring.peerChatId,
                                storyId: story.id,
                                destinationChatIds: targets,
                                comment: comment
                            )
                            await MainActor.run {
                                isSendingShare = false
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.88)) {
                                    isShareDrawerOpen = false
                                }
                            }
                        }
                    } label: {
                        Text(selectedShareChatIds.isEmpty ? "Select" : "Send (\(selectedShareChatIds.count))")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 13)
                            .frame(height: 32)
                            .background(
                                Capsule().fill(selectedShareChatIds.isEmpty ? Color.white.opacity(0.18) : GramgramPalette.iMessageBlue)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedShareChatIds.isEmpty || isSendingShare)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 22,
                    bottomLeadingRadius: 24,
                    bottomTrailingRadius: 24,
                    topTrailingRadius: 22,
                    style: .continuous
                )
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
            )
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

/// `tdesktop` (`Media::Stories::View` + `Media::Streaming::Player`) progressive Story video & audio player.
private struct StoryInlineAVPlayerRepresentable: NSViewRepresentable {
    let storyKey: String
    let completedFileURL: URL?
    let streamFileId: Int32
    let expectedByteSize: Int64
    let mimeType: String
    let isPaused: Bool
    let isMuted: Bool
    let fallbackDuration: Double
    let onBufferingChanged: @MainActor (Bool) -> Void
    let onProgress: @MainActor (Double, Double) -> Void
    let onEnded: @MainActor () -> Void

    @MainActor
    final class Coordinator {
        var currentStoryKey: String?
        var lastAppliedPaused: Bool?
        var player: AVPlayer?
        var timeObserver: Any?
        var statusObservation: NSKeyValueObservation?
        var readyObservation: NSKeyValueObservation?
        var endObserver: NSObjectProtocol?
        var onBufferingChanged: @MainActor (Bool) -> Void
        var onProgress: @MainActor (Double, Double) -> Void
        var onEnded: @MainActor () -> Void
        var fallbackDuration: Double

        init(
            fallbackDuration: Double,
            onBufferingChanged: @escaping @MainActor (Bool) -> Void,
            onProgress: @escaping @MainActor (Double, Double) -> Void,
            onEnded: @escaping @MainActor () -> Void
        ) {
            self.fallbackDuration = fallbackDuration
            self.onBufferingChanged = onBufferingChanged
            self.onProgress = onProgress
            self.onEnded = onEnded
        }

        func teardown() {
            if let timeObserver, let player {
                player.removeTimeObserver(timeObserver)
            }
            timeObserver = nil
            statusObservation?.invalidate()
            statusObservation = nil
            readyObservation?.invalidate()
            readyObservation = nil
            if let endObserver {
                NotificationCenter.default.removeObserver(endObserver)
            }
            endObserver = nil
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
            currentStoryKey = nil
            lastAppliedPaused = nil
        }

        func configure(
            view: StoryAVLayerHostView,
            storyKey: String,
            completedFileURL: URL?,
            streamFileId: Int32,
            expectedByteSize: Int64,
            mimeType: String,
            isPaused: Bool,
            isMuted: Bool
        ) {
            if currentStoryKey != storyKey {
                teardown()
                currentStoryKey = storyKey
                view.playerLayer.opacity = 0

                let item: AVPlayerItem?
                if let localURL = completedFileURL,
                   FileManager.default.isReadableFile(atPath: localURL.path(percentEncoded: false))
                {
                    let localItem = AVPlayerItem(url: localURL)
                    localItem.preferredForwardBufferDuration = 2.0
                    item = localItem
                } else {
                    item = TDLibMediaStreamLoader.shared.makeStreamingPlayerItem(
                        fileId: streamFileId,
                        expectedSize: expectedByteSize,
                        mimeType: mimeType,
                        fileName: "story-\(streamFileId).mp4",
                        forwardBufferSeconds: 0.45
                    )
                }

                guard let item else { return }
                item.audioTimePitchAlgorithm = .spectral

                let newPlayer = AVPlayer(playerItem: item)
                newPlayer.automaticallyWaitsToMinimizeStalling = true
                newPlayer.isMuted = isMuted
                newPlayer.volume = 1.0
                view.playerLayer.player = newPlayer
                self.player = newPlayer

                readyObservation = view.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak view] layer, _ in
                    let ready = layer.isReadyForDisplay
                    Task { @MainActor [weak self, weak view] in
                        guard let self, let view else { return }
                        if ready {
                            CATransaction.begin()
                            CATransaction.setAnimationDuration(0.14)
                            view.playerLayer.opacity = 1
                            CATransaction.commit()
                            if self.player?.timeControlStatus == .playing {
                                self.onBufferingChanged(false)
                            }
                        }
                    }
                }

                statusObservation = newPlayer.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self, weak view] p, _ in
                    let status = p.timeControlStatus
                    Task { @MainActor [weak self, weak view] in
                        guard let self else { return }
                        let waiting = (status == .waitingToPlayAtSpecifiedRate) && (self.lastAppliedPaused != true)
                        let notDisplayedYet = (view?.playerLayer.isReadyForDisplay == false) && (self.lastAppliedPaused != true)
                        self.onBufferingChanged(waiting || notDisplayedYet)
                    }
                }

                let interval = CMTime(seconds: 1.0 / 60.0, preferredTimescale: 600)
                timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                    MainActor.assumeIsolated {
                        guard let self, let currentItem = self.player?.currentItem else { return }
                        let rawDur = CMTimeGetSeconds(currentItem.duration)
                        let dur = (rawDur.isFinite && rawDur > 0.2) ? rawDur : self.fallbackDuration
                        let cur = max(0, CMTimeGetSeconds(time))
                        if cur > 0.02 {
                            self.onBufferingChanged(false)
                        }
                        self.onProgress(cur, dur)
                    }
                }

                endObserver = NotificationCenter.default.addObserver(
                    forName: .AVPlayerItemDidPlayToEndTime,
                    object: item,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.onEnded()
                    }
                }

                lastAppliedPaused = isPaused
                if isPaused {
                    newPlayer.pause()
                } else {
                    newPlayer.play()
                }
                return
            }

            if player?.isMuted != isMuted {
                player?.isMuted = isMuted
            }
            if lastAppliedPaused != isPaused {
                lastAppliedPaused = isPaused
                if isPaused {
                    player?.pause()
                    onBufferingChanged(false)
                } else {
                    player?.play()
                }
            }
        }
    }

    final class StoryAVLayerHostView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = true
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.backgroundColor = NSColor.clear.cgColor
            layer?.addSublayer(playerLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            fallbackDuration: fallbackDuration,
            onBufferingChanged: onBufferingChanged,
            onProgress: onProgress,
            onEnded: onEnded
        )
    }

    func makeNSView(context: Context) -> StoryAVLayerHostView {
        let view = StoryAVLayerHostView()
        context.coordinator.configure(
            view: view,
            storyKey: storyKey,
            completedFileURL: completedFileURL,
            streamFileId: streamFileId,
            expectedByteSize: expectedByteSize,
            mimeType: mimeType,
            isPaused: isPaused,
            isMuted: isMuted
        )
        return view
    }

    func updateNSView(_ nsView: StoryAVLayerHostView, context: Context) {
        context.coordinator.fallbackDuration = fallbackDuration
        context.coordinator.onBufferingChanged = onBufferingChanged
        context.coordinator.onProgress = onProgress
        context.coordinator.onEnded = onEnded
        context.coordinator.configure(
            view: nsView,
            storyKey: storyKey,
            completedFileURL: completedFileURL,
            streamFileId: streamFileId,
            expectedByteSize: expectedByteSize,
            mimeType: mimeType,
            isPaused: isPaused,
            isMuted: isMuted
        )
    }

    static func dismantleNSView(_ nsView: StoryAVLayerHostView, coordinator: Coordinator) {
        coordinator.teardown()
        nsView.playerLayer.player = nil
    }
}

// MARK: - Post New Story Liquid Glass Sheet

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
    @State private var selectedSenderChatId: Int64 = 0
    @State private var eligibilityBlockReason: String?
    @State private var remainingQuotaCount: Int?
    @State private var isCheckingEligibility: Bool = true

    @State private var isFileImporterPresented: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var isPosting: Bool = false
    @State private var didPublishSuccess: Bool = false
    @State private var errorMessage: String?

    public init(store: GramgramStore) {
        self.store = store
    }

    private var selectedSenderIsChannel: Bool {
        guard let opt = senderOptions.first(where: { $0.chatId == selectedSenderChatId }) else {
            return false
        }
        return !opt.isPersonal
    }

    private var uploadProgressFraction: Double? {
        guard isPosting, let fid = store.activeStoryUploadFileId, fid != 0 else { return nil }
        let slot = store.fileSlot(for: fid)
        guard slot.state.expectedSize > 0 else { return nil }
        let activeBytes = slot.state.uploadedSize > 0 ? slot.state.uploadedSize : slot.state.downloadedSize
        return min(max(Double(activeBytes) / Double(slot.state.expectedSize), 0.02), 0.99)
    }

    private var canSubmitStory: Bool {
        selectedMediaURL != nil && !isPosting && !didPublishSuccess && eligibilityBlockReason == nil
    }

    public var body: some View {
        VStack(spacing: 14) {
            // Top bar
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(TactilePressButtonStyle())
                .messagesCircularActionGlass()

                Spacer()

                VStack(spacing: 1) {
                    Text("New Story")
                        .font(.system(size: 15, weight: .semibold))
                    if let remainingQuotaCount, eligibilityBlockReason == nil {
                        Text("\(remainingQuotaCount) stories remaining")
                            .font(.system(size: 10.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                    }
                }

                Spacer()

                Button {
                    submitStory()
                } label: {
                    HStack(spacing: 5) {
                        if isPosting {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                        } else if didPublishSuccess {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11.5, weight: .bold))
                        }
                        Text(
                            didPublishSuccess
                                ? "Posted"
                                : (isPosting
                                    ? (uploadProgressFraction.map { "\(Int($0 * 100))%" } ?? "Posting…")
                                    : "Post")
                        )
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                    }
                    .foregroundStyle(canSubmitStory || didPublishSuccess ? Color.white : GramgramPalette.tertiaryLabel)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                }
                .buttonStyle(TactilePressButtonStyle())
                .adaptiveFunctionalGlass(
                    in: Capsule(),
                    interactive: canSubmitStory,
                    tint: didPublishSuccess ? Color.green : (canSubmitStory ? GramgramPalette.iMessageBlue : nil),
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
                .disabled(!canSubmitStory)
            }

            // Eligibility warning banner (e.g. Premium required or quota limit on personal account)
            if let eligibilityBlockReason {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text(eligibilityBlockReason)
                        .font(.system(size: 12))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.orange.opacity(0.14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.7)
                        }
                }
            }

            // Media dropzone + preview + Paste button
            ZStack(alignment: .bottomTrailing) {
                Button {
                    guard !isPosting && !didPublishSuccess else { return }
                    isFileImporterPresented = true
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.primary.opacity(isDropTargeted ? 0.12 : 0.06))
                            .overlay {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(
                                        isDropTargeted ? GramgramPalette.iMessageBlue : Color.primary.opacity(0.08),
                                        style: StrokeStyle(lineWidth: isDropTargeted ? 1.8 : 0.8, dash: selectedMediaURL == nil ? [6, 4] : [])
                                    )
                            }

                        if let previewImage {
                            Image(nsImage: previewImage)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .scaleEffect(didPublishSuccess ? 0.96 : 1.0)
                        } else if let url = selectedMediaURL {
                            VStack(spacing: 8) {
                                Image(systemName: isSelectedVideo ? "video.fill" : "photo.fill")
                                    .font(.system(size: 28))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                            }
                        } else {
                            VStack(spacing: 7) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 30, weight: .medium))
                                    .foregroundStyle(GramgramPalette.iMessageBlue)
                                Text("Choose Photo or Video")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(GramgramPalette.primaryLabel)
                                Text("Click to browse, drag & drop a file, or paste a screenshot")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(GramgramPalette.secondaryLabel)
                            }
                        }

                        if isSelectedVideo && selectedMediaURL != nil && !isPosting && !didPublishSuccess {
                            VStack {
                                HStack {
                                    Label("VIDEO", systemImage: "film.fill")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(Color.black.opacity(0.62)))
                                    Spacer()
                                }
                                Spacer()
                            }
                            .padding(10)
                        }

                        if isPosting {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Color.black.opacity(0.50))

                                VStack(spacing: 10) {
                                    if let frac = uploadProgressFraction {
                                        ProgressView(value: frac, total: 1.0)
                                            .progressViewStyle(.circular)
                                            .tint(.white)
                                        Text("Uploading Story \(Int(frac * 100))%…")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .monospacedDigit()
                                    } else {
                                        ProgressView()
                                            .controlSize(.regular)
                                            .tint(.white)
                                        Text(isSelectedVideo ? "Encoding & Uploading Video…" : "Publishing to Telegram…")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                        }

                        if didPublishSuccess {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Color.black.opacity(0.48))

                                VStack(spacing: 10) {
                                    ZStack {
                                        Circle()
                                            .strokeBorder(
                                                LinearGradient(
                                                    colors: [GramgramPalette.iMessageBlue, Color.cyan, Color.green],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 3
                                            )
                                            .frame(width: 64, height: 64)

                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 42, weight: .semibold))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, GramgramPalette.iMessageBlue)
                                    }

                                    Text("Story Published")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .transition(.scale(scale: 0.72).combined(with: .opacity))
                            }
                        }
                    }
                    .frame(height: 232)
                }
                .buttonStyle(.plain)
                .dropDestination(for: URL.self) { urls, _ in
                    guard let first = urls.first else { return false }
                    ingestPickedURL(first)
                    return true
                } isTargeted: { targeted in
                    isDropTargeted = targeted
                }

                if !isPosting && !didPublishSuccess {
                    HStack(spacing: 6) {
                        if selectedMediaURL != nil {
                            Button {
                                isFileImporterPresented = true
                            } label: {
                                Label("Replace", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Color.black.opacity(0.62)))
                            }
                            .buttonStyle(TactilePressButtonStyle())
                        }

                        Button {
                            pasteFromClipboard()
                        } label: {
                            Label("Paste", systemImage: "doc.on.clipboard")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.black.opacity(0.62)))
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .keyboardShortcut("v", modifiers: [.command])
                    }
                    .padding(10)
                }
            }

            // Story options card
            VStack(spacing: 0) {
                if senderOptions.count > 1 {
                    HStack {
                        Text("Post As")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Picker("", selection: $selectedSenderChatId) {
                            ForEach(senderOptions) { opt in
                                Text(opt.title).tag(opt.chatId)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: 220)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)

                    Divider().opacity(0.4)
                }

                TextField("Add a caption…", text: $caption, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .lineLimit(1...3)
                    .padding(12)

                if !selectedSenderIsChannel {
                    Divider().opacity(0.4)

                    HStack {
                        Text("Privacy")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Picker("", selection: $privacyChoice) {
                            ForEach(StoryPrivacyChoice.allCases) { choice in
                                Text(choice.rawValue).tag(choice)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 150)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                }

                Divider().opacity(0.4)

                HStack {
                    Text("Keep Story Active")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("", selection: $activePeriodSeconds) {
                        Text("6 hours").tag(21600)
                        Text("12 hours").tag(43200)
                        Text("24 hours").tag(86400)
                        Text("48 hours").tag(172800)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 120)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

                Divider().opacity(0.4)

                HStack {
                    Text("Save to Profile")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Toggle("", isOn: $pinToProfile)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(GramgramPalette.iMessageBlue)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
            .messagesInspectorGroupCard(cornerRadius: 14)

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GramgramPalette.destructive)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 424)
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.image, .movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    ingestPickedURL(url)
                }
            case .failure(let err):
                errorMessage = err.localizedDescription
            }
        }
        .task {
            let status = await store.loadStoryPostEligibility()
            senderOptions = status.senders
            selectedSenderChatId = status.selectedChatId
            eligibilityBlockReason = status.blockReason
            remainingQuotaCount = status.remainingCount
            isCheckingEligibility = false
        }
        .onChange(of: selectedSenderChatId) { oldVal, newVal in
            guard oldVal != 0, newVal != 0, oldVal != newVal else { return }
            Task {
                let status = await store.loadStoryPostEligibility(for: newVal)
                eligibilityBlockReason = status.blockReason
                remainingQuotaCount = status.remainingCount
            }
        }
    }

    private func ingestPickedURL(_ url: URL) {
        errorMessage = nil
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let dir = caches.appendingPathComponent("Gramgram/story-picker", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased()
            let localCopy = dir.appendingPathComponent("picked-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: url, to: localCopy)

            selectedMediaURL = localCopy
            let videoExts: Set<String> = ["mp4", "mov", "m4v"]
            isSelectedVideo = videoExts.contains(ext)

            if isSelectedVideo {
                previewImage = nil
                Task {
                    let asset = AVURLAsset(url: localCopy)
                    let gen = AVAssetImageGenerator(asset: asset)
                    gen.appliesPreferredTrackTransform = true
                    gen.maximumSize = CGSize(width: 720, height: 1280)
                    if let (cgImg, _) = try? await gen.image(at: .zero) {
                        previewImage = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                    }
                }
            } else {
                previewImage = NSImage(contentsOf: localCopy)
            }
        } catch {
            errorMessage = "Could not read selected file: \(error.localizedDescription)"
        }
    }

    private func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first
        {
            ingestPickedURL(first)
            return
        }
        if let images = pb.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let img = images.first,
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let pngData = rep.representation(using: .png, properties: [:])
        {
            do {
                let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                    ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                let dir = caches.appendingPathComponent("Gramgram/story-picker", isDirectory: true)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let pastedURL = dir.appendingPathComponent("clipboard-\(UUID().uuidString).png")
                try pngData.write(to: pastedURL, options: .atomic)
                selectedMediaURL = pastedURL
                isSelectedVideo = false
                previewImage = img
                errorMessage = nil
                return
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }
        errorMessage = "Clipboard does not contain an image or video file."
    }

    private func submitStory() {
        guard let url = selectedMediaURL, !isPosting, !didPublishSuccess else { return }
        isPosting = true
        errorMessage = nil
        Task {
            do {
                try await store.postNewStory(
                    mediaURL: url,
                    caption: caption,
                    privacyEveryone: privacyChoice == .everyone,
                    privacyChoice: privacyChoice,
                    posterChatId: selectedSenderChatId != 0 ? selectedSenderChatId : nil,
                    activePeriodSeconds: activePeriodSeconds,
                    pinToProfile: pinToProfile
                )
                isPosting = false
                withAnimation(GramgramMotion.resolved(.spring(response: 0.36, dampingFraction: 0.76), reduceMotion: reduceMotion)) {
                    didPublishSuccess = true
                }
                try? await Task.sleep(for: .milliseconds(620))
                dismiss()
            } catch {
                errorMessage = (error as? TDLibError)?.message ?? error.localizedDescription
                isPosting = false
            }
        }
    }
}

// MARK: - General Composer Inline Bot Results Panel (`@gif`, `@pic`, `@vid`, `@bing`… — #3)

public struct ComposerInlineBotResultsCardView: View {
    @Bindable public var store: GramgramStore
    public let session: ComposerInlineBotSession
    public let onSelectResult: (ComposerInlineBotResultItem) -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        store: GramgramStore,
        session: ComposerInlineBotSession,
        onSelectResult: @escaping (ComposerInlineBotResultItem) -> Void
    ) {
        self.store = store
        self.session = session
        self.onSelectResult = onSelectResult
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("@\(session.botUsername)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(GramgramPalette.iMessageBlue)

                Text(session.botTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .lineLimit(1)

                Spacer()

                if store.isQueryingComposerInlineBot {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)

            if session.results.isEmpty {
                Text(store.isQueryingComposerInlineBot ? "Searching @\(session.botUsername)…" : "No results from @\(session.botUsername)")
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            } else if session.isGalleryLayout {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        ForEach(session.results) { item in
                            inlineVisualTileButton(item)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .frame(height: 98)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(session.results) { item in
                            inlineArticleRowButton(item)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
                }
                .frame(maxHeight: 210)
            }
        }
        .adaptiveFunctionalGlass(
            in: .rect(cornerRadius: 14),
            interactive: true,
            reduceTransparency: reduceTransparency,
            highContrast: contrast == .increased
        )
    }

    private func inlineVisualTileButton(_ item: ComposerInlineBotResultItem) -> some View {
        let thumbSlot = item.thumbFileId.map { store.fileSlot(for: $0) }
        let mediaSlot = item.mediaFileId.map { store.fileSlot(for: $0) }
        let bestURL = mediaSlot?.localURL ?? thumbSlot?.localURL
        let aspect = max(0.65, min(1.8, CGFloat(max(1, item.width)) / CGFloat(max(1, item.height))))

        return Button {
            onSelectResult(item)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.06))

                if let url = bestURL,
                   let img = MinithumbnailImageDecoder.cachedImage(at: url, maxPixelSize: 220) ?? NSImage(contentsOf: url)
                {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Text(item.title)
                        .font(.system(size: 18))
                }
            }
            .frame(width: 86 * aspect, height: 86)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(TactilePressButtonStyle())
    }

    private func inlineArticleRowButton(_ item: ComposerInlineBotResultItem) -> some View {
        let thumbSlot = item.thumbFileId.map { store.fileSlot(for: $0) }
        let thumbURL = thumbSlot?.localURL

        return Button {
            onSelectResult(item)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(GramgramPalette.iMessageBlue.opacity(0.12))

                    if let thumbURL,
                       let img = MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 96) ?? NSImage(contentsOf: thumbURL)
                    {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: item.kind == .audio ? "music.note" : (item.kind == .video ? "play.fill" : "link"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(GramgramPalette.iMessageBlue)
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GramgramPalette.primaryLabel)
                        .lineLimit(1)

                    if !item.subtitle.isEmpty {
                        Text(item.subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(GramgramPalette.secondaryLabel)
                            .lineLimit(1)
                    }
                }

                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
