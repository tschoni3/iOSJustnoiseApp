import AVFoundation
import Combine
import SwiftUI

/// Pairing fades to this same still before sign-in starts the movie.
struct WelcomeBackdrop: View {
    let live: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        Color.black
            .overlay {
                // This JPEG is a standalone resource beside the film.
                if let poster = UIImage(named: "WelcomeMoments.jpg") {
                    Image(uiImage: poster)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipped()
            .overlay {
                if live && !reduced && !voiceOver && !lowPower {
                    WelcomeFilm()
                }
            }
            .overlay {
                GeometryReader { area in
                    // Lift the dark part of the gradient along with the controls on shorter displays.
                    let compact = area.size.height < 740 || textSize > .large
                    let dim = area.size.height < 600 || textSize.isAccessibilitySize
                    LinearGradient(stops: [
                        // Keep the white wordmark readable against the sunrise.
                        .init(color: .black.opacity(0.52), location: 0),
                        .init(color: .black.opacity(0.34), location: 0.10),
                        .init(color: .black.opacity(0.08), location: compact ? 0.19 : 0.30),
                        .init(color: .black.opacity(0.64), location: compact ? 0.36 : 0.48),
                        .init(color: .black.opacity(0.91), location: compact ? 0.61 : 0.68),
                        .init(color: .black, location: 0.89)
                    ], startPoint: .top, endPoint: .bottom)
                    .background(.black.opacity(dim ? 0.58 : 0))
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }
}

private struct WelcomeFilm: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.isEnabled) private var enabled
    @State private var loop: WelcomeLoop?

    var body: some View {
        Color.clear
            .overlay {
                if let loop {
                    InlineVideoSurface(player: loop.player, onLayerReady: loop.attach)
                        .opacity(loop.ready ? 1 : 0)
                        .onChange(of: phase == .active && enabled, initial: true) { _, play in
                            if play { loop.player.play() } else { loop.player.pause() }
                        }
                        .onReceive(loop.looper.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                            if status == .failed { stop() }
                        }
                }
            }
            .task {
                guard let url = Bundle.main.url(forResource: "WelcomeMoments", withExtension: "mp4") else { return }
                // AVPlayerLooper otherwise reads the duration synchronously on the UI thread.
                let asset = AVURLAsset(url: url)
                guard let duration = try? await asset.load(.duration), duration.isNumeric, duration.seconds > 0,
                      !Task.isCancelled else { return }
                loop = WelcomeLoop(asset: asset)
            }
            .onDisappear { stop() }
    }

    private func stop() {
        loop?.player.pause()
        loop?.looper.disableLooping()
        loop?.player.removeAllItems()
        loop = nil
    }
}

@MainActor @Observable
private final class WelcomeLoop {
    let player = AVQueuePlayer()
    let looper: AVPlayerLooper
    private(set) var ready = false
    private var displayObservation: NSKeyValueObservation?

    init(asset: AVAsset) {
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: asset))
    }

    func attach(_ layer: AVPlayerLayer) {
        layer.videoGravity = .resizeAspectFill
        displayObservation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            Task { @MainActor in
                self?.ready = layer.isReadyForDisplay
            }
        }
    }
}
