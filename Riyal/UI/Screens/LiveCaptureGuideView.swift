import SwiftUI

/// How to make the Shortcuts automation that hands bank messages to Riyal. An app cannot
/// make the automation itself, so this guide is part of setup.
///
/// The owner's screen recording is `Riyal/Resources/Guide/LiveCaptureGuide.mp4` (and
/// `LiveCaptureGuide-ar.mp4` for Arabic, if recorded).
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

    /// iOS 27 makes an automation inside a shortcut, with nothing like Run Immediately, Next
    /// or Done on the way; before that, Shortcuts has its Automation tab.
    private static var steps: [String] {
        if #available(iOS 27, *) { return (1...8).map { "capture_step_new_\($0)" } }
        return (1...6).map { "capture_step_\($0)" }
    }

    var body: some View {
        Group {
            Section {
                Text("capture_guide_intro", tableName: "IOS")
            }
            if let video = guideVideo {
                Section {
                    GuideVideo(url: video)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    Text("capture_video_note", tableName: "IOS")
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

    /// The recording in the app's language, else the English one. It shows iOS 27's
    /// Shortcuts, where an automation is made inside a shortcut; before that the steps were
    /// others, so there the written ones stand alone.
    private var guideVideo: URL? {
        guard #available(iOS 27, *) else { return nil }
        let arabic = locale.language.languageCode?.identifier == "ar"
        if arabic, let url = Bundle.main.url(forResource: "LiveCaptureGuide-ar", withExtension: "mp4") {
            return url
        }
        return Bundle.main.url(forResource: "LiveCaptureGuide", withExtension: "mp4")
    }
}
