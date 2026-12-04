import AVFoundation
import Foundation
import os
import UniformTypeIdentifiers

/// `tdesktop` (`Media::Streaming::Reader` in `media_streaming_reader.cpp`) byte-range progressive media
/// stream loader for `AVPlayer` over custom URL scheme `tgstream://file/<fileId>`.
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
        var prefetchedFileIds: Set<Int32> = []
    }

    private let stateLock = OSAllocatedUnfairLock(uncheckedState: LockState())
    private var pendingRequestsByFileId: [Int32: [AVAssetResourceLoadingRequest]] = [:]
    private var inFlightInfoFetchIds: Set<Int32> = []
    private var inFlightPartReadIds: Set<ObjectIdentifier> = []
    private var activeDownloadCursorByFileId: [Int32: (offset: Int64, limit: Int64, at: CFAbsoluteTime)] = [:]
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

    /// Warms the first `headBytes` of a video so playback starts without waiting for the first range
    /// request. Safe to call repeatedly; each file is warmed once.
    public func prefetch(fileId: Int32, headBytes: Int64 = 1_048_576) {
        guard fileId > 0 else { return }
        let (engine, firstTime): (TDLibEngine?, Bool) = stateLock.withLock { state in
            let done = state.fileSnapshots[fileId]?.isDownloadingCompleted == true
            let inserted = !done && state.prefetchedFileIds.insert(fileId).inserted
            return (state.engine, inserted)
        }
        guard firstTime, let engine else { return }
        Task {
            _ = try? await engine.send([
                "@type": "downloadFile",
                "file_id": .int(Int64(fileId)),
                "priority": 24,
                "offset": 0,
                "limit": .int(max(262_144, headBytes)),
                "synchronous": false
            ])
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
        item.preferredForwardBufferDuration = max(0.35, forwardBufferSeconds)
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

    private func hasPendingSmallMetadataProbe(for fileId: Int32, excluding candidate: AVAssetResourceLoadingRequest) -> Bool {
        guard let list = pendingRequestsByFileId[fileId] else { return false }
        for other in list where other !== candidate && !other.isFinished && !other.isCancelled {
            guard let dReq = other.dataRequest else { continue }
            if !dReq.requestsAllDataToEndOfResource && dReq.requestedLength <= 262_144 {
                return true
            }
        }
        return false
    }

    private func triggerRangeDownloadIfNeeded(
        engineRef: TDLibEngine,
        fileId: Int32,
        offset: Int64,
        limit: Int64,
        isSmallProbe: Bool,
        isCurrentlyActiveInTDLib: Bool
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        if let prev = activeDownloadCursorByFileId[fileId] {
            if prev.limit == 0 {
                // Continuous linear stream (`limit == 0`)
                if !isSmallProbe && offset >= prev.offset && (isCurrentlyActiveInTDLib || (now - prev.at) < 2.0) {
                    return
                }
            } else {
                let coveredEnd = prev.offset + prev.limit
                if offset >= prev.offset && offset + 65_536 <= coveredEnd && (now - prev.at) < 1.2 {
                    return
                }
            }
        }
        activeDownloadCursorByFileId[fileId] = (offset, limit, now)
        Task {
            _ = try? await engineRef.send([
                "@type": "downloadFile",
                "file_id": .int(Int64(fileId)),
                "priority": 32,
                "offset": .int(max(0, offset)),
                "limit": .int(max(0, limit)),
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
        let _ = forceTriggerDownload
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

        let startOffset = dataReq.currentOffset > 0 ? dataReq.currentOffset : dataReq.requestedOffset
        let totalEndOffset: Int64
        if dataReq.requestsAllDataToEndOfResource,
           let knownTotal = loadingRequest.contentInformationRequest?.contentLength ?? snapshot?.expectedSize,
           knownTotal > 0
        {
            totalEndOffset = knownTotal
        } else {
            totalEndOffset = dataReq.requestedOffset + Int64(dataReq.requestedLength)
        }
        let neededBytes = max(0, totalEndOffset - startOffset)
        if neededBytes == 0 {
            loadingRequest.finishLoading()
            return true
        }

        // Fast-path A: complete local file on disk (`isDownloadingCompleted == true`) — feed synchronously in 0.05ms.
        if snapshot?.isDownloadingCompleted == true,
           let fullURL = snapshot?.localURL,
           let fed = Self.feedBytes(from: fullURL, offset: startOffset, maxBytes: Int(min(neededBytes, 2_097_152)), into: dataReq)
        {
            if startOffset + Int64(fed) >= totalEndOffset {
                loadingRequest.finishLoading()
                return true
            }
            return false
        }

        // Progressive Streaming Path (`tdesktop` `Media::Streaming::LoaderTd`): While `is_downloading_completed == false`.
        guard let engineRef else { return false }

        let isSmallProbe = !dataReq.requestsAllDataToEndOfResource && dataReq.requestedLength <= 262_144
        let deferDownloadToSmallProbe = !isSmallProbe && hasPendingSmallMetadataProbe(for: fileId, excluding: loadingRequest)

        if !deferDownloadToSmallProbe {
            let desiredLimit: Int64 = isSmallProbe ? max(262_144, neededBytes) : 0
            triggerRangeDownloadIfNeeded(
                engineRef: engineRef,
                fileId: fileId,
                offset: startOffset,
                limit: desiredLimit,
                isSmallProbe: isSmallProbe,
                isCurrentlyActiveInTDLib: snapshot?.isDownloadingActive == true
            )
        }

        let reqIdentity = ObjectIdentifier(loadingRequest)
        guard !inFlightPartReadIds.contains(reqIdentity) else { return false }
        inFlightPartReadIds.insert(reqIdentity)

        let queryOffset = startOffset
        let maxSliceToRead = Int64(min(neededBytes, 524_288))

        Task { [weak self] in
            guard let self else { return }
            let prefixResp = try? await engineRef.send([
                "@type": "getFileDownloadedPrefixSize",
                "file_id": .int(Int64(fileId)),
                "offset": .int(queryOffset)
            ])
            let readyCount = prefixResp?["count"].int64Value ?? 0
            var fetchedChunk: Data?
            if readyCount > 0 {
                let readCount = max(1, min(readyCount, maxSliceToRead))
                if let partResp = try? await engineRef.send([
                    "@type": "readFilePart",
                    "file_id": .int(Int64(fileId)),
                    "offset": .int(queryOffset),
                    "count": .int(readCount)
                ]),
                let b64 = partResp["data"].stringValue,
                !b64.isEmpty
                {
                    fetchedChunk = Data(base64Encoded: b64)
                }
            }
            let chunkToDeliver = fetchedChunk

            self.loaderQueue.async { [weak self] in
                guard let self else { return }
                self.inFlightPartReadIds.remove(reqIdentity)
                guard !loadingRequest.isFinished && !loadingRequest.isCancelled else { return }

                if let chunk = chunkToDeliver, !chunk.isEmpty {
                    let curOff = dataReq.currentOffset > 0 ? dataReq.currentOffset : dataReq.requestedOffset
                    if curOff == queryOffset {
                        let remNeed = Int(max(0, totalEndOffset - curOff))
                        let slice = chunk.count > remNeed ? chunk.prefix(remNeed) : chunk[...]
                        if !slice.isEmpty {
                            dataReq.respond(with: Data(slice))
                        }
                        if curOff + Int64(slice.count) >= totalEndOffset {
                            loadingRequest.finishLoading()
                            // Immediately resume linear stream from offset 0 once a tail `moov` probe completes.
                            if isSmallProbe {
                                self.servicePendingRequests(for: fileId)
                            }
                            return
                        }
                        // More contiguous bytes may already be ready right behind this 512 KB chunk: pump immediately.
                        if readyCount > Int64(slice.count) {
                            _ = self.serviceSingleRequest(loadingRequest, fileId: fileId, forceTriggerDownload: false)
                        }
                    }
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
