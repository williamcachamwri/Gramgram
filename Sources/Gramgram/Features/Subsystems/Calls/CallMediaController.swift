import AppKit
@preconcurrency import AVFoundation
@preconcurrency import CoreMedia
@preconcurrency import CoreVideo
import Foundation
import Observation
import QuartzCore
import SwiftUI
import Synchronization

#if canImport(CTgCallsBridge)
import CTgCallsBridge
#endif

// MARK: - Zero-Copy Hardware Video Stream Pipe & NSViewRepresentable

/// Thread-safe pipe routing incoming/outgoing WebRTC `CVPixelBuffer` frames directly onto `AVSampleBufferDisplayLayer`.
public final class CallVideoStreamPipe: Sendable {
    private struct State: @unchecked Sendable {
        var layers: [WeakLayer] = []
        var formatDesc: CMVideoFormatDescription?
        var lastWidth: Int = 0
        var lastHeight: Int = 0
        var lastPixelFormat: OSType = 0
        var hasDeliveredFirstFrame = false
    }

    private struct WeakLayer: @unchecked Sendable {
        weak var host: CallVideoLayerNSView?
    }

    private let mutex = Mutex(State())
    public let onFirstFrame: (@Sendable () -> Void)?

    public init(onFirstFrame: (@Sendable () -> Void)? = nil) {
        self.onFirstFrame = onFirstFrame
    }

    @MainActor
    func attach(_ view: CallVideoLayerNSView) {
        mutex.withLock { state in
            state.layers.removeAll { $0.host == nil || $0.host === view }
            state.layers.append(WeakLayer(host: view))
        }
    }

    @MainActor
    func detach(_ view: CallVideoLayerNSView) {
        mutex.withLock { state in
            state.layers.removeAll { $0.host == nil || $0.host === view }
        }
    }

    public func reset() {
        let targets = mutex.withLock { state -> [CallVideoLayerNSView] in
            state.hasDeliveredFirstFrame = false
            state.formatDesc = nil
            state.lastWidth = 0
            state.lastHeight = 0
            state.lastPixelFormat = 0
            state.layers.removeAll { $0.host == nil }
            return state.layers.compactMap(\.host)
        }
        Task { @MainActor in
            for target in targets {
                target.flush()
            }
        }
    }

    private struct EnqueueSnapshot: @unchecked Sendable {
        let desc: CMVideoFormatDescription?
        let targets: [CallVideoLayerNSView]
        let fireFirst: Bool
    }

    public func enqueue(pixelBuffer: CVPixelBuffer, rotationDegrees: Int32) {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        guard width > 0, height > 0 else { return }

        let snap = mutex.withLock { state -> EnqueueSnapshot in
            state.layers.removeAll { $0.host == nil }
            let wasFirst = !state.hasDeliveredFirstFrame
            state.hasDeliveredFirstFrame = true
            guard !state.layers.isEmpty else {
                return EnqueueSnapshot(desc: nil, targets: [], fireFirst: wasFirst)
            }

            if state.formatDesc == nil || state.lastWidth != width || state.lastHeight != height || state.lastPixelFormat != format {
                var newDesc: CMVideoFormatDescription?
                if CMVideoFormatDescriptionCreateForImageBuffer(
                    allocator: kCFAllocatorDefault,
                    imageBuffer: pixelBuffer,
                    formatDescriptionOut: &newDesc
                ) == noErr {
                    state.formatDesc = newDesc
                    state.lastWidth = width
                    state.lastHeight = height
                    state.lastPixelFormat = format
                }
            }
            return EnqueueSnapshot(desc: state.formatDesc, targets: state.layers.compactMap(\.host), fireFirst: wasFirst)
        }

        if snap.fireFirst {
            onFirstFrame?()
        }
        guard let desc = snap.desc, !snap.targets.isEmpty else { return }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sb: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: desc,
            sampleTiming: &timing,
            sampleBufferOut: &sb
        )
        guard status == noErr, let sampleBuffer = sb else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0
        {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        for target in snap.targets {
            target.enqueueSampleBuffer(sampleBuffer, rotationDegrees: rotationDegrees, sourceSize: CGSize(width: width, height: height))
        }
    }
}

public final class CallVideoLayerNSView: NSView, @unchecked Sendable {
    // Video must not swallow drags: the floating call window moves when dragged over the picture.
    public override var mouseDownCanMoveWindow: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    let displayLayer = AVSampleBufferDisplayLayer()
    nonisolated(unsafe) let videoRenderer: AVSampleBufferVideoRenderer
    var isMirrored: Bool = false {
        didSet {
            if oldValue != isMirrored { needsLayout = true }
        }
    }
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill {
        didSet {
            if displayLayer.videoGravity != videoGravity {
                displayLayer.videoGravity = videoGravity
            }
        }
    }

    private let transformMutex = Mutex<(rotation: Int32, sourceSize: CGSize)>((0, .zero))

