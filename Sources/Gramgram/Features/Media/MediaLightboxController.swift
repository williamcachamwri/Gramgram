import AppKit
import Foundation
import Observation
import SwiftUI

/// Coordinates full-resolution media Lightbox presentation across chat bubbles, albums, and shared media
/// tabs. Tracks per-file `FileTransferSlot` instances directly so no chat view needs global file dictionary `.onChange` obs.
@MainActor
@Observable
public final class MediaLightboxController {
    public static let shared = MediaLightboxController()

    public private(set) var items: [MediaLightboxItem] = []
    public var selectedItemID: String?
    public var isPresented: Bool = false
    public private(set) var transientFeedbackMessage: String?

    @ObservationIgnored private var slotsByFileID: [Int32: FileTransferSlot] = [:]
    private weak var standaloneWindow: NSWindow?

    public init() {}

    public var currentIndex: Int? {
        guard let selectedItemID else { return items.indices.first }
        return items.firstIndex(where: { $0.id == selectedItemID })
    }

    public var currentItem: MediaLightboxItem? {
        guard let idx = currentIndex, items.indices.contains(idx) else { return nil }
        return items[idx]
    }

    /// Returns the per-file `FileTransferSlot` registered for `fileID`, if available.
    public func slot(for fileID: Int32?) -> FileTransferSlot? {
        guard let fileID else { return nil }
        return slotsByFileID[fileID]
    }

    /// Registers per-file `FileTransferSlot` instances so the open Lightbox observes live download completion directly.
    public func registerSlots(_ slots: [FileTransferSlot]) {
        for slot in slots {
            slotsByFileID[slot.fileId] = slot
        }
    }

    /// Presents the Lightbox with one or more media items (e.g. single photo or grouped album).
    public func present(
        items: [MediaLightboxItem],
        initialID: String? = nil,
        slots: [FileTransferSlot] = [],
        openStandaloneWindow: Bool = true
    ) {
        guard !items.isEmpty else { return }
        for slot in slots {
            slotsByFileID[slot.fileId] = slot
        }
        self.items = items
        self.selectedItemID = initialID ?? items.first?.id
        self.isPresented = true

        if openStandaloneWindow {
            presentInStandaloneMacWindow()
        }
    }

    /// Merges surrounding conversation photos/videos into the open Lightbox gallery (`P0.4`) without resetting
    /// `selectedItemID`.
    public func mergeGalleryItems(_ incoming: [MediaLightboxItem], slots: [FileTransferSlot] = []) {
        guard isPresented, !incoming.isEmpty else { return }
        for slot in slots {
            slotsByFileID[slot.fileId] = slot
        }
        var byID: [String: MediaLightboxItem] = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        for item in incoming {
            if let existing = byID[item.id] {
                var merged = item
                if merged.localFileURL == nil { merged.localFileURL = existing.localFileURL }
                byID[item.id] = merged
            } else {
                byID[item.id] = item
            }
        }
        items = byID.values.sorted { lhs, rhs in
            let lDate = lhs.timestamp ?? .distantPast
            let rDate = rhs.timestamp ?? .distantPast
            if lDate != rDate { return lDate < rDate }
            return lhs.id < rhs.id
        }
    }

    /// Updates a local file URL dynamically when TDLib finishes `downloadFile` while the Lightbox is open.
    public func updateDownloadedURL(_ url: URL, forFileID fileID: Int32) {
        for idx in items.indices where items[idx].fileID == fileID {
            items[idx].localFileURL = url
        }
    }

    public func selectPrevious() {
        guard let idx = currentIndex, idx > 0 else { return }
        selectedItemID = items[idx - 1].id
    }

    public func selectNext() {
        guard let idx = currentIndex, idx + 1 < items.count else { return }
        selectedItemID = items[idx + 1].id
    }

    public func dismiss() {
        isPresented = false
        if let window = standaloneWindow {
            window.close()
            standaloneWindow = nil
        }
    }

    private func resolvedURL(for item: MediaLightboxItem) -> URL? {
        item.localFileURL ?? slot(for: item.fileID)?.localURL
    }

    /// Copies the currently displayed image to the macOS Pasteboard (`⌘C`).
    public func copyCurrentMediaToPasteboard() {
        guard let item = currentItem else { return }
        let url = resolvedURL(for: item)
        if let image = MinithumbnailImageDecoder.loadStaticImage(at: url)
            ?? MinithumbnailImageDecoder.decode(data: item.minithumbnailData)
        {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
            showFeedback("Copied Image to Clipboard")
        } else if let url {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
            showFeedback("Copied File to Clipboard")
        }
    }

    /// Saves the currently displayed media file to the user's `~/Downloads` folder.
    public func saveCurrentMediaToDownloads() {
        guard let item = currentItem else { return }
        let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)

        if let sourceURL = resolvedURL(for: item), FileManager.default.fileExists(atPath: sourceURL.path) {
            let destination = uniqueDestinationURL(in: downloadsDir, preferredName: sourceURL.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: sourceURL, to: destination)
                showFeedback("Saved to Downloads/\(destination.lastPathComponent)")
            } catch {
                showFeedback("Could not save file: \(error.localizedDescription)")
            }
        } else if let image = MinithumbnailImageDecoder.decode(data: item.minithumbnailData),
                  let tiff = image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let pngData = bitmap.representation(using: .png, properties: [:])
        {
            let destination = uniqueDestinationURL(in: downloadsDir, preferredName: "Gramgram-Photo.png")
            try? pngData.write(to: destination, options: .atomic)
            showFeedback("Saved preview to Downloads/\(destination.lastPathComponent)")
        }
    }

    /// Reveals the local downloaded file in Finder.
    public func revealCurrentMediaInFinder() {
        guard let item = currentItem,
              let url = resolvedURL(for: item),
              FileManager.default.fileExists(atPath: url.path)
        else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Opens macOS Quick Look (`Space`) for the active Lightbox item.
    public func openQuickLook() {
        let urls = items.compactMap { resolvedURL(for: $0) }
        guard !urls.isEmpty else { return }
        let currentURL = currentItem.flatMap { resolvedURL(for: $0) }
        let idx = currentURL.flatMap { urls.firstIndex(of: $0) } ?? 0
        MediaQuickLookCoordinator.shared.presentQuickLook(for: urls, selectedIndex: idx)
    }

    private func showFeedback(_ text: String) {
        transientFeedbackMessage = text
        Task {
            try? await Task.sleep(for: .seconds(2.0))
            if transientFeedbackMessage == text {
                transientFeedbackMessage = nil
            }
        }
    }

    private func uniqueDestinationURL(in directory: URL, preferredName: String) -> URL {
        let baseName = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        var candidate = directory.appendingPathComponent(preferredName)
        var counter = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(baseName)-\(counter)" : "\(baseName)-\(counter).\(ext)"
            candidate = directory.appendingPathComponent(numbered)
            counter += 1
        }
        return candidate
    }

    private func presentInStandaloneMacWindow() {
        if let existing = standaloneWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = currentItem?.senderName.map { "Media · \($0)" } ?? "Gramgram Media Viewer"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 560, height: 420)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.center()

        let rootView = MediaLightboxWindowView(controller: self)
        window.contentView = NSHostingView(rootView: rootView)
        standaloneWindow = window
        window.makeKeyAndOrderFront(nil)
    }
}
