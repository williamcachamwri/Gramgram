import AppKit
import Observation
import SwiftUI

// MARK: - 1. Multi-Account Session Manager (Up to 4 Independent TDLib Accounts — P2.9)

public struct AccountSlotSummary: Identifiable, Codable, Equatable, Sendable {
    public var slot: Int
    public var userId: Int64
    public var fullName: String
    public var username: String
    public var phoneNumber: String

    public var id: Int { slot }

    public var displayTitle: String {
        if !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fullName
        }
        if !username.isEmpty {
            return "@\(username)"
        }
        if !phoneNumber.isEmpty {
            return "+\(phoneNumber)"
        }
        return "Account \(slot + 1)"
    }
}

@MainActor
@Observable
public final class AccountSessionManager {
    public static let shared = AccountSessionManager()
    public static let maxAccounts = 4
    private static let activeSlotKey = "gramgram.activeAccountSlot"
    private static let accountsRegistryKey = "gramgram.accountsRegistry.v1"

    public private(set) var activeSlot: Int
    public private(set) var knownAccounts: [AccountSlotSummary] = []
    public var activeStore: GramgramStore

    private init() {
        let defaults = UserDefaults.standard
        let savedSlot = max(0, min(Self.maxAccounts - 1, defaults.integer(forKey: Self.activeSlotKey)))
        self.activeSlot = savedSlot
        if let raw = defaults.data(forKey: Self.accountsRegistryKey),
           let decoded = try? JSONDecoder().decode([AccountSlotSummary].self, from: raw)
        {
            self.knownAccounts = decoded
        }
        let initialStore = GramgramStore(accountSlot: savedSlot)
        self.activeStore = initialStore
        MacNotificationManager.shared.configure(with: initialStore)
        syncCurrentUserIntoRegistry(from: initialStore)
    }

    public func syncCurrentUserIntoRegistry(from store: GramgramStore) {
        guard store.accountSlot == activeSlot, let me = store.currentUser else { return }
        let entry = AccountSlotSummary(
            slot: activeSlot,
            userId: me.id,
            fullName: me.fullName,
            username: me.username,
            phoneNumber: me.phoneNumber
        )
        if let idx = knownAccounts.firstIndex(where: { $0.slot == activeSlot }) {
            if knownAccounts[idx] != entry {
                knownAccounts[idx] = entry
                persistRegistry()
            }
        } else {
            knownAccounts.append(entry)
            knownAccounts.sort { $0.slot < $1.slot }
            persistRegistry()
        }
    }

    public var nextAvailableEmptySlot: Int? {
        let usedSlots = Set(knownAccounts.map(\.slot)).union([activeSlot])
        for candidate in 0..<Self.maxAccounts where !usedSlots.contains(candidate) {
            return candidate
        }
        for candidate in 0..<Self.maxAccounts where candidate != activeSlot {
            let root = GramgramStore.tdlibDirectory(forAccountSlot: candidate)
            let sqlitePath = root.appendingPathComponent("database/db.sqlite").path
            if !FileManager.default.fileExists(atPath: sqlitePath) {
                return candidate
            }
        }
        return nil
    }

    public func switchToAccount(slot targetSlot: Int) {
        let clamped = max(0, min(Self.maxAccounts - 1, targetSlot))
        guard clamped != activeSlot else { return }

        syncCurrentUserIntoRegistry(from: activeStore)
        let previousStore = activeStore
        previousStore.flushDiskCacheSynchronously()

        activeSlot = clamped
        UserDefaults.standard.set(clamped, forKey: Self.activeSlotKey)

        let nextStore = GramgramStore(accountSlot: clamped)
        activeStore = nextStore
        MacNotificationManager.shared.configure(with: nextStore)

        Task { @MainActor in
            await previousStore.shutdown()
        }
    }


}
