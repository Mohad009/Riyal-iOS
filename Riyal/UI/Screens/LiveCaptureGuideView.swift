import AVKit
import SwiftUI

/// How to make the Shortcuts automation that hands bank messages to Riyal. An app cannot
/// make the automation itself, so this guide is part of setup.
///
/// The owner's screen recording goes in `Riyal/Resources/Guide/LiveCaptureGuide.mp4`
/// (and `LiveCaptureGuide-ar.mp4` for Arabic, if recorded). Until then, the written steps
/// stand alone.
struct LiveCaptureGuideView: View {
    var body: some View {
        List {
            LiveCaptureGuideSections()
        }
        .navigationTitle(Text("capture_guide_title", tableName: "IOS"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The guide's sections, for a list of their own or inside the setup's step.
struct LiveCaptureGuideSections: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale

    private static let steps = (1...6).map { "capture_step_\($0)" }

    var body: some View {
        Group {
            Section {
                Text("capture_guide_intro", tableName: "IOS")
            }
            if let video = guideVideo {
                Section {
                    // A phone's screen recording: its own shape, as tall as most of the
                    // screen allows on any iPhone.
                    VideoPlayer(player: AVPlayer(url: video))
                        .aspectRatio(9.0 / 19.5, contentMode: .fit)
                        .containerRelativeFrame(.vertical) { height, _ in height * 0.7 }
                        .frame(maxWidth: .infinity)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, key in
                    Label {
                        Text(LocalizedStringKey(key), tableName: "IOS")
                    } icon: {
                        Image(systemName: "\(i + 1).circle.fill")
                            .foregroundStyle(.tint)
                    }
                }
            }
            Section {
                Button {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                } label: {
                    Label {
                        Text("capture_open_shortcuts", tableName: "IOS")
                    } icon: {
                        Image(systemName: "square.on.square")
                    }
                }
            } footer: {
                Text("capture_guide_note", tableName: "IOS")
            }
        }
    }

    /// The recording in the app's language, else the English one, else none.
    private var guideVideo: URL? {
        let arabic = locale.language.languageCode?.identifier == "ar"
        if arabic, let url = Bundle.main.url(forResource: "LiveCaptureGuide-ar", withExtension: "mp4") {
            return url
        }
        return Bundle.main.url(forResource: "LiveCaptureGuide", withExtension: "mp4")
    }
}
