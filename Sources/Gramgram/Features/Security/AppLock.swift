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
        withAnimation(.easeOut(duration: 0.22)) { isLocked = true }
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
            withAnimation(.easeOut(duration: 0.28)) { isLocked = false }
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

/// Opaque lock screen: ambient glow, large clock, account avatar and a single Unlock action.
struct AppLockOverlayView: View {
    let store: GramgramStore

    @State private var lock = AppLockManager.shared
    @State private var glowPhase = false
    @State private var didAppear = false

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

            if !reduceTransparency && contrast != .increased {
                ambientGlow
            }

            VStack(spacing: 0) {
                clock
                    .padding(.top, 64)

                Spacer(minLength: 24)

                identityBlock

                Spacer(minLength: 24)

                Text("Press Return to unlock")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GramgramPalette.tertiaryLabel)
                    .padding(.bottom, 28)
            }
            .padding(.horizontal, 32)
            .opacity(didAppear ? 1 : 0)
            .offset(y: didAppear || reduceMotion ? 0 : 10)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.38)) { didAppear = true }
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { glowPhase = true }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(320))
            if NSApplication.shared.isActive {
                await lock.unlock()
            }
        }
        .transition(.opacity)
    }

    // MARK: Pieces

    private var ambientGlow: some View {
        ZStack {
            Circle()
                .fill(GramgramPalette.iMessageBlue.opacity(colorScheme == .dark ? 0.34 : 0.22))
                .frame(width: 520, height: 520)
                .offset(x: glowPhase ? -170 : -90, y: glowPhase ? -150 : -230)

            Circle()
                .fill(Color(red: 0.55, green: 0.35, blue: 0.95).opacity(colorScheme == .dark ? 0.26 : 0.16))
                .frame(width: 460, height: 460)
                .offset(x: glowPhase ? 190 : 110, y: glowPhase ? 170 : 90)

            Circle()
                .fill(Color(red: 0.20, green: 0.78, blue: 0.80).opacity(colorScheme == .dark ? 0.16 : 0.10))
                .frame(width: 380, height: 380)
                .offset(x: glowPhase ? 40 : 120, y: glowPhase ? -60 : 10)
        }
        .blur(radius: 110)
        .allowsHitTesting(false)
    }

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 2) {
                Text(context.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GramgramPalette.secondaryLabel)

                Text(context.date.formatted(.dateTime.hour().minute()))
                    .font(.system(size: 84, weight: .thin))
                    .monospacedDigit()
                    .foregroundStyle(GramgramPalette.primaryLabel)
                    .contentTransition(.numericText())
            }
        }
    }

    private var identityBlock: some View {
        VStack(spacing: 14) {
            avatar
                .padding(6)
                .adaptiveFunctionalGlass(
                    in: Circle(),
                    reduceTransparency: reduceTransparency,
                    highContrast: contrast == .increased
                )
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 18, y: 8)

            VStack(spacing: 3) {
                Text(store.currentUser?.fullName ?? "Gramgram")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(GramgramPalette.primaryLabel)

                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Locked")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(GramgramPalette.secondaryLabel)
            }

            Button {
                Task { await lock.unlock() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "touchid")
                        .font(.system(size: 16, weight: .regular))
                    Text(lock.isAuthenticating ? "Authenticating…" : "Unlock with Touch ID or Password")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 40)
                .background(Capsule().fill(GramgramPalette.iMessageBlue))
                .contentShape(Capsule())
            }
            .buttonStyle(TactilePressButtonStyle())
            .focusEffectDisabled()
            .keyboardShortcut(.defaultAction)
            .disabled(lock.isAuthenticating)
            .padding(.top, 4)

            if let message = lock.lastErrorMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(GramgramPalette.destructive)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let me = store.currentUser {
            PeerAvatarView(
                peerID: me.id,
                title: me.fullName,
                avatarURL: store.fileURL(for: me.avatarFileId),
                size: 88,
                isDecorative: true
            )
        } else {
            Image(systemName: "lock.fill")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(GramgramPalette.floatingChromeIcon(for: colorScheme))
                .frame(width: 88, height: 88)
        }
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
