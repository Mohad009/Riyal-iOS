import SwiftUI

/// First-run welcome, after Android's `OnboardingScreen`: what the app is and the four
/// promises it keeps, then one way on.
///
/// What iOS changes: there is no permission to ask for, since Riyal reads only what the
/// user's Shortcut (or an import) hands it, so two promises are worded for that, the
/// refusal card goes, and the button is a plain start. Android's "how far back" question
/// goes too: here the history read is whatever the user brings in (Setup's first step).
struct OnboardingView: View {
    let onStart: () -> Void

    @Environment(\.riyal) private var colors

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text("app_name")
                    .riyalFont(.largeTitle, weight: 500)
                    .accessibilityAddTraits(.isHeader)
                Text("onboarding_pitch")
                    .riyalFont(.body)
                    .foregroundStyle(colors.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .padding(.top, 6)
                VStack(alignment: .leading, spacing: 16) {
                    Promise(symbol: "lock.fill",
                            title: Text("onboarding_ios_hand_title", tableName: "IOS"),
                            detail: Text("onboarding_ios_hand_detail", tableName: "IOS"))
                    Promise(symbol: "iphone",
                            title: Text("onboarding_promise_stays_title"),
                            detail: Text("onboarding_ios_stays_detail", tableName: "IOS"))
                    Promise(symbol: "banknote.fill",
                            title: Text("onboarding_promise_matters_title"),
                            detail: Text("onboarding_promise_matters_detail"))
                    Promise(symbol: "checkmark.circle.fill",
                            title: Text("onboarding_promise_control_title"),
                            detail: Text("onboarding_promise_control_detail"))
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceContainerHighest, in: .rect(cornerRadius: 12))
                .padding(.top, 24)
            }
            .padding(.horizontal, 20)
            .padding(.top, 32)
            .padding(.bottom, 16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(colors.background)
        .safeAreaInset(edge: .bottom) {
            Button(action: onStart) {
                Text("onboarding_ios_start", tableName: "IOS")
                    .riyalFont(.headline, weight: 500)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .background(colors.background)
            .accessibilityIdentifier("onboarding-start")
        }
    }
}

/// One promise: an icon at the weight of its title, the title, and a line under it.
private struct Promise: View {
    let symbol: String
    let title: Text
    let detail: Text

    @Environment(\.riyal) private var colors

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .riyalFont(.subheadline, weight: 500)
                .foregroundStyle(colors.primary)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title.riyalFont(.subheadline, weight: 500)
                detail
                    .riyalFont(.subheadline)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