    override public init(frame frameRect: NSRect) {
        self.videoRenderer = displayLayer.sampleBufferRenderer
        super.init(frame: frameRect)
        wantsLayer = true
        let root = CALayer()
        root.masksToBounds = true
        root.backgroundColor = NSColor.black.cgColor
        self.layer = root

        displayLayer.videoGravity = .resizeAspectFill
        root.addSublayer(displayLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func flush() {
        videoRenderer.flush(removingDisplayedImage: true)
    }

    nonisolated func enqueueSampleBuffer(_ sb: CMSampleBuffer, rotationDegrees: Int32, sourceSize: CGSize) {
        if videoRenderer.status == .failed {
            videoRenderer.flush()
        }
        videoRenderer.enqueue(sb)
        let changed = transformMutex.withLock { prev -> Bool in
            if prev.rotation != rotationDegrees || prev.sourceSize != sourceSize {
                prev = (rotationDegrees, sourceSize)
                return true
            }
            return false
        }
        if changed {
            Task { @MainActor [weak self] in
                self?.needsLayout = true
            }
        }
    }

    override public func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let b = bounds
        let (rot, _) = transformMutex.withLock { $0 }
        let normalizedRot = ((Int(rot) % 360) + 360) % 360
        let quarterTurn = (normalizedRot == 90 || normalizedRot == 270)

        displayLayer.bounds = quarterTurn
            ? CGRect(x: 0, y: 0, width: b.height, height: b.width)
            : CGRect(x: 0, y: 0, width: b.width, height: b.height)
        displayLayer.position = CGPoint(x: b.midX, y: b.midY)

        var transform = CATransform3DIdentity
        if isMirrored {
            transform = CATransform3DScale(transform, -1, 1, 1)
        }
        if normalizedRot != 0 {
            let radians = -CGFloat(normalizedRot) * .pi / 180.0
            transform = CATransform3DRotate(transform, radians, 0, 0, 1)
        }
        displayLayer.transform = transform

        CATransaction.commit()
    }
}

public struct CallPixelBufferView: NSViewRepresentable {
    public let pipe: CallVideoStreamPipe
    public var mirrored: Bool = false
    public var gravity: AVLayerVideoGravity = .resizeAspectFill

    public init(pipe: CallVideoStreamPipe, mirrored: Bool = false, gravity: AVLayerVideoGravity = .resizeAspectFill) {
        self.pipe = pipe
        self.mirrored = mirrored
        self.gravity = gravity
    }

    public func makeNSView(context: Context) -> CallVideoLayerNSView {
        let view = CallVideoLayerNSView()
        view.isMirrored = mirrored
        view.videoGravity = gravity
        pipe.attach(view)
        return view
    }

    public func updateNSView(_ nsView: CallVideoLayerNSView, context: Context) {
        nsView.isMirrored = mirrored
        nsView.videoGravity = gravity
        pipe.attach(nsView)
    }

    public static func dismantleNSView(_ nsView: CallVideoLayerNSView, coordinator: ()) {
        nsView.flush()
    }
}

// MARK: - Audio Device Models & Group Video Channel Spec

public struct CallAudioDeviceItem: Identifiable, Hashable, Sendable {
    public let uid: String
    public let name: String
    public let isInput: Bool
    public let isDefault: Bool

    public var id: String { "\(isInput ? "in" : "out"):\(uid)" }
}

public struct GroupVideoSourceGroupSpec: Hashable, Sendable {
    public let semantics: String
    public let sourceIds: [UInt32]
}

public struct GroupParticipantVideoSpec: Hashable, Sendable {
    public let endpointId: String
    public let audioSsrc: UInt32
    public let userId: Int64
    public let sourceGroups: [GroupVideoSourceGroupSpec]
}

// MARK: - Live Call Media Controller (Direct & Group Calls)

@MainActor
@Observable
public final class CallMediaController {
    public static let shared = CallMediaController()

    public enum TransportState: Equatable, Sendable {
        case idle
        case connecting
        case established
        case reconnecting
        case failed
    }

    // Direct call live state
    public private(set) var activeCallId: Int32?
    public private(set) var transportState: TransportState = .idle
    public private(set) var signalBars: Int = 4
    public private(set) var micAudioLevel: Float = 0
    public private(set) var isRemoteAudioMuted: Bool = false
    public private(set) var isRemoteVideoActive: Bool = false
    public private(set) var isOutgoingCameraActive: Bool = false
    public private(set) var isOutgoingScreenShare: Bool = false
    public private(set) var hasRemoteVideoFrame: Bool = false
    public private(set) var hasLocalVideoFrame: Bool = false

    // Group call live state
    public private(set) var activeGroupCallId: Int32?
    public private(set) var isGroupCallJoinedAudio: Bool = false
    public private(set) var isGroupCallConnecting: Bool = false
    public private(set) var isGroupCallConnected: Bool = false
    public private(set) var isGroupCallMuted: Bool = true
    public private(set) var isGroupNoiseSuppressionEnabled: Bool = true
    public private(set) var isGroupCameraOn: Bool = false
    public private(set) var isGroupScreenSharing: Bool = false
    public private(set) var localGroupAudioSsrc: UInt32 = 0
    public private(set) var groupAudioLevelsBySsrc: [UInt32: Float] = [:]
    public private(set) var hasLocalGroupVideoFrame: Bool = false
    public private(set) var activeGroupVideoEndpoints: Set<String> = []

    // CoreAudio devices
    public private(set) var inputDevices: [CallAudioDeviceItem] = []
    public private(set) var outputDevices: [CallAudioDeviceItem] = []
    public private(set) var selectedInputUID: String {
        didSet { UserDefaults.standard.set(selectedInputUID, forKey: "gramgram.call.inputDeviceUID") }
    }
    public private(set) var selectedOutputUID: String {
        didSet { UserDefaults.standard.set(selectedOutputUID, forKey: "gramgram.call.outputDeviceUID") }
    }

    @ObservationIgnored public private(set) lazy var remoteVideoPipe = CallVideoStreamPipe { [weak self] in
        Task { @MainActor [weak self] in
            self?.hasRemoteVideoFrame = true
        }
    }

    @ObservationIgnored public private(set) lazy var localVideoPipe = CallVideoStreamPipe { [weak self] in
        Task { @MainActor [weak self] in
            self?.hasLocalVideoFrame = true
        }
    }

    @ObservationIgnored public private(set) lazy var localGroupVideoPipe = CallVideoStreamPipe { [weak self] in
        Task { @MainActor [weak self] in
            self?.hasLocalGroupVideoFrame = true
        }
    }

