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


}
