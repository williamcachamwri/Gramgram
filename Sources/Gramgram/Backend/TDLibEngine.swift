import CTDesktopBridge
import Foundation
import Synchronization

/// Multiplexer registry routing global `td_receive` events to active `TDLibEngine` instances by `@client_id`.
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
                Thread.current.qualityOfService = .userInitiated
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
                let byteLen = strlen(rawPtr)
                guard byteLen > 0 else {
                    return false
                }
                let rawData = Data(
                    bytesNoCopy: UnsafeMutableRawPointer(mutating: rawPtr),
                    count: byteLen,
                    deallocator: .none
                )
                // Zero-copy UTF-8 JSON decode off MainActor inside autoreleasepool.
                guard let payload = TDJSON.parse(utf8Data: rawData) else {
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

/// Real Swift 6 actor managing a TDLib 1.8 client session, correlating `@extra` request/responses and off
/// immediately, coalescing high-frequency TDLib updates `@MainActor` into ~32ms batches (`<= 30 Hz` MainActor wakeups).
public actor TDLibEngine {
    private var clientId: Int32 = 0
    private var nextExtraSequence: Int64 = 1
    private var pendingContinuations: [String: CheckedContinuation<TDJSON, any Error>] = [:]

    private var bufferedUpdates: [TDJSON] = []
    private var latestFileIndexById: [Int32: Int] = [:]
    private var latestUserStatusIndexById: [Int64: Int] = [:]
    private var flushTask: Task<Void, Never>?
    private var silentChatIds: Set<Int64> = []
    private var silentOnceChatId: Int64?
    private var sendFailureHandler: (@Sendable (String) -> Void)?
    private var silentOnceConsumedHandler: (@Sendable (Int64) -> Void)?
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

    private static let silentCapableRequests: Set<String> = [
        "sendMessage", "sendMessageAlbum", "forwardMessages", "sendInlineQueryResultMessage"
    ]

    /// Called with the TDLib error text whenever an outgoing send request fails, so no send fails silently.
    public func setSendFailureHandler(_ handler: (@Sendable (String) -> Void)?) {
        sendFailureHandler = handler
    }

    /// Called when a one-shot silent arm (`setSilentOnce`) is consumed by an outgoing message.
    public func setSilentOnceConsumedHandler(_ handler: (@Sendable (Int64) -> Void)?) {
        silentOnceConsumedHandler = handler
    }

    /// Re-delivers unscheduled messages returned by a send RPC as `updateNewMessage`, so a bubble always appears even if
    /// the matching TDLib update is late; the store de-duplicates by message id.
    private func echoSentMessages(from response: TDJSON) {
        var messages: [TDJSON] = []
        if response.typeName == "message" {
            messages = [response]
        } else if let list = response["messages"].arrayValue {
            messages = list
        }
        let updates = messages.compactMap { message -> TDJSON? in
            guard message["id"].int64Value != nil,
                  message["is_outgoing"].boolValue == true,
                  message["scheduling_state"] == .null
            else { return nil }
            return .object(["@type": "updateNewMessage", "message": message])
        }
        guard !updates.isEmpty else { return }
        batchContinuation.yield(updates)
    }

    /// Chats whose every outgoing message is delivered without notification (channel "Silent Broadcast").
    public func setSilentChatIds(_ ids: Set<Int64>) {
        silentChatIds = ids
    }

    /// Arms a single silent delivery for `chatId` (consumed by the next outgoing send, any content type).
    public func setSilentOnce(chatId: Int64?) {
        silentOnceChatId = chatId
    }

    private func applySilentPolicy(to request: [String: TDJSON]) -> [String: TDJSON] {
        guard case .string(let type)? = request["@type"],
              Self.silentCapableRequests.contains(type),
              let chatId = request["chat_id"]?.int64Value
        else {
            return request
        }
        let isOnce = (silentOnceChatId == chatId)
        guard isOnce || silentChatIds.contains(chatId) else { return request }
        if isOnce {
            silentOnceChatId = nil
            silentOnceConsumedHandler?(chatId)
        }

        var options: [String: TDJSON]
        if case .object(let existing)? = request["options"] {
            options = existing
        } else {
            options = [
                "@type": "messageSendOptions",
                "from_background": false,
                "update_order_of_installed_sticker_sets": false
            ]
        }
        options["disable_notification"] = .bool(true)
        var patched = request
        patched["options"] = .object(options)
        return patched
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

    /// Sends a synchronous TDLib utility request (`parseMarkdown`, `parseTextEntities`, `getTextEntities`,
    /// `setLogVerbosityLevel`).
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

        let requestType: String? = if case .string(let name)? = request["@type"] { name } else { nil }
        let isSendRequest = requestType.map(Self.silentCapableRequests.contains) ?? false
        let patched = applySilentPolicy(to: request)
        var tagged = patched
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
            if isSendRequest {
                echoSentMessages(from: response)
            }
            return response
        } catch let tdError as TDLibError {
            if isSendRequest { sendFailureHandler?(tdError.message) }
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

        // 3. Flush immediately on critical lifecycle transitions or when batch reaches 250 items; otherwise coalesce over a.
        let urgentFlush = (
            type == "updateAuthorizationState"
                || type == "updateCall"
                || type == "updateNewCallSignalingData"
                || bufferedUpdates.count >= 250
        )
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