    @ObservationIgnored private var groupVideoPipesByEndpoint: [String: CallVideoStreamPipe] = [:]
    @ObservationIgnored private var pendingSignalingByCallId: [Int32: [Data]] = [:]

    #if canImport(CTgCallsBridge)
    @ObservationIgnored private var callHandle: GGCallRef?
    @ObservationIgnored private var callContextPtr: UnsafeMutableRawPointer?
    @ObservationIgnored private var groupHandle: GGGroupCallRef?
    @ObservationIgnored private var groupContextPtr: UnsafeMutableRawPointer?
    #endif

    private init() {
        self.selectedInputUID = UserDefaults.standard.string(forKey: "gramgram.call.inputDeviceUID") ?? ""
        self.selectedOutputUID = UserDefaults.standard.string(forKey: "gramgram.call.outputDeviceUID") ?? ""
        refreshAudioDevices()
    }

    // MARK: - Protocol Capabilities

    public static var maxProtocolLayer: Int32 {
        #if canImport(CTgCallsBridge)
        let layer = gg_tgcalls_max_layer()
        return layer > 0 ? layer : 92
        #else
        return 92
        #endif
    }

    public static var libraryVersions: [String] {
        #if canImport(CTgCallsBridge)
        let count = gg_tgcalls_version_count()
        guard count > 0 else { return ["4.0.0"] }
        var list: [String] = []
        list.reserveCapacity(Int(count))
        for idx in 0..<count {
            if let cStr = gg_tgcalls_version_at(idx) {
                list.append(String(cString: cStr))
            }
        }
        return list.isEmpty ? ["4.0.0"] : list
        #else
        return ["4.0.0"]
        #endif
    }

    // MARK: - Audio Devices

    public func refreshAudioDevices() {
        #if canImport(CTgCallsBridge)
        var raw = [GGAudioDeviceInfo](repeating: GGAudioDeviceInfo(), count: 32)
        let written = raw.withUnsafeMutableBufferPointer { buf in
            gg_tgcalls_list_audio_devices(buf.baseAddress!, Int32(buf.count))
        }
        var inputs: [CallAudioDeviceItem] = []
        var outputs: [CallAudioDeviceItem] = []
        for idx in 0..<Int(max(0, written)) {
            let item = raw[idx]
            let uid = withUnsafePointer(to: item.uid) {
                $0.withMemoryRebound(to: CChar.self, capacity: 128) { String(cString: $0) }
            }
            let name = withUnsafePointer(to: item.name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 128) { String(cString: $0) }
            }
            guard !uid.isEmpty else { continue }
            let mapped = CallAudioDeviceItem(uid: uid, name: name, isInput: item.isInput, isDefault: item.isDefault)
            if item.isInput {
                inputs.append(mapped)
            } else {
                outputs.append(mapped)
            }
        }
        inputDevices = inputs
        outputDevices = outputs
        #endif
    }

    public func selectInputDevice(uid: String) {
        selectedInputUID = uid
        applySelectedAudioDevices()
    }

    public func selectOutputDevice(uid: String) {
        selectedOutputUID = uid
        applySelectedAudioDevices()
    }

    private func applySelectedAudioDevices() {
        #if canImport(CTgCallsBridge)
        let inUid = selectedInputUID.isEmpty ? nil : selectedInputUID
        let outUid = selectedOutputUID.isEmpty ? nil : selectedOutputUID
        if let callHandle {
            inUid.withOptionalCString { inPtr in
                outUid.withOptionalCString { outPtr in
                    gg_call_set_audio_devices(callHandle, inPtr, outPtr)
                }
            }
        }
        if let groupHandle {
            inUid.withOptionalCString { inPtr in
                outUid.withOptionalCString { outPtr in
                    gg_group_call_set_audio_devices(groupHandle, inPtr, outPtr)
                }
            }
        }
        #endif
    }

    // MARK: - Direct Call Transport

    /// Built outside the main-actor class so the C callbacks stay nonisolated: libtgcalls invokes them from its own threads.
    private nonisolated static func makeDirectCallbacks(_ rawCtx: UnsafeMutableRawPointer) -> GGCallCallbacks {
        return GGCallCallbacks(
            context: rawCtx,
            onStateUpdated: { ctx, rawState in
                guard let ctx else { return }
                let box = Unmanaged<DirectCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.handleState(rawState)
            },
            onSignalBarsUpdated: { ctx, bars in
                guard let ctx else { return }
                let box = Unmanaged<DirectCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.handleBars(Int(bars))
            },
            onAudioLevelUpdated: { ctx, level in
                guard let ctx else { return }
                let box = Unmanaged<DirectCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.handleLevel(level)
            },
            onRemoteMediaStateUpdated: { ctx, audioState, videoState in
                guard let ctx else { return }
                let box = Unmanaged<DirectCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.handleRemoteMedia(audioState: audioState, videoState: videoState)
            },
            onSignalingDataEmitted: { ctx, ptr, len in
                guard let ctx, len > 0 else { return }
                let data = Data(bytes: ptr, count: Int(len))
                let box = Unmanaged<DirectCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.sendSignaling(box.callId, data)
            },
            onVideoFrame: { ctx, pixelBuffer, rot, isLocal in
                guard let ctx else { return }
                let box = Unmanaged<DirectCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                if isLocal {
                    box.localPipe.enqueue(pixelBuffer: pixelBuffer, rotationDegrees: rot)
                } else {
                    box.remotePipe.enqueue(pixelBuffer: pixelBuffer, rotationDegrees: rot)
                }
            }
        )
    }

