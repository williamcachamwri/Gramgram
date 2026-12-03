import AVFoundation
import Foundation
import os
import UniformTypeIdentifiers

/// 1:1 `tdesktop` (`Media::Streaming::Reader` in `media_streaming_reader.cpp`) byte-range progressive
/// media stream loader for `AVPlayer` over custom URL scheme `tgstream://file/<fileId>`.
///
/// - Serves already-downloaded contiguous prefix bytes **synchronously on `loaderQueue`** with `0` RPC round-trips.
/// - Coalesces in-flight `getFileDownloadedPrefixSize` & `downloadFile(offset:limit:priority:32)` calls per `fileId`
///   so `AVPlayer` gets smooth, uninterrupted 2 MB rolling read-ahead windows with locked CoreAudio/Video A/V sync.
public final class TDLibMediaStreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    public static let shared = TDLibMediaStreamLoader()
    public static let customScheme = "tgstream"

    /// 2 MB rolling read-ahead window matching `tdesktop`'s `kPreloadPartsAhead` (`media_streaming_reader.cpp`).
    private static let preloadAheadBytes: Int64 = 2_097_152
    private static let minChunkRequestBytes: Int64 = 786_432

    private let loaderQueue = DispatchQueue(label: "app.gramgram.tdlib.streamloader", qos: .userInteractive)

    private struct LockState {
        weak var engine: TDLibEngine?
        var fileSnapshots: [Int32: TDFileTransferState] = [:]
    }

    private let stateLock = OSAllocatedUnfairLock(uncheckedState: LockState())
    private var pendingRequestsByFileId: [Int32: [AVAssetResourceLoadingRequest]] = [:]
    private var inFlightInfoFetchIds: Set<Int32> = []
    private var inFlightPrefixQueryKeys: Set<String> = []
    private var lastDownloadTriggerByFileId: [Int32: (offset: Int64, limit: Int64, at: CFAbsoluteTime)] = [:]
    private var pollTimer: DispatchSourceTimer?

    private override init() {
        super.init()
    }

    public func bind(engine: TDLibEngine) {
        stateLock.withLock { $0.engine = engine }
    }

    public func updateFileSnapshot(_ state: TDFileTransferState) {
        stateLock.withLock {
            $0.fileSnapshots[state.fileId] = state
        }
        let fid = state.fileId
        loaderQueue.async { [weak self] in
            self?.servicePendingRequests(for: fid)
        }
    }

    /// Creates a streaming `AVPlayerItem` backed by `TDLibMediaStreamLoader` for instant A/V-synced playback.
    public func makeStreamingPlayerItem(
        fileId: Int32,
        expectedSize: Int64 = 0,
        mimeType: String = "video/mp4",
        fileName: String = "",
        forwardBufferSeconds: TimeInterval = 2.0
    ) -> AVPlayerItem? {
        guard fileId > 0 else { return nil }
        var comps = URLComponents()
        comps.scheme = Self.customScheme
        comps.host = "file"
        comps.path = "/\(fileId)"
        let ext = (fileName as NSString).pathExtension.lowercased()
        comps.queryItems = [
            URLQueryItem(name: "size", value: String(max(0, expectedSize))),
            URLQueryItem(name: "mime", value: mimeType),
            URLQueryItem(name: "ext", value: ext)
        ]
        guard let url = comps.url else { return nil }

        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: loaderQueue)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = max(1.0, forwardBufferSeconds)
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = true
        return item
    }

    // MARK: - AVAssetResourceLoaderDelegate

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url,
              url.scheme == Self.customScheme,
              let fileId = Int32(url.lastPathComponent),
              fileId > 0
        else {
            return false
        }

        var list = pendingRequestsByFileId[fileId] ?? []
        list.append(loadingRequest)
        pendingRequestsByFileId[fileId] = list
        ensurePollTimerRunning()
        _ = serviceSingleRequest(loadingRequest, fileId: fileId, forceTriggerDownload: true)
        return true
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        for (fid, var list) in pendingRequestsByFileId {
            list.removeAll { $0 === loadingRequest }
            if list.isEmpty {
                pendingRequestsByFileId.removeValue(forKey: fid)
            } else {
                pendingRequestsByFileId[fid] = list
            }
        }
        stopPollTimerIfIdle()
    }

    // MARK: - Byte-Range Servicing

    private func ensurePollTimerRunning() {
        guard pollTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: loaderQueue)
        timer.schedule(deadline: .now() + .milliseconds(35), repeating: .milliseconds(45))
        timer.setEventHandler { [weak self] in
            self?.serviceAllPendingRequests()
        }
        pollTimer = timer
        timer.resume()
    }

    private func stopPollTimerIfIdle() {
        guard pendingRequestsByFileId.isEmpty, let timer = pollTimer else { return }
        timer.cancel()
        pollTimer = nil
    }

    private func serviceAllPendingRequests() {
        let keys = Array(pendingRequestsByFileId.keys)
        for fid in keys {
            servicePendingRequests(for: fid)
        }
        stopPollTimerIfIdle()
    }

    private func servicePendingRequests(for fileId: Int32) {
        guard let current = pendingRequestsByFileId[fileId], !current.isEmpty else { return }
        var remaining: [AVAssetResourceLoadingRequest] = []
        for req in current where !req.isFinished && !req.isCancelled {
            let finished = serviceSingleRequest(req, fileId: fileId, forceTriggerDownload: false)
            if !finished && !req.isFinished && !req.isCancelled {
                remaining.append(req)
            }
        }
        if remaining.isEmpty {
            pendingRequestsByFileId.removeValue(forKey: fileId)
        } else {
            pendingRequestsByFileId[fileId] = remaining
        }
        stopPollTimerIfIdle()
    }

    private func triggerRangeDownloadIfNeeded(
        engineRef: TDLibEngine,
        fileId: Int32,
        offset: Int64,
        limit: Int64,
        force: Bool
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        if !force, let prev = lastDownloadTriggerByFileId[fileId] {
            let coveredEnd = prev.offset + prev.limit
            if offset >= prev.offset && offset + 262_144 < coveredEnd && (now - prev.at) < 0.85 {
                return
            }
        }
        lastDownloadTriggerByFileId[fileId] = (offset, limit, now)
        Task {
            _ = try? await engineRef.send([
                "@type": "downloadFile",
                "file_id": .int(Int64(fileId)),
                "priority": 32,
                "offset": .int(max(0, offset)),
                "limit": .int(max(Self.minChunkRequestBytes, limit)),
                "synchronous": false
            ])
        }
    }

    @discardableResult
    private func serviceSingleRequest(
        _ loadingRequest: AVAssetResourceLoadingRequest,
        fileId: Int32,
        forceTriggerDownload: Bool
    ) -> Bool {
        guard !loadingRequest.isFinished && !loadingRequest.isCancelled else { return true }
        let url = loadingRequest.request.url
        let queryItems = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        let querySize = queryItems.first(where: { $0.name == "size" })?.value.flatMap(Int64.init) ?? 0
        let mime = queryItems.first(where: { $0.name == "mime" })?.value ?? "video/mp4"
        let ext = queryItems.first(where: { $0.name == "ext" })?.value ?? ""

        let (engineRef, snapshot) = stateLock.withLock { ($0.engine, $0.fileSnapshots[fileId]) }

        // 1. Populate ContentInformationRequest immediately if expectedSize is known; otherwise fetch `getFile` once
        if let infoReq = loadingRequest.contentInformationRequest {
            let resolvedSize = max(snapshot?.expectedSize ?? 0, max(snapshot?.downloadedSize ?? 0, querySize))
            if resolvedSize > 0 {
                infoReq.contentLength = resolvedSize
                infoReq.isByteRangeAccessSupported = true
                infoReq.contentType = Self.resolveUTI(mime: mime, ext: ext)
            } else if let engineRef {
                if !inFlightInfoFetchIds.contains(fileId) {
                    inFlightInfoFetchIds.insert(fileId)
                    Task { [weak self] in
                        if let fileJson = try? await engineRef.send(["@type": "getFile", "file_id": .int(Int64(fileId))]),
                           let parsed = TDLibMapper.parseFile(fileJson)
                        {
                            self?.updateFileSnapshot(parsed)
                        }
                        self?.loaderQueue.async { [weak self] in
                            self?.inFlightInfoFetchIds.remove(fileId)
                        }
                    }
                }
                return false
            }
        }

        guard let dataReq = loadingRequest.dataRequest else {
            if loadingRequest.contentInformationRequest?.contentLength ?? 0 > 0 {
                loadingRequest.finishLoading()
                return true
            }
            return false
        }

        var startOffset = dataReq.currentOffset > 0 ? dataReq.currentOffset : dataReq.requestedOffset
        let totalEndOffset: Int64
        if dataReq.requestsAllDataToEndOfResource,
           let knownTotal = loadingRequest.contentInformationRequest?.contentLength ?? snapshot?.expectedSize,
           knownTotal > 0
        {
            totalEndOffset = knownTotal
        } else {
            totalEndOffset = dataReq.requestedOffset + Int64(dataReq.requestedLength)
        }
        var neededBytes = max(0, totalEndOffset - startOffset)
        if neededBytes == 0 {
            loadingRequest.finishLoading()
            return true
        }

        // Fast-path A: complete local file already on disk — feed synchronously on `loaderQueue`!
        if snapshot?.isDownloadingCompleted == true,
           let fullURL = snapshot?.localURL ?? snapshot?.partialLocalURL,
           let fed = Self.feedBytes(from: fullURL, offset: startOffset, maxBytes: Int(min(neededBytes, 2_097_152)), into: dataReq)
        {
            if startOffset + Int64(fed) >= totalEndOffset {
                loadingRequest.finishLoading()
                return true
            }
            return false
        }

        // Fast-path B: `snapshot.downloadedPrefixSize` already covers `startOffset` from offset 0 — feed synchronously with ZERO async RPC!
        if let snap = snapshot,
           let partialURL = snap.partialLocalURL,
           startOffset < snap.downloadedPrefixSize
        {
            let readyInPrefix = snap.downloadedPrefixSize - startOffset
            let toFeed = Int(min(min(readyInPrefix, neededBytes), 1_048_576))
            if toFeed > 0,
               let fed = Self.feedBytes(from: partialURL, offset: startOffset, maxBytes: toFeed, into: dataReq)
            {
                startOffset += Int64(fed)
                neededBytes = max(0, totalEndOffset - startOffset)
                if neededBytes == 0 {
                    loadingRequest.finishLoading()
                    return true
                }
                // Keep 2 MB read-ahead rolling ahead of the read cursor
                if let engineRef, snap.downloadedPrefixSize - startOffset < 524_288 {
                    triggerRangeDownloadIfNeeded(
                        engineRef: engineRef,
                        fileId: fileId,
                        offset: snap.downloadedPrefixSize,
                        limit: Self.preloadAheadBytes * 2,
                        force: false
                    )
                }
            }
        }

        // General byte-range path (e.g. `moov` atom at file tail or seek offset beyond `downloadedPrefixSize`):
        guard let engineRef else { return false }
        let chunkWindow = max(min(neededBytes + Self.preloadAheadBytes, 4_194_304), Self.minChunkRequestBytes)
        triggerRangeDownloadIfNeeded(
            engineRef: engineRef,
            fileId: fileId,
            offset: startOffset,
            limit: chunkWindow,
            force: forceTriggerDownload
        )

        let queryStartOffset = startOffset
        let prefixQueryKey = "\(fileId):\(queryStartOffset / 65_536)"
        guard !inFlightPrefixQueryKeys.contains(prefixQueryKey) else { return false }
        inFlightPrefixQueryKeys.insert(prefixQueryKey)

        Task { [weak self] in
            guard let self else { return }
            let prefixResp = try? await engineRef.send([
                "@type": "getFileDownloadedPrefixSize",
                "file_id": .int(Int64(fileId)),
                "offset": .int(queryStartOffset)
            ])
            let contiguousReady = prefixResp?["count"].int64Value ?? 0
            var fetchedLocalURL = self.stateLock.withLock { $0.fileSnapshots[fileId]?.partialLocalURL }
            if fetchedLocalURL == nil,
               let fileJson = try? await engineRef.send(["@type": "getFile", "file_id": .int(Int64(fileId))]),
               let parsed = TDLibMapper.parseFile(fileJson)
            {
                self.stateLock.withLock { $0.fileSnapshots[fileId] = parsed }
                fetchedLocalURL = parsed.partialLocalURL
            }
            let resolvedLocalURL = fetchedLocalURL

            self.loaderQueue.async { [weak self] in
                guard let self else { return }
                self.inFlightPrefixQueryKeys.remove(prefixQueryKey)
                guard !loadingRequest.isFinished && !loadingRequest.isCancelled else { return }

                if contiguousReady > 0, let resolvedLocalURL {
                    let curOff = dataReq.currentOffset > 0 ? dataReq.currentOffset : dataReq.requestedOffset
                    let consumedSinceQuery = max(0, curOff - queryStartOffset)
                    let safeAvailable = max(0, contiguousReady - consumedSinceQuery)
                    let remNeed = max(0, totalEndOffset - curOff)
                    let toRead = Int(min(min(safeAvailable, remNeed), 1_048_576))
                    if toRead > 0,
                       let fed = Self.feedBytes(from: resolvedLocalURL, offset: curOff, maxBytes: toRead, into: dataReq)
                    {
                        if curOff + Int64(fed) >= totalEndOffset {
                            loadingRequest.finishLoading()
                        } else if safeAvailable - Int64(fed) < 262_144 {
                            self.triggerRangeDownloadIfNeeded(
                                engineRef: engineRef,
                                fileId: fileId,
                                offset: curOff + Int64(fed),
                                limit: Self.preloadAheadBytes * 2,
                                force: false
                            )
                        }
                    }
                } else {
                    _ = try? await engineRef.send([
                        "@type": "downloadFile",
                        "file_id": .int(Int64(fileId)),
                        "priority": 32,
                        "offset": .int(startOffset),
                        "limit": .int(chunkWindow),
                        "synchronous": false
                    ])
                }
            }
        }

        return false
    }

    private static func feedBytes(
        from fileURL: URL,
        offset: Int64,
        maxBytes: Int,
        into dataRequest: AVAssetResourceLoadingDataRequest
    ) -> Int? {
        guard maxBytes > 0,
              let handle = try? FileHandle(forReadingFrom: fileURL)
        else {
            return nil
        }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(max(0, offset)))
            guard let data = try handle.read(upToCount: maxBytes), !data.isEmpty else {
                return nil
            }
            dataRequest.respond(with: data)
            return data.count
        } catch {
            return nil
        }
    }

    private static func resolveUTI(mime: String, ext: String) -> String {
        let lowerExt = ext.lowercased()
        if !lowerExt.isEmpty, let ut = UTType(filenameExtension: lowerExt) {
            return ut.identifier
        }
        let lowerMime = mime.lowercased()
        if lowerMime.contains("mpeg") || lowerMime.contains("mp3") {
            return UTType.mp3.identifier
        }
        if lowerMime.contains("mp4") && lowerMime.contains("audio") {
            return UTType.mpeg4Audio.identifier
        }
        if !lowerMime.isEmpty, let ut = UTType(mimeType: lowerMime) {
            return ut.identifier
        }
        return AVFileType.mp4.rawValue
    }
}
