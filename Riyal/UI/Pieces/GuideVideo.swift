import AVKit
import SwiftUI

/// The owner's recording of the Shortcut being made (`Resources/Guide`), with the system's
/// player controls. It has no sound.
///
/// The player is kept, not made in `body`, which would start it again from the top each
/// time the screen is drawn: the user goes to Shortcuts and back between its steps.
struct GuideVideo: View {
    let url: URL

    /// The recording's own shape.
    private static let shape: CGFloat = 720 / 1484

    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .aspectRatio(Self.shape, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 16))
            // As tall as most of the screen allows on any iPhone: the words in it are small.
            .containerRelativeFrame(.vertical) { height, _ in height * 0.7 }
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text("capture_video_label", tableName: "IOS"))
            .accessibilityIdentifier("guide-video")
            .onAppear {
                guard player == nil else { return }
                let made = AVPlayer(url: url)
                made.isMuted = true
                player = made
            }
            .onDisappear { player?.pause() }
    }
}