    /// Built outside the main-actor class so the C callbacks stay nonisolated: libtgcalls invokes them from its own threads.
    private nonisolated static func makeGroupCallbacks(_ rawCtx: UnsafeMutableRawPointer) -> GGGroupCallCallbacks {
        return GGGroupCallCallbacks(
            context: rawCtx,
            onJoinPayload: { ctx, ssrc, jsonPtr in
                guard let ctx else { return }
                let str = String(cString: jsonPtr)
                let box = Unmanaged<GroupCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.deliverJoinPayload(ssrc: ssrc, json: str)
            },
            onNetworkStateUpdated: { ctx, connected, _ in
                guard let ctx else { return }
                let box = Unmanaged<GroupCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.handleNetworkState(connected: connected)
            },
            onAudioLevelsUpdated: { ctx, ssrcsPtr, levelsPtr, _, count in
                guard let ctx, count > 0 else { return }
                var pairs: [(UInt32, Float)] = []
                pairs.reserveCapacity(Int(count))
                for idx in 0..<Int(count) {
                    pairs.append((ssrcsPtr[idx], levelsPtr[idx]))
                }
                let box = Unmanaged<GroupCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                box.handleLevels(pairs)
            },
            onVideoFrame: { ctx, endpointPtr, pb, rot, isLocal in
                guard let ctx else { return }
                let box = Unmanaged<GroupCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
                if isLocal {
                    box.localPipe.enqueue(pixelBuffer: pb, rotationDegrees: rot)
                } else {
                    let ep = String(cString: endpointPtr)
                    box.routeRemoteVideo(endpointId: ep, pixelBuffer: pb, rotation: rot)
                }
            }
        )
    }


    public func startDirectCall(
        callId: Int32,
        isOutgoing: Bool,
        startWithVideo: Bool,
        isMuted: Bool,
        stateReadyJson: TDJSON,
        sendSignaling: @escaping @Sendable (Int32, Data) -> Void,
        onFatalFailure: @escaping @Sendable (Int32) -> Void
    ) {
        #if canImport(CTgCallsBridge)
        if activeCallId == callId, callHandle != nil {
            return
        }
        stopDirectCall()
        refreshAudioDevices()

        guard let keyB64 = stateReadyJson["encryption_key"].stringValue,
              let keyData = Data(base64Encoded: keyB64),
              keyData.count == 256
        else {
            transportState = .failed
            onFatalFailure(callId)
            return
        }

        let allowP2P = stateReadyJson["allow_p2p"].boolValue ?? true
        let customParams = stateReadyJson["custom_parameters"].stringValue ?? ""
        let proto = stateReadyJson["protocol"]
        let maxLayer = proto["max_layer"].int32Value ?? Self.maxProtocolLayer
        let remoteVersions = proto["library_versions"].arrayValue?.compactMap(\.stringValue) ?? []
        let supported = Set(Self.libraryVersions)
        let negotiatedVersion = remoteVersions.first(where: { supported.contains($0) })
            ?? Self.libraryVersions.first
            ?? "4.0.0"

        var initTimeout = 30.0
        var recvTimeout = 10.0
        if let cfgStr = stateReadyJson["config"].stringValue,
           let cfgJson = TDJSON.parse(utf8String: cfgStr)
        {
            if let it = cfgJson["call_connect_timeout_ms"].doubleValue, it > 0 { initTimeout = it / 1000.0 }
            if let rt = cfgJson["call_packet_timeout_ms"].doubleValue, rt > 0 { recvTimeout = rt / 1000.0 }
        }

        let serversJson = stateReadyJson["servers"].arrayValue ?? []
        let parsedServers = Self.buildEndpointsAndRtcServers(from: serversJson)

        activeCallId = callId
        transportState = .connecting
        signalBars = 4
        micAudioLevel = 0
        isRemoteAudioMuted = false
        isRemoteVideoActive = false
        isOutgoingCameraActive = startWithVideo
        isOutgoingScreenShare = false
        hasRemoteVideoFrame = false
        hasLocalVideoFrame = false
        remoteVideoPipe.reset()
        localVideoPipe.reset()

        let remotePipe = self.remoteVideoPipe
        let localPipe = self.localVideoPipe
        let box = DirectCallbackBox(
            callId: callId,
            remotePipe: remotePipe,
            localPipe: localPipe,
            sendSignaling: sendSignaling,
            onFatalFailure: onFatalFailure
        )
        let rawCtx = Unmanaged.passRetained(box).toOpaque()
        self.callContextPtr = rawCtx

        let cbs = Self.makeDirectCallbacks(rawCtx)

        let inUid = selectedInputUID.isEmpty ? nil : selectedInputUID
        let outUid = selectedOutputUID.isEmpty ? nil : selectedOutputUID

        let createdHandle: GGCallRef? = keyData.withUnsafeBytes { keyRaw in
            guard let keyPtr = keyRaw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return negotiatedVersion.withCString { verPtr in
                customParams.withCString { customPtr in
                    inUid.withOptionalCString { inPtr in
                        outUid.withOptionalCString { outPtr in
                            Self.withMarshaledServers(parsedServers) { epPtr, epCount, srvPtr, srvCount in
                                var params = GGCallStartParams(
                                    version: verPtr,
                                    maxApiLayer: maxLayer,
                                    allowP2P: allowP2P,
                                    allowTCP: false,
                                    isOutgoing: isOutgoing,
                                    startWithVideo: startWithVideo,
                                    isMuted: isMuted,
                                    initTimeout: initTimeout,
                                    receiveTimeout: recvTimeout,
                                    encryptionKey: keyPtr,
                                    customParameters: customPtr,
                                    inputDeviceUID: inPtr,
                                    outputDeviceUID: outPtr,
                                    cameraDeviceId: nil,
                                    endpoints: epPtr,
                                    endpointCount: epCount,
                                    rtcServers: srvPtr,
                                    rtcServerCount: srvCount
                                )
                                return gg_call_create(&params, cbs)
                            }
                        }
                    }
                }
            }
        }

        guard let createdHandle else {
            Unmanaged<DirectCallbackBox>.fromOpaque(rawCtx).release()
            self.callContextPtr = nil
            self.activeCallId = nil
            self.transportState = .failed
            onFatalFailure(callId)
            return
        }

        self.callHandle = createdHandle

        if let queued = pendingSignalingByCallId.removeValue(forKey: callId) {
            for packet in queued {
                packet.withUnsafeBytes { raw in
                    if let base = raw.bindMemory(to: UInt8.self).baseAddress {
                        gg_call_receive_signaling(createdHandle, base, Int32(packet.count))
                    }
                }
            }
        }
        #endif
    }

