import AppKit
import Foundation
import Observation
import SwiftUI

/// Coordinates full-resolution media Lightbox presentation across chat bubbles, albums, and shared media tabs.
/// Tracks per-file `FileTransferSlot` instances directly so no chat view needs global file dictionary `.onChange` observers.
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

    /// Merges surrounding conversation photos/videos into the open Lightbox gallery (`P0.4`) without resetting `selectedItemID`.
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

}
