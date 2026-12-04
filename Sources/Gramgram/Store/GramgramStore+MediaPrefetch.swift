import Foundation

extension GramgramStore {
    /// Warms thumbnails, photos and the head of videos so upcoming stories open instantly.
    func prefetchStoryMedia(_ stories: [TelegramStoryItem]) {
        for story in stories {
            if let thumb = story.thumbnailFileId { downloadFile(fileId: thumb, priority: 24) }
            if story.isVideo, let video = story.videoFileId, video != 0 {
                if fileURL(for: video) == nil {
                    TDLibMediaStreamLoader.shared.prefetch(fileId: video, headBytes: 1_048_576)
                }
            } else if let photo = story.photoFileId {
                downloadFile(fileId: photo, priority: 22)
            }
        }
    }

    /// Warms the first unread story of the leading rings so tapping one starts at once.
    func prefetchStoryRingOpenings(limit: Int = 10) {
        var first: [TelegramStoryItem] = []
        for ring in storyRings.prefix(limit) {
            if let story = ring.stories.first(where: { $0.id > ring.maxReadStoryId }) ?? ring.stories.first {
                first.append(story)
            }
        }
        prefetchStoryMedia(first)
    }
}
