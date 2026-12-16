import SwiftUI
import PuckFlixIntro

/// Brand splash shown while AppRouter restores the session. Plays the PuckFlix intro
/// (the PuckFlixIntro package draws it from vector artwork over 1.9s: the Play-P catches
/// a highlight, slides left, and settles into the full wordmark) and holds the final
/// frame until the restore finishes. On dismissal the splash zooms toward the viewer
/// while fading out (the removal transition sits in AppRouter, driven by its isLoading
/// animation). Minimum on-screen time is SplashView.minimumDisplayDuration (2.5s,
/// enforced in AppRouter) so the intro always completes before the exit begins.
struct SplashView: View {

    @Environment(\.appState) private var appState

    var body: some View {
        ZStack {
            PuckFlixIntroView(showsBackground: true)

            if appState.isCloudSyncProbing {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.white)
                        Text("cloudSync.launch.loading", bundle: .main)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 48)
                }
            }
        }
    }

    static let minimumDisplayDuration: Double = 2.5
}
