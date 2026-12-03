import AppKit
import AVFoundation
import Foundation

// MARK: - Media Engine Availability

/// Single source of truth for whether this build can actually carry call audio/video (`tgcalls`/WebRTC).
/// Signalling through TDLib always works; the media transport is the part `tdesktop` gets from `tgcalls`.
enum CallMediaEngine {
    #if canImport(CTgCallsBridge)
    static let isAvailable = true
    #else
    static let isAvailable = false
    #endif

    @MainActor
    static func confirmProceeding(with name: String, answering: Bool) -> Bool {
        guard !isAvailable else { return true }
        return CallDialogs.confirm(
            title: "Audio and Video Aren't Available Yet",
            message: answering
                ? "Gramgram can answer the call from \(name), but this version can't transmit sound or video yet."
                : "Gramgram can ring \(name), but this version can't transmit sound or video yet. Use Telegram on your phone to talk.",
            confirm: answering ? "Answer Anyway" : "Call Anyway"
        )
    }
}

// MARK: - Native Dialogs

@MainActor
enum CallDialogs {
    /// Modal two-button box (`Ui::MakeConfirmBox`); returns `true` when the first button is chosen.
    static func confirm(title: String, message: String, confirm: String, cancel: String = "Cancel") -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

// MARK: - Microphone & Camera Permissions (`Platform::GetPermissionStatus` / `RequestPermission`)

enum CallPermissionKind {
    case microphone
    case camera

    var mediaType: AVMediaType { self == .microphone ? .audio : .video }

    var title: String { self == .microphone ? "Microphone Access Needed" : "Camera Access Needed" }

    var explanation: String {
        switch self {
        case .microphone:
            "Gramgram needs microphone access so that you can make calls and record voice messages."
        case .camera:
            "Gramgram needs camera access so that you can make video calls."
        }
    }

    var settingsURL: URL? {
        let pane = (self == .microphone) ? "Privacy_Microphone" : "Privacy_Camera"
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")
    }
}

enum CallPermissionStatus {
    case granted
    case canRequest
    case denied
}

@MainActor
enum CallPermissions {
    static func status(_ kind: CallPermissionKind) -> CallPermissionStatus {
        switch AVCaptureDevice.authorizationStatus(for: kind.mediaType) {
        case .authorized: .granted
        case .notDetermined: .canRequest
        case .denied, .restricted: .denied
        @unknown default: .denied
        }
    }

    static func request(_ kind: CallPermissionKind) async -> Bool {
        await AVCaptureDevice.requestAccess(for: kind.mediaType)
    }

    static func openSystemSettings(_ kind: CallPermissionKind) {
        if let url = kind.settingsURL { NSWorkspace.shared.open(url) }
    }
}

// MARK: - Store: Outgoing / Incoming Call Preflight (`Calls::Instance::startOutgoingCall`)

extension GramgramStore {
    static func callNotAvailableMessage(_ name: String) -> String {
        "Sorry, you cannot call \(name) because of their privacy settings. You can ask them to modify their setting or to call you instead."
    }

    /// Mirrors `Call::handleRequestError`: turns TDLib/MTProto error codes into the same explanations `tdesktop` shows.
    static func callRequestErrorMessage(_ raw: String, name: String) -> String {
        switch raw {
        case _ where raw.contains("USER_PRIVACY_RESTRICTED"):
            callNotAvailableMessage(name)
        case _ where raw.contains("PARTICIPANT_VERSION_OUTDATED"):
            "\(name)'s app does not support calls. They need to update their app before you can call them."
        case _ where raw.contains("CALL_PROTOCOL_LAYER_INVALID"):
            "\(name)'s app is using an incompatible protocol. They need to update their app before you can call them."
        case _ where raw.contains("USER_IS_BLOCKED"):
            "Unblock \(name) to call them."
        default:
            raw
        }
    }

    /// Requests microphone (and camera for video) like `Instance::requestPermissionsOrFail`; hangs up on refusal.
    public func ensureCallPermissions(video: Bool) async -> Bool {
        guard await ensureCallPermission(.microphone) else { return false }
        return video ? await ensureCallPermission(.camera) : true
    }

    func ensureCallPermission(_ kind: CallPermissionKind) async -> Bool {
        switch CallPermissions.status(kind) {
        case .granted:
            return true
        case .canRequest:
            let granted = await CallPermissions.request(kind)
            if !granted, let id = activeCall?.id { await discardCall(callId: id) }
            return granted
        case .denied:
            if let id = activeCall?.id { await discardCall(callId: id) }
            if CallDialogs.confirm(title: kind.title, message: kind.explanation, confirm: "Open System Settings") {
                CallPermissions.openSystemSettings(kind)
            }
            return false
        }
    }

    /// Places a direct voice/video call after the same checks `tdesktop` runs: already in a call, privacy,
    /// video support, blocked peer, microphone/camera access.
    public func startCall(userId: Int64, isVideo: Bool = false) async throws {
        if activeCall != nil {
            FloatingCallPanelController.shared.present(store: self)
            return
        }
        guard userId != 0, userId != currentUser?.id else { return }
        let name = usersById[userId]?.fullName ?? "this person"

        if let full = try? await engine.send(["@type": "getUserFullInfo", "user_id": .int(userId)]) {
            if full["block_list"] != .null {
                presentNativeAlert(title: "Call Unavailable", message: Self.callRequestErrorMessage("USER_IS_BLOCKED", name: name))
                return
            }
            let canBeCalled = full["can_be_called"].boolValue ?? true
            let hasPrivateCalls = full["has_private_calls"].boolValue ?? false
            if hasPrivateCalls || !canBeCalled {
                presentNativeAlert(title: "Call Unavailable", message: Self.callNotAvailableMessage(name))
                return
            }
            if isVideo, full["supports_video_calls"].boolValue == false {
                presentNativeAlert(
                    title: "Video Call Unavailable",
                    message: "\(name)'s app does not support video calls. They need to update their app before you can call them."
                )
                return
            }
        }

        guard await ensureCallPermissions(video: isVideo) else { return }
        guard CallMediaEngine.confirmProceeding(with: name, answering: false) else { return }
        if activeCall != nil { return }

        do {
            try await placeCallRPC(userId: userId, isVideo: isVideo)
            if isVideo { await CallLocalMedia.shared.setCamera(on: true) }
        } catch {
            let raw = (error as? TDLibError)?.message ?? error.localizedDescription
            presentNativeAlert(title: "Call Failed", message: Self.callRequestErrorMessage(raw, name: name))
        }
    }

    /// Answers an incoming call after microphone (and camera for video calls) access is confirmed.
    public func acceptCall(callId: Int32) async throws {
        let call = activeCall
        let name = call?.peerTitle ?? "this person"
        TelegramCallSoundPlayer.shared.stopLoopingRingtone()
        guard await ensureCallPermissions(video: call?.isVideo ?? false) else { return }
        guard CallMediaEngine.confirmProceeding(with: name, answering: true) else {
            await discardCall(callId: callId)
            return
        }
        try await acceptCallRPC(callId: callId)
        if call?.isVideo == true { await CallLocalMedia.shared.setCamera(on: true) }
    }
}
