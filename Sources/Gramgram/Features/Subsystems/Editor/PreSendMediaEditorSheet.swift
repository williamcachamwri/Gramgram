import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Native macOS Tahoe Apple Messages + Liquid Glass port of `tdesktop/Telegram/SourceFiles/boxes/send_files_box.cpp`
/// and `editor/` (`editor_crop.cpp`, `photo_editor_controls.cpp`, `editor_caption_bar.cpp`).
///
/// Supports:
/// - Compact Send Card mode (`Send Photo` / `Send N Photos` / `Send File`) with `16pt` rounded media previews,
///   floating `[⋯ | ✕]` Liquid Glass per-item pill (`Replace attachment`, `Edit Image`, `Hide with Spoiler`,
///   `Self-Destruct Timer`: `Off`, `View Once`, `3s`, `10s`, `30s`), and click-on-photo inline Crop & Rotate editor.
/// - Top-right `⋯` Liquid Glass options popover with `Add an animated effect` (`👍 👎 ❤️ 🔥 🎉 💩 🥰`),
///   `Pack into ZIP archive` (real `/usr/bin/ditto -c -k --sequesterRsrc` off `@MainActor`),
///   `Send without sound`, `Schedule message`, and `Hide with Spoiler`.
/// - Immediate staging into `~/Library/Caches/Gramgram/staged-uploads/` + Display P3 `CIContext` PNG export
///   wired to `store.sendPreparedMediaBatch(...)`.
public struct PreSendMediaEditorSheet: View {
    private enum CropCorner: CaseIterable {
        case topLeading
        case topTrailing
        case bottomLeading
        case bottomTrailing
    }

    private struct EditableAttachmentItem: Identifiable {
        let id: UUID
        var originalURL: URL
        var stagedURL: URL
        var adjustments: MediaItemAdjustments
        var hasSpoiler: Bool
        /// `nil` = Off, `0` = View Once, `> 0` = timer seconds (`3`, `10`, `30`).
        var selfDestructSeconds: Int?
        var baseImage: NSImage?
        var renderedPreviewImage: NSImage?
        var rawPixelSize: CGSize
        var byteSize: Int64

        var isRasterImage: Bool {
            MediaEditorGeometry.isRasterImageFile(stagedURL) && baseImage != nil
        }
    }

    private static let effectEmojis: [String] = ["👍", "👎", "❤️", "🔥", "🎉", "💩", "🥰"]

    private static let quickCaptionEmojis: [String] = [
        "😀", "😂", "🥰", "😎", "🤔", "😭", "🔥", "❤️",
        "👍", "👎", "🎉", "✨", "🙏", "💯", "👀", "🤝",
        "🚀", "💡", "📸", "✅", "⭐", "🥳", "🫶", "🫡"
    ]


}