    public func receiveSignalingData(callId: Int32, data: Data) {
        guard !data.isEmpty else { return }
        #if canImport(CTgCallsBridge)
        if activeCallId == callId, let callHandle {
            data.withUnsafeBytes { raw in
                if let base = raw.bindMemory(to: UInt8.self).baseAddress {
                    gg_call_receive_signaling(callHandle, base, Int32(data.count))
                }
            }
        } else {
            pendingSignalingByCallId[callId, default: []].append(data)
        }
        #endif
    }

    public func setMuted(_ muted: Bool) {
        if muted { micAudioLevel = 0 }
        #if canImport(CTgCallsBridge)
        if let callHandle {
            gg_call_set_muted(callHandle, muted)
        }
        #endif
    }

    public func setSpeakerMuted(_ muted: Bool) {
        #if canImport(CTgCallsBridge)
        if let callHandle {
            gg_call_set_speaker_muted(callHandle, muted)
        }
        #endif
    }

    public func setVideoEnabled(_ enabled: Bool, isScreencast: Bool = false) {
        #if canImport(CTgCallsBridge)
        guard let callHandle else { return }
        gg_call_set_video_enabled(callHandle, enabled, isScreencast, nil)
        if enabled {
            isOutgoingCameraActive = !isScreencast
            isOutgoingScreenShare = isScreencast
        } else {
            isOutgoingCameraActive = false
            isOutgoingScreenShare = false
            hasLocalVideoFrame = false
            localVideoPipe.reset()
        }
        #endif
    }

    public func stopDirectCall() {
        #if canImport(CTgCallsBridge)
        if let handle = callHandle {
            callHandle = nil
            gg_call_destroy(handle)
        }
        if let ctx = callContextPtr {
            callContextPtr = nil
            Unmanaged<DirectCallbackBox>.fromOpaque(ctx).release()
        }
        #endif
        if let id = activeCallId {
            pendingSignalingByCallId.removeValue(forKey: id)
        }
        activeCallId = nil
        transportState = .idle
        signalBars = 4
        micAudioLevel = 0
        isRemoteAudioMuted = false
        isRemoteVideoActive = false
        isOutgoingCameraActive = false
        isOutgoingScreenShare = false
        hasRemoteVideoFrame = false
        hasLocalVideoFrame = false
        remoteVideoPipe.reset()
        localVideoPipe.reset()
    }

    // MARK: - Group Call Transport (`tgcalls::GroupInstanceCustomImpl`)

    public func groupVideoPipe(for endpointId: String) -> CallVideoStreamPipe {
        if let existing = groupVideoPipesByEndpoint[endpointId] {
            return existing
        }
        let ep = endpointId
        let created = CallVideoStreamPipe { [weak self] in
            Task { @MainActor [weak self] in
                self?.activeGroupVideoEndpoints.insert(ep)
            }
        }
        groupVideoPipesByEndpoint[endpointId] = created
        return created
    }

    public func joinGroupCallAudio(
        groupCallId: Int32,
        startMuted: Bool,
        performJoinRPC: @escaping @MainActor (UInt32, String) async throws -> String
    ) async throws {
        #if canImport(CTgCallsBridge)
        leaveGroupCallAudio()
        refreshAudioDevices()

        activeGroupCallId = groupCallId
        isGroupCallConnecting = true
        isGroupCallConnected = false
        isGroupCallMuted = startMuted
        isGroupCameraOn = false
        isGroupScreenSharing = false
        hasLocalGroupVideoFrame = false
        groupAudioLevelsBySsrc.removeAll()
        activeGroupVideoEndpoints.removeAll()

        let localPipe = self.localGroupVideoPipe
        let box = GroupCallbackBox(groupCallId: groupCallId, localPipe: localPipe)
        let rawCtx = Unmanaged.passRetained(box).toOpaque()
        self.groupContextPtr = rawCtx

        let cbs = Self.makeGroupCallbacks(rawCtx)

        let inUid = selectedInputUID.isEmpty ? nil : selectedInputUID
        let outUid = selectedOutputUID.isEmpty ? nil : selectedOutputUID
        let created = inUid.withOptionalCString { inPtr in
            outUid.withOptionalCString { outPtr in
                gg_group_call_create(startMuted, isGroupNoiseSuppressionEnabled, inPtr, outPtr, cbs)
            }
        }
        guard let created else {
            Unmanaged<GroupCallbackBox>.fromOpaque(rawCtx).release()
            self.groupContextPtr = nil
            self.activeGroupCallId = nil
            self.isGroupCallConnecting = false
            throw TDLibError(code: 500, message: "Could not initialize group audio engine")
        }
        self.groupHandle = created

        let (ssrc, payloadJson) = await withCheckedContinuation { (cont: CheckedContinuation<(UInt32, String), Never>) in
            box.setPayloadContinuation(cont)
            gg_group_call_emit_join_payload(created)
        }

        guard self.groupHandle == created, self.activeGroupCallId == groupCallId else { return }
        self.localGroupAudioSsrc = ssrc

        do {
            let responseJson = try await performJoinRPC(ssrc, payloadJson)
            guard self.groupHandle == created, self.activeGroupCallId == groupCallId else { return }
            responseJson.withCString { respPtr in
                gg_group_call_set_join_response(created, respPtr)
            }
            isGroupCallJoinedAudio = true
            isGroupCallConnecting = false
        } catch {
            leaveGroupCallAudio()
            throw error
        }
        #endif
    }

