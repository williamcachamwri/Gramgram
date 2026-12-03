import AppKit
import Foundation
import Observation
#if canImport(Sparkle)
import Sparkle
#endif

/// Manages Sparkle 2 automatic and user-initiated app updates from GitHub Releases (`appcast.xml`).
@MainActor
@Observable
public final class SparkleUpdaterController: NSObject {
    public static let shared = SparkleUpdaterController()

    public private(set) var canCheckForUpdates = false
    public private(set) var isSparkleAvailable = false

    #if canImport(Sparkle)
    @ObservationIgnored private var updaterController: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    #endif

    private override init() {
        super.init()
        configureUpdaterIfEligible()
    }

    public var automaticallyChecksForUpdates: Bool {
        get {
            #if canImport(Sparkle)
            return updaterController?.updater.automaticallyChecksForUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            #if canImport(Sparkle)
            updaterController?.updater.automaticallyChecksForUpdates = newValue
            #endif
        }
    }

    private func configureUpdaterIfEligible() {
        #if canImport(Sparkle)
        let bundleURL = Bundle.main.bundleURL
        let feedURL = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        guard bundleURL.pathExtension == "app",
              let feedURL, !feedURL.isEmpty,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        else {
            return
        }

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.updaterController = controller
        self.isSparkleAvailable = true
        self.canCheckForUpdates = controller.updater.canCheckForUpdates
        self.canCheckObservation = controller.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] _, change in
            let enabled = change.newValue ?? false
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = enabled
            }
        }
        #endif
    }

    public func checkForUpdates() {
        #if canImport(Sparkle)
        if let updaterController {
            NSApp.activate(ignoringOtherApps: true)
            updaterController.checkForUpdates(nil)
            return
        }
        #endif
        if let releasesURL = URL(string: "https://github.com/williamcachamwri/Gramgram/releases") {
            NSWorkspace.shared.open(releasesURL)
        }
    }
}
