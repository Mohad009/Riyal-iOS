import AVKit
import SwiftUI

/// The owner's recording of the Shortcut being made (`Resources/Guide`), as a picture of the
/// finished Shortcut with a play button on it, as wide as the card it heads. A tap plays it
/// in the system's own player, over the whole screen.
///
/// Until 2026-12-23 it played in the page: a tall black phone inside a phone, narrower than
/// the cards and too small to read, with all its steps written out again below.
///
/// The player may leave the app: go Home while it plays, or tap its Picture in Picture
/// button, and it floats over Shortcuts while the user makes what it shows. That is what
/// `UIBackgroundModes: audio` in `project.yml` and the audio session here are for; the
/// recording has no sound, and whatever else is playing goes on.
struct GuideVideo: View {
    let url: URL

    @State private var playing = false
    @ScaledMetric(relativeTo: .title) private var button: CGFloat = 64

    var body: some View {
        Button { playing = true } label: {
            Image("GuidePoster")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: min(button, 96) * 0.4))
                        .foregroundStyle(.white)
                        .frame(width: min(button, 96), height: min(button, 96))
                        .background(Color.accentColor, in: .circle)
                }
                .contentShape(.rect)
        }
        // Not `.plain`: in a List row that gives the whole row's tap to every button in it.
        .buttonStyle(.borderless)
        .background { PlayerDoor(url: url, playing: $playing) }
        .accessibilityLabel(Text("capture_video_play", tableName: "IOS"))
        .accessibilityIdentifier("guide-video")
    }
}

/// Where UIKit's player is opened from: an empty view controller behind the picture. The
/// player is opened over the page rather than by SwiftUI's cover, so that its own Done, swipe
/// down and Picture in Picture close it.
private struct PlayerDoor: UIViewControllerRepresentable {
    let url: URL
    @Binding var playing: Bool

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ door: UIViewController, context: Context) {
        guard playing else { return }
        DispatchQueue.main.async {
            playing = false
            guard door.presentedViewController == nil else { return }
            door.present(GuidePlayer.shared.screen(url), animated: true) { GuidePlayer.shared.play() }
        }
    }
}

/// The one player of the recording, kept while the app runs: the user goes to Shortcuts and
/// back between its steps, and it goes on from where it was.
@MainActor
private final class GuidePlayer {
    static let shared = GuidePlayer()

    private var player: AVPlayer?
    private var url: URL?
    /// Held here too: floating over another app, nothing on the page holds it.
    private var controller: AVPlayerViewController?

    func screen(_ url: URL) -> AVPlayerViewController {
        if self.url != url || player == nil {
            self.url = url
            player = AVPlayer(url: url)
            player?.isMuted = true
        }
        // Picture in Picture needs the playback category; mixed, so music isn't stopped by a
        // recording that has no sound.
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        let controller = AVPlayerViewController()
        controller.player = player
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.controller = controller
        return controller
    }

    func play() {
        guard let player else { return }
        // Watched to its end: from the start again.
        if let length = player.currentItem?.duration, length.isNumeric, player.currentTime() >= length {
            player.seek(to: .zero)
        }
        player.play()
    }
}
