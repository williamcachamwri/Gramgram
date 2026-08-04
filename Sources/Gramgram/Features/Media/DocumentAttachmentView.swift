import AppKit
import SwiftUI

/// Compact `tdesktop`-matching byte count formatter (`34 B`, `40 B`, `118 KB`, `1.9 MB`, `1.25 GB`)
/// avoiding verbose `"34 bytes"` output from `ByteCountFormatter`.
public enum MediaCompactByteFormatter {
    public static func string(fromByteCount bytes: Int64) -> String {
        let clamped = max(0, bytes)
        if clamped < 1_024 {
            return "\(clamped) B"
        }
        if clamped < 1_024 * 1_024 {
            let kb = Double(clamped) / 1_024.0
            if kb < 10 {
                let tenths = (kb * 10).rounded() / 10
                if tenths.truncatingRemainder(dividingBy: 1) == 0 {
                    return "\(Int(tenths)) KB"
                }
                return String(format: "%.1f KB", tenths)
            }
            return "\(Int(kb.rounded())) KB"
        }
        if clamped < 1_024 * 1_024 * 1_024 {
            let mb = Double(clamped) / (1_024.0 * 1_024.0)
            let tenths = (mb * 10).rounded() / 10
            if tenths >= 100 {
                return "\(Int(tenths.rounded())) MB"
            }
            return String(format: "%.1f MB", tenths)
        }
        let gb = Double(clamped) / (1_024.0 * 1_024.0 * 1_024.0)
        return String(format: "%.2f GB", gb)
    }
}

