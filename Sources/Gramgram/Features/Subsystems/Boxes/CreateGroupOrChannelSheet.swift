import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Creation mode for `CreateGroupOrChannelSheet`, mapping `tdesktop` group, supergroup/forum, and channel flows.
public enum GroupOrChannelCreationMode: String, CaseIterable, Identifiable, Sendable {
    case basicGroup
    case supergroup
    case channel

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .basicGroup: "Group"
        case .supergroup: "Supergroup"
        case .channel: "Channel"
        }
    }

    public var namePlaceholder: String {
        switch self {
        case .basicGroup: "Group Name"
        case .supergroup: "Supergroup Name"
        case .channel: "Channel Name"
        }
    }

    public var subtitle: String {
        switch self {
        case .basicGroup: "Private group chat for friends and small teams."
        case .supergroup: "Community group with admin roles, unified history, and optional Topics."
        case .channel: "Broadcast announcements to unlimited subscribers."
        }
    }

    public var symbolName: String {
        switch self {
        case .basicGroup: "person.2.fill"
        case .supergroup: "person.3.fill"
        case .channel: "megaphone.fill"
        }
    }
}

/// Sleek, minimalist 1:1 Apple `Messages.app` & `Contacts.app` macOS Tahoe Liquid Glass sheet
/// for creating **Groups**, **Supergroups (with Forum Topics)**, and **Channels**.
