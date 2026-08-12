import AppKit
import Foundation
import QuickLookUI

/// Coordinates macOS system `QLPreviewPanel` (`Space` / Quick Look) for downloaded Gramgram media and documents.
@MainActor
public final class MediaQuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    public static let shared = MediaQuickLookCoordinator()

    private var previewURLs: [URL] = []
    private var initialIndex: Int = 0

    private override init() {
        super.init()
    }

    /// Opens or refreshes macOS Quick Look for the given local file URLs.
    public func presentQuickLook(for urls: [URL], selectedIndex: Int = 0) {
        let existingURLs = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existingURLs.isEmpty else { return }

        previewURLs = existingURLs
        initialIndex = min(max(0, selectedIndex), existingURLs.count - 1)

        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = initialIndex

        if panel.isVisible {
            panel.orderFront(nil)
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    /// Toggles Quick Look for a single local file URL.
    public func toggleQuickLook(for url: URL?) {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return }
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.orderOut(nil)
        } else {
            presentQuickLook(for: [url], selectedIndex: 0)
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated public func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            previewURLs.count
        }
    }

    nonisolated public func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let matchedURL: URL? = MainActor.assumeIsolated {
            guard previewURLs.indices.contains(index) else { return nil }
            return previewURLs[index]
        }
        return matchedURL.map { $0 as NSURL }
    }
}