    public func setGroupMuted(_ muted: Bool) {
        isGroupCallMuted = muted
        #if canImport(CTgCallsBridge)
        if let groupHandle {
            gg_group_call_set_muted(groupHandle, muted)
        }
        #endif
    }

    public func setGroupNoiseSuppression(_ enabled: Bool) {
        isGroupNoiseSuppressionEnabled = enabled
        #if canImport(CTgCallsBridge)
        if let groupHandle {
            gg_group_call_set_noise_suppression(groupHandle, enabled)
        }
        #endif
    }

    public func setGroupParticipantVolume(ssrc: UInt32, volume: Double) {
        #if canImport(CTgCallsBridge)
        if let groupHandle, ssrc != 0 {
            gg_group_call_set_volume(groupHandle, ssrc, volume)
        }
        #endif
    }

    public func setGroupVideoEnabled(_ enabled: Bool, isScreencast: Bool = false) {
        #if canImport(CTgCallsBridge)
        guard let groupHandle else { return }
        gg_group_call_set_video_enabled(groupHandle, enabled, isScreencast, nil)
        if enabled {
            isGroupCameraOn = !isScreencast
            isGroupScreenSharing = isScreencast
        } else {
            isGroupCameraOn = false
            isGroupScreenSharing = false
            hasLocalGroupVideoFrame = false
            localGroupVideoPipe.reset()
        }
        #endif
    }

    public func syncGroupIncomingVideo(_ specs: [GroupParticipantVideoSpec]) {
        #if canImport(CTgCallsBridge)
        guard let groupHandle, let ctx = groupContextPtr else { return }
        let box = Unmanaged<GroupCallbackBox>.fromOpaque(ctx).takeUnretainedValue()
        var pipesMap: [String: CallVideoStreamPipe] = [:]
        for spec in specs {
            pipesMap[spec.endpointId] = groupVideoPipe(for: spec.endpointId)
        }
        box.updatePipes(pipesMap)

        Self.withMarshaledGroupVideoSpecs(specs) { ptr, count in
            gg_group_call_set_requested_video_channels(groupHandle, ptr, count)
        }
        #endif
    }

    public func leaveGroupCallAudio() {
        #if canImport(CTgCallsBridge)
        if let handle = groupHandle {
            groupHandle = nil
            gg_group_call_destroy(handle)
        }
        if let ctx = groupContextPtr {
            groupContextPtr = nil
            Unmanaged<GroupCallbackBox>.fromOpaque(ctx).release()
        }
        #endif
        activeGroupCallId = nil
        isGroupCallJoinedAudio = false
        isGroupCallConnecting = false
        isGroupCallConnected = false
        isGroupCameraOn = false
        isGroupScreenSharing = false
        hasLocalGroupVideoFrame = false
        localGroupAudioSsrc = 0
        groupAudioLevelsBySsrc.removeAll()
        activeGroupVideoEndpoints.removeAll()
        localGroupVideoPipe.reset()
        for pipe in groupVideoPipesByEndpoint.values { pipe.reset() }
        groupVideoPipesByEndpoint.removeAll()
    }

    // MARK: - Internal State Updates from C Callbacks

    fileprivate func applyDirectState(callId: Int32, rawState: Int32, onFatalFailure: @Sendable (Int32) -> Void) {
        guard activeCallId == callId else { return }
        switch rawState {
        case 0, 1: // WaitInit, WaitInitAck
            transportState = .connecting
        case 2: // Established
            transportState = .established
        case 3: // Failed
            transportState = .failed
            onFatalFailure(callId)
        case 4: // Reconnecting
            transportState = .reconnecting
        default:
            break
        }
    }

    fileprivate func applyDirectBars(callId: Int32, bars: Int) {
        guard activeCallId == callId else { return }
        signalBars = min(max(bars, 1), 4)
    }

    fileprivate func applyDirectLevel(callId: Int32, level: Float) {
        guard activeCallId == callId else { return }
        micAudioLevel = min(max(level, 0), 1)
    }

    fileprivate func applyRemoteMedia(callId: Int32, audioState: Int32, videoState: Int32) {
        guard activeCallId == callId else { return }
        isRemoteAudioMuted = (audioState == 0) // AudioState::Muted == 0
        let videoActive = (videoState == 2)    // VideoState::Active == 2
        isRemoteVideoActive = videoActive
        if !videoActive {
            hasRemoteVideoFrame = false
            remoteVideoPipe.reset()
        }
    }

    fileprivate func applyGroupConnected(groupCallId: Int32, connected: Bool) {
        guard activeGroupCallId == groupCallId else { return }
        isGroupCallConnected = connected
    }

    fileprivate func applyGroupLevels(groupCallId: Int32, pairs: [(UInt32, Float)]) {
        guard activeGroupCallId == groupCallId else { return }
        for (ssrc, level) in pairs {
            if ssrc == 0 {
                micAudioLevel = min(max(level, 0), 1)
            } else {
                groupAudioLevelsBySsrc[ssrc] = level
            }
        }
    }

    // MARK: - TDLib `callServer` -> `tgcalls` Endpoint & RtcServer Mapping (`calls_call.cpp`)

    internal struct ParsedEndpoint {
        let endpointId: Int64
        let ipv4: String
        let ipv6: String
        let port: UInt16
        let peerTag: [UInt8]
    }

    internal struct ParsedRtcServer {
        let id: UInt8
        let host: String
        let port: UInt16
        let login: String
        let password: String
        let isTurn: Bool
        let isTcp: Bool
    }

