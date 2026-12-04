import AppKit
@preconcurrency import AVFoundation
import Observation
import SwiftUI

private final class CaptureSessionBox: @unchecked Sendable {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "gramgram.call.camera")
}

/// Local camera for the call self-view (`tgcalls::VideoCaptureInterface` start/stop on the capture side).
/// It only runs while the user has the camera on during a call and stops the moment the call ends.
@MainActor
@Observable
final class CallLocalMedia {
    static let shared = CallLocalMedia()

    private(set) var isCameraOn = false
    private(set) var lastErrorMessage: String?

    @ObservationIgnored private let box = CaptureSessionBox()
    var session: AVCaptureSession { box.session }

    static var hasCamera: Bool { AVCaptureDevice.default(for: .video) != nil }

    /// Starts or stops the camera; returns `false` when no camera could be opened.
    @discardableResult
    func setCamera(on: Bool) async -> Bool {
        if !on {
            stop()
            return true
        }
        guard !isCameraOn else { return true }
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device)
        else {
            lastErrorMessage = "No camera could be found. Please make sure that your camera is connected to the computer."
            return false
        }
        let box = self.box
        let started = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            box.queue.async {
                box.session.beginConfiguration()
                for existing in box.session.inputs { box.session.removeInput(existing) }
                guard box.session.canAddInput(input) else {
                    box.session.commitConfiguration()
                    continuation.resume(returning: false)
                    return
                }
                box.session.addInput(input)
                if box.session.canSetSessionPreset(.high) { box.session.sessionPreset = .high }
                box.session.commitConfiguration()
                box.session.startRunning()
                continuation.resume(returning: true)
            }
        }
        if started {
            isCameraOn = true
            lastErrorMessage = nil
        } else {
            lastErrorMessage = "The camera couldn't be started."
        }
        return started
    }

    func stop() {
        guard isCameraOn else { return }
        isCameraOn = false
        let box = self.box
        box.queue.async {
            box.session.stopRunning()
            box.session.beginConfiguration()
            for existing in box.session.inputs { box.session.removeInput(existing) }
            box.session.commitConfiguration()
        }
    }
}

/// Mirrored live preview of the local camera.
struct CameraPreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    final class PreviewNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        let previewLayer = AVCaptureVideoPreviewLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer = CALayer()
            previewLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(previewLayer)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layout() {
            super.layout()
            previewLayer.frame = bounds
            if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
        }
    }

    func makeNSView(context: Context) -> PreviewNSView {
        let view = PreviewNSView()
        view.previewLayer.session = session
        return view
    }

    func updateNSView(_ nsView: PreviewNSView, context: Context) {
        if nsView.previewLayer.session !== session { nsView.previewLayer.session = session }
        nsView.needsLayout = true
    }
}

extension GramgramStore {
    /// Switches the camera on or off during a call. Like `tdesktop`, video can only be started once connected.
    public func toggleCallCamera() async {
        let controller = CallMediaController.shared
        let media = CallLocalMedia.shared

        if CallMediaEngine.isAvailable, controller.activeCallId != nil {
            if controller.isOutgoingCameraActive {
                controller.setVideoEnabled(false, isScreencast: false)
                return
            }
            guard let call = activeCall else { return }
            guard case .ready = call.state else {
                presentToast("You can switch to video call once you're connected.", kind: .info)
                return
            }
            guard await ensureCallPermission(.camera) else { return }
            media.stop()
            controller.setVideoEnabled(true, isScreencast: false)
            return
        }

        if media.isCameraOn {
            await media.setCamera(on: false)
            return
        }
        guard let call = activeCall else { return }
        guard case .ready = call.state else {
            presentToast("You can switch to video call once you're connected.", kind: .info)
            return
        }
        guard await ensureCallPermission(.camera) else { return }
        if await !media.setCamera(on: true) {
            presentNativeAlert(
                title: "Camera Unavailable",
                message: media.lastErrorMessage ?? "No camera could be found."
            )
        }
    }

    /// Toggles desktop screen sharing during an established call via `tgcalls::VideoCaptureInterface`.
    public func toggleCallScreenShare() {
        guard CallMediaEngine.isAvailable else { return }
        let controller = CallMediaController.shared
        guard let call = activeCall, case .ready = call.state, controller.activeCallId == call.id else {
            presentToast("You can share your screen once the call is connected.", kind: .info)
            return
        }
        if controller.isOutgoingScreenShare {
            controller.setVideoEnabled(false, isScreencast: true)
        } else {
            CallLocalMedia.shared.stop()
            controller.setVideoEnabled(true, isScreencast: true)
        }
    }
}
