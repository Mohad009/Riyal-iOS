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

    /// The room it stands in, as wide as the row: that makes it 6 to 7 tenths of the
    /// screen's height on every iPhone, all of it in view at once. Said by the row's width,
    /// since in a List a frame relative to its container takes the row's own height, and
    /// the video came out the size of an icon.
    private static let room: CGFloat = 0.72

    var body: some View {
        Color.clear
            .aspectRatio(Self.room, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                VideoPlayer(player: player)
                    .aspectRatio(Self.shape, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 16))
            }
            .accessibilityElement(children: .contain)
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
