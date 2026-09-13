import AppKit
import AVFoundation
import CoreLocation
import MapKit
import SwiftUI
import UniformTypeIdentifiers

/// Armed send modifier selected from the composer's `+` **Send Later** menu.
private enum ArmedSendDeliveryOption: Equatable {
    case standard
    case silent
    case scheduled(Date)

    var badgeLabel: String? {
        switch self {
        case .standard:
            return nil
        case .silent:
            return "Send Without Sound"
        case .scheduled(let date):
            return "Send \(date.formatted(date: .abbreviated, time: .shortened))"
        }
    }
}

/// Sub-page inside the Apple Messages `+` Liquid Glass popover card (`#100` Item 5 — Image 5).
private enum PlusPopoverSubpage: Equatable {
    case root
    case music
    case location
    case contact
    case sendLater
    case messageEffects
}

/// Live `MKLocalSearch` place search item for sharing real venues/addresses (`0%` hardcoded city presets).
private struct MapSearchPlaceItem: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let latitude: Double
    let longitude: Double
}

/// Razor-sharp high-contrast Apple Messages + Telegram Desktop Liquid Glass composer bar wrapped in `GlassEffectContainer`.
///
/// Key guarantees:
/// - **Isolated `@FocusState` (`#100` Item 1.2)**: owns `@FocusState private var isTextFieldFocused: Bool` internally
///   (driven externally only via lightweight `focusRequestTick: Int`) so opening `+` or `🙂` popovers triggers `0`
///   body re-evaluations or scroll jumps in `ConversationDetailView`!
/// - **120Hz Local Keystroke Fast-Path (`@State private var draftInput`)**: `TextField` binds strictly to local `@State`.
/// - **Bot `Menu` Pill (`#100` Item 3)**: leading `.glassProminent` `Menu` capsule launching Bot Mini Web Apps or `/` commands.
/// - **Complete `+` Attachment Popover (`#100` Item 5)**: Photos & Videos, Document / File, Music / Audio, Poll,
///   Location (`MapKit` preview + Venue), Contact, Stickers, `#images`, Send Later, and Message Effects.
