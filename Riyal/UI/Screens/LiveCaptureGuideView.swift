import SwiftUI

/// How to make the Shortcuts automation that hands bank messages to Riyal. An app cannot
/// make the automation itself, so this guide is part of setup.
///
/// The owner's screen recording is `Riyal/Resources/Guide/LiveCaptureGuide.mp4` (and
/// `LiveCaptureGuide-ar.mp4` for Arabic, if recorded).
struct LiveCaptureGuideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text("capture_guide_intro", tableName: "IOS")
                    .riyalFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            CaptureHealthSection()
            LiveCaptureGuideSections()
        }
        .navigationTitle(Text(LocalizedStringKey(Words.captureGuide(model.captureHealth)), tableName: "IOS"))
        .navigationBarTitleDisplayMode(.inline)
        // Only the user can say it is made or still on, so the page asks where that is in
        // doubt, and their word is kept (`AppModel.captureMade`).
        .safeAreaInset(edge: .bottom) {
            if let said {
                Button {
                    model.captureMade()
                    dismiss()
                } label: {
                    Text(LocalizedStringKey(said), tableName: "IOS")
                        .riyalFont(.headline, weight: 500)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                // On the button itself: named after its background, its middle was the tab bar.
                .accessibilityIdentifier("capture-made")
                .padding(.horizontal, .cardMargin)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .task { await model.refreshCaptureHealth() }
    }

    private var said: String? {
        switch model.captureHealth {
        case .never: "capture_made"
        case .quiet, .empty: "capture_checked"
        case .fine, .waiting: nil
        }
    }
}

/// What is known of the Shortcut, over the guide, when there is something to say.
private struct CaptureHealthSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        switch model.captureHealth {
        case .fine, .never:
            EmptyView()
        case .waiting:
            note("hourglass", colors.onSurfaceVariant, Words.string("capture_waiting"),
                 Words.string("capture_waiting_detail"))
        case .quiet(let days):
            note("exclamationmark.triangle", colors.error, Words.string("home_ios_capture_quiet_title"),
                 Words.string("home_ios_capture_quiet_detail", Words.counted("count_days", days)))
        case .empty:
            note("exclamationmark.triangle", colors.error, Words.string("capture_blank_title"),
                 Words.string("capture_blank_body"))
        }
    }

    private func note(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).riyalFont(.body)
                    Text(verbatim: detail)
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The guide itself, for a list of its own or inside the setup's step: the video, the app it
/// is made in, and the one switch the video doesn't show.
///
/// The video is enough to go by, so the written steps wait behind a tap: for someone who can't
/// watch it, or wants to check one of them (the owner, 2026-12-23: "What I need instruction for,
/// since I have a video"). Before iOS 27 there is no video, and the steps are on the page.
struct LiveCaptureGuideSections: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @Environment(\.riyal) private var colors
    @State private var reading = false

    var body: some View {
        if let video = guideVideo {
            Section {
                GuideVideo(url: video)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                openShortcuts
                Button { reading = true } label: {
                    Label {
                        Text("capture_read_steps", tableName: "IOS")
                    } icon: {
                        Image(systemName: "list.number")
                    }
                }
                .accessibilityIdentifier("guide-steps")
                // On this row alone: on the section, each of its rows would open one.
                .sheet(isPresented: $reading) { GuideSteps() }
            } footer: {
                Text("capture_guide_note", tableName: "IOS")
            }
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("capture_locked_title", tableName: "IOS").riyalFont(.body)
                        Text("capture_locked_body", tableName: "IOS")
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                } icon: {
                    Image(systemName: "lock.iphone").foregroundStyle(.tint)
                }
                .accessibilityElement(children: .combine)
            }
        } else {
            Section { GuideStepRows() }
            Section {
                openShortcuts
            } footer: {
                Text("capture_guide_note", tableName: "IOS")
            }
        }
    }

    private var openShortcuts: some View {
        Button {
            if let url = URL(string: "shortcuts://") { openURL(url) }
        } label: {
            Label {
                Text("capture_open_shortcuts", tableName: "IOS")
            } icon: {
                Image(systemName: "square.on.square")
            }
        }
        .accessibilityIdentifier("open-shortcuts")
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

/// The steps written out, over the page.
private struct GuideSteps: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { GuideStepRows() }
                .navigationTitle(Text("capture_steps_title", tableName: "IOS"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { dismiss() } label: { Text("action_close") }
                    }
                }
        }
        .presentationDragIndicator(.visible)
    }
}

/// The steps, numbered: iOS 27 makes an automation inside a shortcut, with nothing like Run
/// Immediately, Next or Done on the way; before that, Shortcuts has its Automation tab.
private struct GuideStepRows: View {
    private static var steps: [String] {
        if #available(iOS 27, *) { return (1...8).map { "capture_step_new_\($0)" } }
        return (1...6).map { "capture_step_\($0)" }
    }

    var body: some View {
        ForEach(Array(Self.steps.enumerated()), id: \.offset) { i, key in
            Label {
                Text(LocalizedStringKey(key), tableName: "IOS")
            } icon: {
                // Latin digits in Arabic too, as everywhere in Riyal.
                Image(systemName: "\(i + 1).circle.fill")
                    .environment(\.locale, Locale(identifier: "en"))
                    .foregroundStyle(.tint)
            }
        }
    }
}
