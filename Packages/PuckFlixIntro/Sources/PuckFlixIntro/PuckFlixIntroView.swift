import Foundation
import SwiftUI
import PuckFlixArtwork

/// A single play of the PuckFlix intro. It holds the wordmark until dismissed.
public struct PuckFlixIntroView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?
    @State private var finished = false
    private let showsBackground: Bool
    private let onComplete: () -> Void

    public init(showsBackground: Bool = true, onComplete: @escaping () -> Void = {}) {
        self.showsBackground = showsBackground
        self.onComplete = onComplete
    }

    public var body: some View {
        let duration = PFIntroDuration()
        let still = finished || reduceMotion
        let epoch = startedAt
        let background = showsBackground
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: still)) { tick in
            let elapsed = still ? duration : (epoch.map { tick.date.timeIntervalSince($0) } ?? 0)
            Canvas(opaque: background, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
                context.withCGContext { cg in
                    PFDrawIntro(cg, Double(size.width), Double(size.height), elapsed, background ? 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: reduceMotion) {
            guard !finished else { return }
            startedAt = Date()
            let seconds = reduceMotion ? 0.18 : duration
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            } catch { return }
            guard !Task.isCancelled, !finished else { return }
            finished = true
            onComplete()
        }
    }
}

/// Mount on the stable root view. The app can load underneath the animation.
private struct PuckFlixStartupModifier: ViewModifier {
    @State private var showingIntro = true

    func body(content: Content) -> some View {
        ZStack {
            content
                .disabled(showingIntro)
                .accessibilityHidden(showingIntro)
            if showingIntro {
                PuckFlixIntroView {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showingIntro = false
                    }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public extension View {
    /// Plays once for this view identity. Keep it above navigation and session changes.
    func puckFlixStartup() -> some View {
        modifier(PuckFlixStartupModifier())
    }
}