    internal static func buildEndpointsAndRtcServers(from servers: [TDJSON]) -> (endpoints: [ParsedEndpoint], rtcServers: [ParsedRtcServer]) {
        // Sorted reflector server IDs (matches `base::flat_set<int64> CollectEndpointIds`)
        var reflectorIds: [Int64] = []
        for srv in servers where srv["type"].typeName == "callServerTypeTelegramReflector" {
            if let id = Int64(srv["id"].stringValue ?? "") ?? srv["id"].int64Value, !reflectorIds.contains(id) {
                reflectorIds.append(id)
            }
        }
        reflectorIds.sort()

        var endpoints: [ParsedEndpoint] = []
        var rtcServers: [ParsedRtcServer] = []

        for srv in servers {
            let id = Int64(srv["id"].stringValue ?? "") ?? srv["id"].int64Value ?? 0
            let ipv4 = srv["ip_address"].stringValue ?? ""
            let ipv6 = srv["ipv6_address"].stringValue ?? ""
            let port = UInt16(clamping: srv["port"].intValue ?? 0)
            guard port > 0 else { continue }
            let typeObj = srv["type"]

            switch typeObj.typeName {
            case "callServerTypeTelegramReflector":
                let isTcp = typeObj["is_tcp"].boolValue ?? false
                let tagData = typeObj["peer_tag"].stringValue.flatMap { Data(base64Encoded: $0) } ?? Data()
                if tagData.count == 16 && !isTcp {
                    endpoints.append(
                        ParsedEndpoint(
                            endpointId: id,
                            ipv4: ipv4,
                            ipv6: ipv6,
                            port: port,
                            peerTag: Array(tagData)
                        )
                    )
                }
                let hexPassword = tagData.map { String(format: "%02x", $0) }.joined()
                let idx = (reflectorIds.firstIndex(of: id) ?? 0) + 1
                let serverShortId = UInt8(clamping: idx)
                for host in [ipv4, ipv6] where !host.isEmpty {
                    rtcServers.append(
                        ParsedRtcServer(
                            id: serverShortId,
                            host: host,
                            port: port,
                            login: "reflector",
                            password: hexPassword,
                            isTurn: true,
                            isTcp: isTcp
                        )
                    )
                }

            case "callServerTypeWebrtc":
                let supportsStun = typeObj["supports_stun"].boolValue ?? false
                let supportsTurn = typeObj["supports_turn"].boolValue ?? false
                let username = typeObj["username"].stringValue ?? ""
                let password = typeObj["password"].stringValue ?? ""
                if supportsStun {
                    for host in [ipv4, ipv6] where !host.isEmpty {
                        rtcServers.append(
                            ParsedRtcServer(id: 0, host: host, port: port, login: "", password: "", isTurn: false, isTcp: false)
                        )
                    }
                }
                if supportsTurn && !username.isEmpty && !password.isEmpty {
                    for host in [ipv4, ipv6] where !host.isEmpty {
                        rtcServers.append(
                            ParsedRtcServer(id: 0, host: host, port: port, login: username, password: password, isTurn: true, isTcp: false)
                        )
                    }
                }

            default:
                break
            }
        }
        return (endpoints, rtcServers)
    }

    #if canImport(CTgCallsBridge)
    private static func withMarshaledServers<R>(
        _ parsed: (endpoints: [ParsedEndpoint], rtcServers: [ParsedRtcServer]),
        body: (UnsafePointer<GGCallEndpoint>?, Int32, UnsafePointer<GGRtcServer>?, Int32) -> R
    ) -> R {
        var cStrings: [UnsafeMutablePointer<CChar>] = []
        defer { cStrings.forEach { free($0) } }
        func dup(_ s: String) -> UnsafePointer<CChar> {
            let p = strdup(s)!
            cStrings.append(p)
            return UnsafePointer(p)
        }

        let cEndpoints: [GGCallEndpoint] = parsed.endpoints.map { ep in
            var tag: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
                (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
            withUnsafeMutableBytes(of: &tag) { raw in
                for i in 0..<min(16, ep.peerTag.count) { raw[i] = ep.peerTag[i] }
            }
            return GGCallEndpoint(
                endpointId: ep.endpointId,
                ipv4: dup(ep.ipv4),
                ipv6: dup(ep.ipv6),
                port: ep.port,
                peerTag: tag
            )
        }

        let cServers: [GGRtcServer] = parsed.rtcServers.map { srv in
            GGRtcServer(
                id: srv.id,
                host: dup(srv.host),
                port: srv.port,
                login: dup(srv.login),
                password: dup(srv.password),
                isTurn: srv.isTurn,
                isTcp: srv.isTcp
            )
        }

        return cEndpoints.withUnsafeBufferPointer { epBuf in
            cServers.withUnsafeBufferPointer { srvBuf in
                body(epBuf.baseAddress, Int32(epBuf.count), srvBuf.baseAddress, Int32(srvBuf.count))
            }
        }
    }

    private static func withMarshaledGroupVideoSpecs<R>(
        _ specs: [GroupParticipantVideoSpec],
        body: (UnsafePointer<GGGroupVideoRequest>?, Int32) -> R
    ) -> R {
        var cStrings: [UnsafeMutablePointer<CChar>] = []
        var ssrcBuffers: [UnsafeMutablePointer<UInt32>] = []
        var groupBuffers: [UnsafeMutablePointer<GGGroupSsrcGroup>] = []
        defer {
            cStrings.forEach { free($0) }
            ssrcBuffers.forEach { $0.deallocate() }
            groupBuffers.forEach { $0.deallocate() }
        }
        func dup(_ s: String) -> UnsafePointer<CChar> {
            let p = strdup(s)!
            cStrings.append(p)
            return UnsafePointer(p)
        }

        let cReqs: [GGGroupVideoRequest] = specs.map { spec in
            let gCount = spec.sourceGroups.count
            var gPtr: UnsafePointer<GGGroupSsrcGroup>? = nil
            if gCount > 0 {
                let gAlloc = UnsafeMutablePointer<GGGroupSsrcGroup>.allocate(capacity: gCount)
                groupBuffers.append(gAlloc)
                for (idx, grp) in spec.sourceGroups.enumerated() {
                    let sCount = max(grp.sourceIds.count, 1)
                    let sAlloc = UnsafeMutablePointer<UInt32>.allocate(capacity: sCount)
                    ssrcBuffers.append(sAlloc)
                    for (sIdx, val) in grp.sourceIds.enumerated() {
                        sAlloc[sIdx] = val
                    }
                    gAlloc[idx] = GGGroupSsrcGroup(
                        semantics: dup(grp.semantics),
                        ssrcs: UnsafePointer(sAlloc),
                        ssrcCount: Int32(grp.sourceIds.count)
                    )
                }
                gPtr = UnsafePointer(gAlloc)
            }
            return GGGroupVideoRequest(
                endpointId: dup(spec.endpointId),
                audioSsrc: spec.audioSsrc,
                userId: spec.userId,
                groups: gPtr,
                groupCount: Int32(gCount)
            )
        }

        return cReqs.withUnsafeBufferPointer { buf in
            body(buf.baseAddress, Int32(buf.count))
        }
    }
    #endif
}

// MARK: - C Callback Trampoline Boxes

private final class DirectCallbackBox: Sendable {
    let callId: Int32
    let remotePipe: CallVideoStreamPipe
    let localPipe: CallVideoStreamPipe
    let sendSignaling: @Sendable (Int32, Data) -> Void
    let onFatalFailure: @Sendable (Int32) -> Void

