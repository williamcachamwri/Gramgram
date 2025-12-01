import SwiftUI

/// Legacy avatar palette enum retained for backwards compatibility during workspace migration.
public enum AvatarPalette: String, Codable, CaseIterable, Hashable, Sendable {
    case cerulean
    case sapphire
    case teal
    case indigo
    case coral
    case amber
    case emerald
    case slate
}

/// Backwards-compatible wrapper around `PeerAvatarView` for legacy monogram call sites.
public struct AvatarBadgeView: View {
    public let initials: String
    public let symbolName: String?
    public let palette: AvatarPalette
    public let size: CGFloat
    public let showsOnlineDot: Bool
    public let avatarURL: URL?
    public let specialKind: PeerAvatarSpecialKind

    public init(
        initials: String,
        symbolName: String? = nil,
        palette: AvatarPalette,
        size: CGFloat = 36,
        showsOnlineDot: Bool = false,
        avatarURL: URL? = nil,
        specialKind: PeerAvatarSpecialKind = .none
    ) {
        self.initials = initials
        self.symbolName = symbolName
        self.palette = palette
        self.size = size
        self.showsOnlineDot = showsOnlineDot
        self.avatarURL = avatarURL
        self.specialKind = specialKind
    }

    public var body: some View {
        PeerAvatarView(
            peerID: Int64(TelegramPeerColor(avatarPalette: palette).rawValue),
            title: initials,
            avatarURL: avatarURL,
            size: size,
            isOnline: showsOnlineDot,
            specialKind: specialKind,
            overridePalette: palette == .slate ? nil : TelegramPeerColor(avatarPalette: palette),
            customSymbolName: symbolName,
            specialKindFallback: palette == .slate && symbolName == "archivebox.fill" ? .archivedChats : specialKind
        )
    }
}

extension PeerAvatarView {
    fileprivate init(
        peerID: Int64,
        title: String,
        avatarURL: URL?,
        size: CGFloat,
        isOnline: Bool,
        specialKind: PeerAvatarSpecialKind,
        overridePalette: TelegramPeerColor?,
        customSymbolName: String?,
        specialKindFallback: PeerAvatarSpecialKind
    ) {
        self.init(
            peerID: peerID,
            title: title,
            avatarURL: avatarURL,
            size: size,
            isOnline: isOnline,
            specialKind: specialKindFallback,
            overridePalette: overridePalette,
            customSymbolName: customSymbolName
        )
    }
}
