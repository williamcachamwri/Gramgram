import AppKit
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Payload used to present `PreSendMediaEditorSheet` cleanly via `.sheet(item:)` without split boolean state.
public struct MediaEditPayload: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let chatId: Int64
    public let fileURLs: [URL]
    public let initialCaption: String
    public let replyToMessageId: Int64?

    public init(
        id: UUID = UUID(),
        chatId: Int64,
        fileURLs: [URL],
        initialCaption: String = "",
        replyToMessageId: Int64? = nil
    ) {
        self.id = id
        self.chatId = chatId
        self.fileURLs = fileURLs
        self.initialCaption = initialCaption
        self.replyToMessageId = replyToMessageId
    }
}

/// Aspect-ratio constraints matching `tdesktop/Telegram/SourceFiles/editor/editor_crop.cpp`.
public enum MediaCropAspectRatio: String, CaseIterable, Identifiable, Sendable {
    case free
    case original
    case square
    case fourThree
    case sixteenNine
    case threeFour

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .free: "Free"
        case .original: "Original"
        case .square: "1 : 1"
        case .fourThree: "4 : 3"
        case .sixteenNine: "16 : 9"
        case .threeFour: "3 : 4"
        }
    }


}
