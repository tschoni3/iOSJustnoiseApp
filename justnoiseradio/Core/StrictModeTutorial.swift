import AVFoundation
import AVKit
import Combine
import SwiftUI

struct StrictModeTutorial: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var guide: TutorialPlayback
    @State private var playing = false
    private let playbackControl: Alignment
    private let openShortcuts: () -> Void

    init(videoName: String, openShortcuts: @escaping () -> Void) {
        _guide = StateObject(wrappedValue: TutorialPlayback(videoName: videoName))
        // Keep the play control clear of the automation switch.
        playbackControl = videoName == "StrictModeTutorial27" ? .bottomLeading : .bottomTrailing
        self.openShortcuts = openShortcuts
    }

    var body: some View {
        VStack(spacing: 16) {
            if let player = guide.player {
                Button {
                    if playing { player.pause() } else { player.play() }
                } label: {
                    InlineVideoSurface(player: player, onLayerReady: guide.attach)
                        .allowsHitTesting(false)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 410)
                        .clipShape(RoundedRectangle(cornerRadius: 24))
                        .overlay(alignment: playbackControl) {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.body.bold()).frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle()).padding(8)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? "Pause tutorial" : "Play tutorial")
                .onReceive(player.publisher(for: \.timeControlStatus)) { playing = $0 != .paused }
                .onReceive(NotificationCenter.default.publisher(
                    for: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem
                )) { _ in
                    guide.stop()
                    player.seek(to: .zero)
                }
            }
            Button { guide.follow(openShortcuts) } label: {
                Label(guide.supportsPiP ? "Open Shortcuts with Guide" : "Open Shortcuts",
                      systemImage: guide.supportsPiP ? "pip.enter" : "arrow.up.right")
                    .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("strict.settings.follow")
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .disabled(guide.starting)
        .onChange(of: phase) {
            if phase == .active || (phase == .background && !guide.floating) { guide.stop() }
        }
        .onDisappear { guide.stop() }
    }
}

@MainActor
private final class TutorialPlayback: NSObject, ObservableObject, @MainActor AVPictureInPictureControllerDelegate {
    let player: AVPlayer?
    var supportsPiP: Bool { player != nil && AVPictureInPictureController.isPictureInPictureSupported() }
    var floating: Bool { controller?.isPictureInPictureActive == true }
    @Published private(set) var starting = false
    private weak var videoLayer: AVPlayerLayer?
    private var controller: AVPictureInPictureController?
    private var pendingOpen: (() -> Void)?
    private var restoreAudio: (() -> Void)?

    init(videoName: String) {
        player = Bundle.main.url(forResource: videoName, withExtension: "mp4").map { AVPlayer(url: $0) }
        super.init()
        // Both bundled guides have no audio track.
    }

    func attach(_ layer: AVPlayerLayer) {
        videoLayer = layer
    }

    func follow(_ open: @escaping () -> Void) {
        guard !starting else { return }
        guard supportsPiP, let videoLayer, let player else { return open() }
        let session = AVAudioSession.sharedInstance()
        let previous = (session.category, session.mode, session.categoryOptions)
        guard ![.record, .playAndRecord, .multiRoute].contains(session.category) else { return open() }
        do {
            // Only the explicit floating guide needs the background media session.
            try session.setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers)
            restoreAudio = {
                guard session.category == .playback, session.mode == .moviePlayback else { return }
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                try? session.setCategory(previous.0, mode: previous.1, options: previous.2)
            }
            try session.setActive(true)
        } catch {
            stop()
            return open()
        }
        // makeUIView runs before SwiftUI attaches the layer to a window scene.
        // Create the controller on tap, when both scene and media session are ready.
        guard let controller = AVPictureInPictureController(playerLayer: videoLayer) else {
            stop()
            return open()
        }
        self.controller = controller
        controller.delegate = self
        pendingOpen = open
        starting = true
        // Both guides now begin on the first control to find in Shortcuts.
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        player.defaultRate = 0.5
        player.play()
        Task {
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(100))
                guard starting, self.controller === controller else { return }
                if player.timeControlStatus == .playing && controller.isPictureInPicturePossible {
                    controller.startPictureInPicture()
                    // Some iOS versions send neither a failure nor a start callback.
                    // Always let the user reach Shortcuts, even without floating video.
                    try? await Task.sleep(for: .seconds(2))
                    break
                }
            }
            guard starting, self.controller === controller else { return }
            finishStart(success: floating)
        }
    }

    func stop() {
        pendingOpen = nil
        starting = false
        player?.pause()
        player?.defaultRate = 1
        controller?.delegate = nil
        controller?.stopPictureInPicture()
        controller = nil
        restoreAudio?()
        restoreAudio = nil
    }

    private func finishStart(success: Bool) {
        guard let open = pendingOpen else { return stop() }
        pendingOpen = nil
        starting = false
        if !success { stop() }
        open()
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        finishStart(success: true)
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        finishStart(success: false)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        stop()
    }
}
