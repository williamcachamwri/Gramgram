import AppKit
import AVFoundation
import AVKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. Sidebar Story Rings Strip (#2)

public struct SidebarStoryRingsStripView: View {
    @Bindable public var store: GramgramStore

    @State private var myStoryCelebratePulse: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: GramgramStore) {
        self.store = store
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // Quick "+ Story" ring if current user doesn't have an active story yet
                if !store.storyRings.contains(where: \.isMyStories) {
                    myNewStoryRingButton
                }

                ForEach(store.storyRings) { ring in
                    storyRingButton(for: ring)
                        .scaleEffect(ring.isMyStories && myStoryCelebratePulse ? 1.12 : 1.0)
                }
            }
            .padding(.horizontal, GramgramSpacing.sm)
            .padding(.vertical, 4)
        }
        .onChange(of: store.storyPostCelebrationTick) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.62)) {
                myStoryCelebratePulse = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.80)) {
                    myStoryCelebratePulse = false
                }
            }
        }
    }


}