    init(
        callId: Int32,
        remotePipe: CallVideoStreamPipe,
        localPipe: CallVideoStreamPipe,
        sendSignaling: @escaping @Sendable (Int32, Data) -> Void,
        onFatalFailure: @escaping @Sendable (Int32) -> Void
    ) {
        self.callId = callId
        self.remotePipe = remotePipe
        self.localPipe = localPipe
        self.sendSignaling = sendSignaling
        self.onFatalFailure = onFatalFailure
    }

    func handleState(_ rawState: Int32) {
        let id = callId
        let fail = onFatalFailure
        Task { @MainActor in
            CallMediaController.shared.applyDirectState(callId: id, rawState: rawState, onFatalFailure: fail)
        }
    }

    func handleBars(_ bars: Int) {
        let id = callId
        Task { @MainActor in
            CallMediaController.shared.applyDirectBars(callId: id, bars: bars)
        }
    }

    func handleLevel(_ level: Float) {
        let id = callId
        Task { @MainActor in
            CallMediaController.shared.applyDirectLevel(callId: id, level: level)
        }
    }

    func handleRemoteMedia(audioState: Int32, videoState: Int32) {
        let id = callId
        Task { @MainActor in
            CallMediaController.shared.applyRemoteMedia(callId: id, audioState: audioState, videoState: videoState)
        }
    }
}

private final class GroupCallbackBox: Sendable {
    let groupCallId: Int32
    let localPipe: CallVideoStreamPipe
    private let mutex = Mutex<(
        continuation: CheckedContinuation<(UInt32, String), Never>?,
        pipes: [String: CallVideoStreamPipe]
    )>((nil, [:]))

    init(groupCallId: Int32, localPipe: CallVideoStreamPipe) {
        self.groupCallId = groupCallId
        self.localPipe = localPipe
    }

    func setPayloadContinuation(_ cont: CheckedContinuation<(UInt32, String), Never>) {
        mutex.withLock { $0.continuation = cont }
    }

    func deliverJoinPayload(ssrc: UInt32, json: String) {
        let cont = mutex.withLock { state -> CheckedContinuation<(UInt32, String), Never>? in
            let c = state.continuation
            state.continuation = nil
            return c
        }
        cont?.resume(returning: (ssrc, json))
    }

    func updatePipes(_ pipes: [String: CallVideoStreamPipe]) {
        mutex.withLock { $0.pipes = pipes }
    }

    func routeRemoteVideo(endpointId: String, pixelBuffer: CVPixelBuffer, rotation: Int32) {
        let pipe = mutex.withLock { $0.pipes[endpointId] }
        pipe?.enqueue(pixelBuffer: pixelBuffer, rotationDegrees: rotation)
    }

    func handleNetworkState(connected: Bool) {
        let id = groupCallId
        Task { @MainActor in
            CallMediaController.shared.applyGroupConnected(groupCallId: id, connected: connected)
        }
    }

    func handleLevels(_ pairs: [(UInt32, Float)]) {
        let id = groupCallId
        let copy = pairs
        Task { @MainActor in
            CallMediaController.shared.applyGroupLevels(groupCallId: id, pairs: copy)
        }
    }
}

private extension Optional where Wrapped == String {
    func withOptionalCString<R>(_ body: (UnsafePointer<CChar>?) -> R) -> R {
        switch self {
        case .some(let value):
            return value.withCString(body)
        case .none:
            return body(nil)
        }
    }
}

extension CallMediaController {
    /// Plays a test tone and records for two seconds through the call audio device; returns a plain-text report.
    nonisolated static func runAudioSelfTest() async -> String {
        #if canImport(CTgCallsBridge)
        return await Task.detached(priority: .userInitiated) {
            var buffer = [CChar](repeating: 0, count: 8192)
            _ = gg_audio_selftest(2.0, &buffer, Int32(buffer.count))
            return String(cString: buffer)
        }.value
        #else
        return "Call engine is not part of this build."
        #endif
    }
}