/// Intrinsic-width layout wrapper that caps maximum proposed width (`maxWidth`) without stretching
/// narrower content out to `maxWidth` inside iMessage-style chat bubbles.
internal struct IntrinsicMaxWidthBubbleLayout: Layout {
    var maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let cappedWidth = min(proposal.width ?? maxWidth, maxWidth)
        let childSize = first.sizeThatFits(ProposedViewSize(width: cappedWidth, height: proposal.height))
        return CGSize(width: min(childSize.width, cappedWidth), height: childSize.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        first.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

/// Clean Apple Messages & Telegram Desktop–styled file attachment row (`messageDocument`) with a crisp
/// solid `40pt` circular `#0A84FF` button (`arrow.down` -> determinate circular progress ring -> `doc.fill`),
/// compact `13pt .semibold` filename + `11pt` compact byte subtitle (`34 B`, `118 KB`, `1.9 MB`),
/// intrinsic bubble sizing, and hover-only Quick Look / Show in Finder actions.
public struct DocumentAttachmentView: View {
    public let fileID: Int32?
    public let fileName: String
    public let mimeType: String
    public let totalBytes: Int64
    public let downloadedBytes: Int64
    public let isDownloading: Bool
    public let localFileURL: URL?
    public let minithumbnailData: Data?
    public var primarySlot: FileTransferSlot? = nil
    public var secondarySlot: FileTransferSlot? = nil
    public var fillsAvailableWidth: Bool = false
    public let isOutgoing: Bool
    public let onRequestDownload: (() -> Void)?
    public let onCancelDownload: (() -> Void)?

    @State private var isHovered = false
    @State private var decodedThumbImage: NSImage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        fileID: Int32? = nil,
        fileName: String,
        mimeType: String = "application/octet-stream",
        totalBytes: Int64,
        downloadedBytes: Int64 = 0,
        isDownloading: Bool = false,
        localFileURL: URL?,
        minithumbnailData: Data? = nil,
        isOutgoing: Bool = false,
        onRequestDownload: (() -> Void)? = nil,
        onCancelDownload: (() -> Void)? = nil
    ) {
        self.fileID = fileID
        self.fileName = fileName.isEmpty ? "Document" : fileName
        self.mimeType = mimeType
        self.totalBytes = max(0, totalBytes)
        self.downloadedBytes = max(0, downloadedBytes)
        self.isDownloading = isDownloading
        self.localFileURL = localFileURL
        self.minithumbnailData = minithumbnailData
        self.isOutgoing = isOutgoing
        self.onRequestDownload = onRequestDownload
        self.onCancelDownload = onCancelDownload
    }

    private var iMessageBlue: Color {
        GramgramPalette.iMessageBlue
    }

    private var resolvedLocalURL: URL? {
        localFileURL ?? primarySlot?.localURL
    }

    private var resolvedThumbURL: URL? {
        secondarySlot?.localURL
    }

    private var resolvedIsDownloading: Bool {
        isDownloading || (primarySlot?.state.isDownloadingActive == true)
    }

    private var resolvedDownloadedBytes: Int64 {
        if let slot = primarySlot, slot.state.downloadedSize > 0 {
            return slot.state.downloadedSize
        }
        return downloadedBytes
    }

    private var resolvedTotalBytes: Int64 {
        if let slot = primarySlot, slot.state.expectedSize > 0 {
            return slot.state.expectedSize
        }
        return totalBytes
    }

    private var isDownloadedOnDisk: Bool {
        resolvedLocalURL != nil
    }

    private var downloadFraction: Double {
        let total = resolvedTotalBytes
        guard total > 0 else { return resolvedIsDownloading ? 0.2 : 0 }
        return min(max(Double(resolvedDownloadedBytes) / Double(total), 0.06), 0.99)
    }

    private var extensionBadge: String {
        let ext = (fileName as NSString).pathExtension.uppercased()
        if !ext.isEmpty {
            return String(ext.prefix(4))
        }
        if mimeType.contains("pdf") { return "PDF" }
        if mimeType.contains("zip") { return "ZIP" }
        return "FILE"
    }

    private var sizeSubtitle: String {
        let total = resolvedTotalBytes
        if resolvedIsDownloading && total > 0 {
            let currentLabel = MediaCompactByteFormatter.string(fromByteCount: resolvedDownloadedBytes)
            let totalLabel = MediaCompactByteFormatter.string(fromByteCount: total)
            return "\(currentLabel) / \(totalLabel)"
        }
        if total > 0 {
            let totalLabel = MediaCompactByteFormatter.string(fromByteCount: total)
            return extensionBadge != "FILE" ? "\(totalLabel) · \(extensionBadge)" : totalLabel
        }
        return extensionBadge
    }

    private var primaryFg: Color {
        isOutgoing ? .white : GramgramPalette.primaryLabel
    }

    private var secondaryFg: Color {
        isOutgoing ? .white.opacity(0.82) : GramgramPalette.secondaryLabel
    }

    public var body: some View {
        let rowContent = HStack(spacing: 10) {
            leadingCircleButton

            VStack(alignment: .leading, spacing: 2) {
                Text(fileName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryFg)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(sizeSubtitle)
                    .font(.system(size: 11, weight: .regular).monospacedDigit())
                    .contentTransition(.numericText())
                    .foregroundStyle(secondaryFg)
                    .lineLimit(1)
            }
            .padding(.trailing, (isHovered && isDownloadedOnDisk) ? 52 : 2)
            .frame(maxWidth: fillsAvailableWidth ? .infinity : nil, alignment: .leading)
        }
        .overlay(alignment: .trailing) {
            if isHovered, let url = resolvedLocalURL {
                HStack(spacing: 2) {
                    Button("Quick Look", systemImage: "eye") {
                        MediaQuickLookCoordinator.shared.presentQuickLook(for: [url])
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(secondaryFg)
                    .frame(width: 24, height: 24)
                    .buttonStyle(.plain)
                    .help("Quick Look")

                    Button("Show in Finder", systemImage: "folder") {
                        if FileManager.default.fileExists(atPath: url.path) {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(secondaryFg)
                    .frame(width: 24, height: 24)
                    .buttonStyle(.plain)
                    .help("Show in Finder")
                }
                .transition(.opacity)
            }
        }

        Group {
            if fillsAvailableWidth {
                rowContent
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                IntrinsicMaxWidthBubbleLayout(maxWidth: 336) {
                    rowContent
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            if isHovered != hovering {
                isHovered = hovering
            }
        }
        .task(id: resolvedThumbURL ?? URL(fileURLWithPath: "/doc-\(fileID ?? 0)")) {
            if let thumbURL = resolvedThumbURL {
                guard MinithumbnailImageDecoder.cachedImage(at: thumbURL, maxPixelSize: 120) == nil else { return }
                let decoded = await MinithumbnailImageDecoder.decodeAsync(at: thumbURL, maxPixelSize: 120)
                guard !Task.isCancelled else { return }
                decodedThumbImage = decoded
            } else if decodedThumbImage == nil, let minithumbnailData,
                      MinithumbnailImageDecoder.cachedDataImage(minithumbnailData, cacheKey: "docmini-\(fileID ?? 0)") == nil
            {
                let mini = await MinithumbnailImageDecoder.decodeDataAsync(
                    minithumbnailData,
                    cacheKey: "docmini-\(fileID ?? 0)"
                )
                guard !Task.isCancelled else { return }
                decodedThumbImage = mini
            }
        }
        .onTapGesture {
            if let url = resolvedLocalURL, FileManager.default.fileExists(atPath: url.path) {
                MediaQuickLookCoordinator.shared.presentQuickLook(for: [url])
            } else if resolvedIsDownloading {
                onCancelDownload?()
            } else {
                onRequestDownload?()
            }
        }
        .contextMenu {
            if let url = resolvedLocalURL {
                Button("Quick Look", systemImage: "eye") {
                    MediaQuickLookCoordinator.shared.presentQuickLook(for: [url])
                }
                Button("Open Document", systemImage: "arrow.up.forward.app") {
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Show in Finder", systemImage: "folder") {
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                Button("Save Copy to Downloads", systemImage: "arrow.down.circle") {
                    guard FileManager.default.fileExists(atPath: url.path) else { return }
                    let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                        ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
                    try? FileManager.default.copyItem(at: url, to: downloads.appendingPathComponent(url.lastPathComponent))
                }
            } else if resolvedIsDownloading {
                Button("Cancel Download", systemImage: "xmark.circle") {
                    onCancelDownload?()
                }
            } else {
                Button("Download File", systemImage: "arrow.down.circle") {
                    onRequestDownload?()
                }
            }
        }
    }

    private var leadingCircleButton: some View {
        let warmThumb = decodedThumbImage
            ?? MinithumbnailImageDecoder.cachedImage(at: resolvedThumbURL, maxPixelSize: 120)
            ?? MinithumbnailImageDecoder.cachedDataImage(minithumbnailData, cacheKey: "docmini-\(fileID ?? 0)")
        let circleFill: Color = isOutgoing ? .white : iMessageBlue
        let glyphTint: Color = isOutgoing ? iMessageBlue : .white

        return Button {
            if let url = resolvedLocalURL, FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.open(url)
            } else if resolvedIsDownloading {
                onCancelDownload?()
            } else {
                onRequestDownload?()
            }
        } label: {
            ZStack {
                if let warmThumb {
                    Image(nsImage: warmThumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .overlay {
                            if !isDownloadedOnDisk {
                                Circle().fill(.black.opacity(0.38))
                            }
                        }
                } else {
                    Circle()
                        .fill(circleFill)
                        .frame(width: 40, height: 40)
                }

                let activeFg = (warmThumb != nil && !isDownloadedOnDisk) ? Color.white : glyphTint

                if resolvedIsDownloading {
                    ZStack {
                        Circle()
                            .stroke(activeFg.opacity(0.28), lineWidth: 2.2)
                            .frame(width: 28, height: 28)
                        Circle()
                            .trim(from: 0, to: downloadFraction)
                            .stroke(
                                activeFg,
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .frame(width: 28, height: 28)
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(activeFg)
                    }
                } else if !isDownloadedOnDisk {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(activeFg)
                        .contentTransition(.symbolEffect(.replace))
                } else if warmThumb == nil {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(glyphTint)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: isDownloadedOnDisk)
                }
            }
            .frame(width: 40, height: 40)
        }
        .buttonStyle(TactilePressButtonStyle())
        .accessibilityLabel(isDownloadedOnDisk ? "Open \(fileName)" : "Download \(fileName)")
    }
}
