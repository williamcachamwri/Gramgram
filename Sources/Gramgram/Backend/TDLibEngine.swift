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
    public func send(_ request: [String: TDJSON]) async throws(TDLibError) -> TDJSON {
        if clientId == 0 {
            startSession()
        }
        let currentClientId = clientId
        let extraToken = "req-\(currentClientId)-\(nextExtraSequence)"
        nextExtraSequence += 1

        var tagged = request
        tagged["@extra"] = .string(extraToken)
        guard let serialized = TDJSON.object(tagged).serializedString() else {
            throw TDLibError(code: 400, message: "Failed to encode TDLib request JSON")
        }

        do {
            let response = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<TDJSON, any Error>) in
                pendingContinuations[extraToken] = continuation
                serialized.withCString { cStr in
                    gg_td_send(currentClientId, cStr)
                }
            }
            if response.typeName == "error" {
                let code = response["code"].intValue ?? 500
                let message = response["message"].stringValue ?? "Unknown Telegram error"
                throw TDLibError(code: code, message: message)
            }
            return response
        } catch let tdError as TDLibError {
            throw tdError
        } catch {
            throw TDLibError(code: 500, message: error.localizedDescription)
        }
    }

    private func handleIncoming(_ payload: TDJSON) {
        // 1. Direct RPC responses bypass batching for zero RPC latency
        if let extra = payload["@extra"].stringValue,
           let continuation = pendingContinuations.removeValue(forKey: extra) {
            continuation.resume(returning: payload)
            return
        }

        // 2. Deduplicate high-churn progress/status updates within the 32ms coalescing window
        let type = payload.typeName ?? ""
        if type == "updateFile", let fileId = payload["file"]["id"].int32Value {
            if let existingIdx = latestFileIndexById[fileId] {
                bufferedUpdates[existingIdx] = payload
            } else {
                latestFileIndexById[fileId] = bufferedUpdates.count
                bufferedUpdates.append(payload)
            }
        } else if type == "updateUserStatus", let userId = payload["user_id"].int64Value {
            if let existingIdx = latestUserStatusIndexById[userId] {
                bufferedUpdates[existingIdx] = payload
            } else {
                latestUserStatusIndexById[userId] = bufferedUpdates.count
                bufferedUpdates.append(payload)
            }
        } else {
            bufferedUpdates.append(payload)
        }

        // 3. Flush immediately on critical lifecycle transitions or when batch reaches 250 items;
        //    otherwise coalesce over a 32ms frame budget.
        let urgentFlush = (type == "updateAuthorizationState" || type == "updateCall" || bufferedUpdates.count >= 250)
        if urgentFlush {
            flushTask?.cancel()
            flushTask = nil
            flushBufferedUpdates()
        } else if flushTask == nil {
            flushTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(32))
                guard Task.isCancelled == false, let self else { return }
                await self.performScheduledFlush()
            }
        }
    }

    private func performScheduledFlush() {
        flushTask = nil
        flushBufferedUpdates()
    }

    private func flushBufferedUpdates() {
        guard bufferedUpdates.isEmpty == false else { return }
        let batch = bufferedUpdates
        clearBuffer()
        batchContinuation.yield(batch)
    }

    private func clearBuffer() {
        bufferedUpdates.removeAll(keepingCapacity: true)
        latestFileIndexById.removeAll(keepingCapacity: true)
        latestUserStatusIndexById.removeAll(keepingCapacity: true)
    }

    private func failAllPending(with error: TDLibError) {
        let pending = pendingContinuations.values
        pendingContinuations.removeAll()
        for continuation in pending {
            continuation.resume(throwing: error)
        }
    }
}
