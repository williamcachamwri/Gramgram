import CTDesktopBridge
import Foundation
import Synchronization

/// Multiplexer registry routing global `td_receive` events to active `TDLibEngine` instances by `@client_id`.
///
/// TDLib 1.8's `td_receive(timeout)` is process-global and must only be called from a single dedicated receiver thread.
/// `TDLibReceivePump` parses all JSON completely off `@MainActor` on this dedicated thread before forwarding to `TDLibEngine`.
final class TDLibReceivePump: Sendable {
    static let shared = TDLibReceivePump()

    private struct State {
        var handlers: [Int32: @Sendable (TDJSON) -> Void] = [:]
        var isThreadStarted = false
        var isStopping = false
    }

    private let mutex = Mutex(State())

    private init() {}

    func stop() {
        mutex.withLock { state in
            state.isStopping = true
            state.handlers.removeAll()
        }
    }

    func register(clientId: Int32, handler: @escaping @Sendable (TDJSON) -> Void) {
        let shouldStart = mutex.withLock { state -> Bool in
            state.isStopping = false
            state.handlers[clientId] = handler
            if state.isThreadStarted == false {
                state.isThreadStarted = true
                return true
            }
            return false
        }

        if shouldStart {
            let thread = Thread {
                Thread.current.name = "app.gramgram.tdlib-receive"
                Thread.current.qualityOfService = .utility
                Self.receiveLoop()
            }
            thread.start()
        }
    }

    func unregister(clientId: Int32) {
        mutex.withLock { state in
            _ = state.handlers.removeValue(forKey: clientId)
        }
    }

    private static func receiveLoop() {
        while true {
            let shouldExit = autoreleasepool { () -> Bool in
                let stopping = shared.mutex.withLock { $0.isStopping }
                if stopping {
                    shared.mutex.withLock { $0.isThreadStarted = false }
                    return true
                }
                guard let rawPtr = gg_td_receive(0.5) else {
                    return false
                }
                let jsonText = String(cString: rawPtr)
                // Decode UTF-8 JSON completely off MainActor inside autoreleasepool so NSDictionary/CFString temporaries drain immediately
                guard let payload = TDJSON.parse(utf8String: jsonText) else {
                    return false
                }
                let clientId = payload["@client_id"].int32Value ?? 0
                let targetHandler = shared.mutex.withLock { state -> (@Sendable (TDJSON) -> Void)? in
                    guard state.isStopping == false else { return nil }
                    return state.handlers[clientId]
                }
                targetHandler?(payload)
                return false
            }
            if shouldExit {
                return
            }
        }
    }
}

/// Real Swift 6 actor managing a TDLib 1.8 client session, correlating `@extra` request/responses immediately,
/// and coalescing high-frequency TDLib updates off `@MainActor` into ~32ms batches (`<= 30 Hz` MainActor wakeups).
public actor TDLibEngine {
    private var clientId: Int32 = 0
    private var nextExtraSequence: Int64 = 1
    private var pendingContinuations: [String: CheckedContinuation<TDJSON, any Error>] = [:]

    private var bufferedUpdates: [TDJSON] = []
    private var latestFileIndexById: [Int32: Int] = [:]
    private var latestUserStatusIndexById: [Int64: Int] = [:]
    private var flushTask: Task<Void, Never>?
    private let batchContinuation: AsyncStream<[TDJSON]>.Continuation

    /// Coalesced stream of ordered TDLib `update*` batches (~32ms window) decoded off `@MainActor`.
    public nonisolated let updateBatches: AsyncStream<[TDJSON]>

    public init() {
        var capturedContinuation: AsyncStream<[TDJSON]>.Continuation!
        self.updateBatches = AsyncStream<[TDJSON]>(bufferingPolicy: .unbounded) { continuation in
            capturedContinuation = continuation
        }
        self.batchContinuation = capturedContinuation
    }

    /// Starts (or restarts) a TDLib client instance and begins streaming `updateAuthorizationState` immediately.
    public func startSession() {
        if clientId > 0 {
            TDLibReceivePump.shared.unregister(clientId: clientId)
        }
        flushTask?.cancel()
        flushTask = nil
        clearBuffer()
        failAllPending(with: TDLibError(code: 499, message: "TDLib session restarted"))

        let newId = gg_td_create_client_id()
        clientId = newId

        TDLibReceivePump.shared.register(clientId: newId) { [weak self] payload in
            guard let self else { return }
            Task {
                await self.handleIncoming(payload)
            }
        }

        // Kick off TDLib's event stream by sending a lightweight initial query.
        sendFireAndForget(["@type": "getOption", "name": "version"])
    }

    /// Gracefully closes the TDLib client and stops the background receive loop before app exit.
    public func shutdown() {
        flushTask?.cancel()
        flushTask = nil
        clearBuffer()
        if clientId > 0 {
            sendFireAndForget(["@type": "close"])
            TDLibReceivePump.shared.unregister(clientId: clientId)
            clientId = 0
        }
        TDLibReceivePump.shared.stop()
        failAllPending(with: TDLibError(code: 499, message: "TDLib engine shut down"))
    }

    /// Sends a synchronous TDLib utility request (`parseMarkdown`, `parseTextEntities`, `getTextEntities`, `setLogVerbosityLevel`).
    public static func execute(_ request: [String: TDJSON]) -> TDJSON? {
        guard let text = TDJSON.object(request).serializedString() else { return nil }
        return text.withCString { cStr in
            guard let resultPtr = gg_td_execute(cStr) else { return nil }
            let responseString = String(cString: resultPtr)
            return TDJSON.parse(utf8String: responseString)
        }
    }

    public nonisolated func executeSynchronously(_ request: [String: TDJSON]) -> TDJSON? {
        Self.execute(request)
    }

    /// Sends a TDLib request without awaiting its response.
    public func sendFireAndForget(_ request: [String: TDJSON]) {
        guard clientId > 0,
              let text = TDJSON.object(request).serializedString()
        else {
            return
        }
        let id = clientId
        text.withCString { cStr in
            gg_td_send(id, cStr)
        }
    }

    /// Sends a TDLib request with a correlation `@extra` token and awaits the matching TDLib response or `TDLibError`.
    @discardableResult

}
