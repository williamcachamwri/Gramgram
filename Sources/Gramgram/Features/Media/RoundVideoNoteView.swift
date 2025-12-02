import AppKit
import AVFoundation
import SwiftUI

/// Iconic frameless circular Telegram Video Note (`messageVideoNote`) with silent looping preview when idle,
/// click-to-unmute playback, live circular perimeter progress ring, and `1× / 1.5× / 2×` speed control.
public struct RoundVideoNoteView: View {
    public let itemID: String
    public let fileID: Int32?
    public let localVideoURL: URL?
    public let thumbnailURL: URL?
    public let minithumbnailData: Data?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public let durationSeconds: Int
    public let downloadProgress: Double?
    public let isUnviewed: Bool
    public let diameter: CGFloat
    public let onRequestDownload: (() -> Void)?

    @State private var isActiveUnmuted = false
    @State private var activePlayer: AVPlayer?
    @State private var activeProgress: Double = 0
    @State private var activeSpeed: VoicePlaybackSpeed = .normal
    @State private var progressObserverTask: Task<Void, Never>?
    @State private var endObserver: (any NSObjectProtocol)?
    @State private var pendingUnmuteAfterDownload = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public init(
        itemID: String = UUID().uuidString,
        fileID: Int32? = nil,
        localVideoURL: URL?,
        thumbnailURL: URL? = nil,
        minithumbnailData: Data? = nil,
        durationSeconds: Int,
        downloadProgress: Double? = nil,
        isUnviewed: Bool = false,
        diameter: CGFloat = 208,
        onRequestDownload: (() -> Void)? = nil
    ) {
        self.itemID = itemID
        self.fileID = fileID
        self.localVideoURL = localVideoURL
        self.thumbnailURL = thumbnailURL
        self.minithumbnailData = minithumbnailData
        self.durationSeconds = max(1, durationSeconds)
        self.downloadProgress = downloadProgress
        self.isUnviewed = isUnviewed
        self.diameter = diameter
        self.onRequestDownload = onRequestDownload
    }


}
