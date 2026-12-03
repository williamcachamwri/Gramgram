import AppKit
import LocalAuthentication
import Observation
import SwiftUI

/// Local app lock (`tdesktop` Local Passcode, `⌘L`) backed by the Mac's Touch ID / login password.
@MainActor
@Observable
public final class AppLockManager {
    public static let shared = AppLockManager()

    public enum AutoLockDelay: Int, CaseIterable, Identifiable {
        case immediately = 0
        case oneMinute = 1
        case fiveMinutes = 5
        case fifteenMinutes = 15
        case oneHour = 60

        public var id: Int { rawValue }

        public var title: String {
            switch self {
            case .immediately: "When Gramgram loses focus"
            case .oneMinute: "After 1 minute"
            case .fiveMinutes: "After 5 minutes"
            case .fifteenMinutes: "After 15 minutes"
            case .oneHour: "After 1 hour"
            }
        }
    }

    private static let enabledKey = "gramgram.appLock.enabled"
    private static let delayKey = "gramgram.appLock.autoLockMinutes"

    public private(set) var isLocked: Bool
    public private(set) var isAuthenticating = false
    public private(set) var lastErrorMessage: String?

    public private(set) var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }

    public var autoLockDelay: AutoLockDelay {
        didSet { UserDefaults.standard.set(autoLockDelay.rawValue, forKey: Self.delayKey) }
    }

    @ObservationIgnored private var resignedAt: Date?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        let defaults = UserDefaults.standard
        let enabled = defaults.bool(forKey: Self.enabledKey)
        self.isEnabled = enabled
        self.isLocked = enabled
        self.autoLockDelay = AutoLockDelay(rawValue: defaults.integer(forKey: Self.delayKey)) ?? .fiveMinutes
        if defaults.object(forKey: Self.delayKey) == nil {
            self.autoLockDelay = .fiveMinutes
        }
        installObservers()
    }

    /// `true` when the Mac has a login password or biometrics to authenticate with.
    public var isAuthenticationAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    public func lock() {
        guard isEnabled else { return }
        isLocked = true
        lastErrorMessage = nil
    }

    /// Turns the lock on or off; both directions require the owner to authenticate once.
    public func setEnabled(_ on: Bool) async {
        guard on != isEnabled else { return }
        guard isAuthenticationAvailable else {
            lastErrorMessage = "Set a login password on this Mac to use the app lock."
            return
        }
        if await authenticate(reason: on ? "Turn on the Gramgram lock" : "Turn off the Gramgram lock") {
            isEnabled = on
            if !on { isLocked = false }
            lastErrorMessage = nil
        }
    }

    public func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        if await authenticate(reason: "Unlock Gramgram") {
            isLocked = false
            resignedAt = nil
            lastErrorMessage = nil
        }
    }

    private func authenticate(reason: String) async -> Bool {
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            let code = (error as? LAError)?.code
            if code != .userCancel && code != .appCancel && code != .systemCancel {
                lastErrorMessage = error.localizedDescription
            }
            return false
        }
    }

    private func installObservers() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEnabled else { return }
                self.resignedAt = Date()
                if self.autoLockDelay == .immediately { self.isLocked = true }
            }
        })
        observers.append(center.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEnabled, !self.isLocked, let resignedAt = self.resignedAt else { return }
                if Date().timeIntervalSince(resignedAt) >= Double(self.autoLockDelay.rawValue) * 60 {
                    self.isLocked = true
                }
                self.resignedAt = nil
            }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isEnabled else { return }
                self.isLocked = true
            }
        })
    }
}

/// Opaque cover shown while the app is locked; prompts for Touch ID / password automatically.
struct AppLockOverlayView: View {
    @State private var lock = AppLockManager.shared

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            GramgramPalette.conversationCanvas(
                colorScheme: colorScheme,
                highContrast: contrast == .increased
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                    .frame(width: 72, height: 72)
                    .adaptiveFunctionalGlass(
                        in: Circle(),
                        reduceTransparency: reduceTransparency,
                        highContrast: contrast == .increased
                    )

                Text("Gramgram is Locked")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                if let message = lock.lastErrorMessage {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(GramgramPalette.destructive)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }

                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("Unlock", systemImage: "touchid")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(GramgramPalette.iMessageBlue)
                .keyboardShortcut(.defaultAction)
                .disabled(lock.isAuthenticating)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(280))
            if NSApplication.shared.isActive {
                await lock.unlock()
            }
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.02)))
    }
}

/// Settings rows for the app lock, shown inside Privacy & Security.
struct AppLockSettingsRows: View {
    @State private var lock = AppLockManager.shared

    var body: some View {
        Toggle(isOn: Binding(
            get: { lock.isEnabled },
            set: { newValue in Task { await lock.setEnabled(newValue) } }
        )) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Lock with Touch ID or Password")
                Text("Lock now with ⌘L")
                    .font(.system(size: 11))
                    .foregroundStyle(GramgramPalette.secondaryLabel)
            }
        }

        if lock.isEnabled {
            Picker("Auto-Lock", selection: $lock.autoLockDelay) {
                ForEach(AppLockManager.AutoLockDelay.allCases) { delay in
                    Text(delay.title).tag(delay)
                }
            }
        }

        if let message = lock.lastErrorMessage, !lock.isLocked {
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(GramgramPalette.destructive)
        }
    }
}
