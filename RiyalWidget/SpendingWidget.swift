import RiyalEngine
import SwiftUI
import UIKit
import WidgetKit

/// The Home Screen widget (M12): spent this month, and what is left of this month's budget.
/// Small and medium. It reads only the snapshot the app writes into the App Group
/// (`WidgetSnapshot`), never the store; with no snapshot (the setup not done, or the group
/// missing from a sideload's signature) it asks for Riyal to be opened.
@main
struct RiyalWidgets: WidgetBundle {
    var body: some Widget {
        SpendingWidget()
    }
}

struct SpendingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetShare.kind, provider: SpendingProvider()) { entry in
            SpendingView(entry: entry)
        }
        .configurationDisplayName(Text("widget_name"))
        .description(Text("widget_description"))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SpendingEntry: TimelineEntry {
    let date: Date
    /// Nil: nothing to show yet.
    let figures: WidgetSnapshot.Figures?
}

struct SpendingProvider: TimelineProvider {

    /// The gallery's preview: made-up figures, as every example in Riyal is.
    func placeholder(in context: Context) -> SpendingEntry {
        SpendingEntry(date: Date(), figures: WidgetSnapshot.Figures(
            currency: "OMR", spentMinor: 182_500,
            budget: WidgetSnapshot.BudgetFigures(capMinor: 300_000, spentMinor: 142_000, daysLeft: 12)))
    }

    func getSnapshot(in context: Context, completion: @escaping (SpendingEntry) -> Void) {
        if context.isPreview, read() == nil {
            completion(placeholder(in: context))
        } else {
            completion(entry(at: Prefs.nowMillis(), read()))
        }
    }

    /// One entry now and one at each moment the figures change by themselves (midnights,
    /// for the days left, up to the new month). The app reloads the widget whenever a
    /// record changes them otherwise, so nothing else is asked of iOS.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SpendingEntry>) -> Void) {
        let snapshot = read()
        let now = Prefs.nowMillis()
        let entries = [entry(at: now, snapshot)]
            + WidgetSnapshot.changes(after: now).map { entry(at: $0, snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func read() -> WidgetSnapshot? {
        WidgetSnapshot.decode(WidgetShare.snapshotFile.flatMap { try? Data(contentsOf: $0) })
    }

    private func entry(at millis: Int64, _ snapshot: WidgetSnapshot?) -> SpendingEntry {
        SpendingEntry(date: Date(timeIntervalSince1970: Double(millis) / 1000),
                      figures: snapshot?.figures(at: millis))
    }
}

// MARK: - Faces

struct SpendingView: View {
    let entry: SpendingEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    private var palette: Palette { scheme == .dark ? .dark : .light }

    var body: some View {
        Group {
            if let figures = entry.figures {
                switch family {
                case .systemMedium: medium(figures)
                default: small(figures)
                }
            } else {
                empty
            }
        }
        .containerBackground(for: .widget) { Color(widgetARGB: palette.surface) }
    }

    /// Spent, large; under it what is left of the budget with its bar.
    private func small(_ f: WidgetSnapshot.Figures) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label("widget_spent")
            amount(f.spentMinor, f.currency, size: 26)
                .foregroundStyle(Color(widgetARGB: palette.onSurface))
            Spacer(minLength: 0)
            if let b = f.budget {
                label(b.over ? "widget_over" : "widget_left")
                amount(abs(b.leftMinor), f.currency, size: 17)
                    .foregroundStyle(b.over ? Color(widgetARGB: palette.error) : Color(widgetARGB: palette.onSurface))
                bar(b)
            } else {
                label("widget_no_budget")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Spent on one side; the budget on the other, with its bar and the days left.
    private func medium(_ f: WidgetSnapshot.Figures) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                label("widget_spent")
                amount(f.spentMinor, f.currency, size: 28)
                    .foregroundStyle(Color(widgetARGB: palette.onSurface))
                Spacer(minLength: 0)
                Text("app_name")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color(widgetARGB: palette.primary))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                if let b = f.budget {
                    label(b.over ? "widget_over" : "widget_left")
                    amount(abs(b.leftMinor), f.currency, size: 22)
                        .foregroundStyle(b.over ? Color(widgetARGB: palette.error)
                                         : Color(widgetARGB: palette.onSurface))
                    Spacer(minLength: 0)
                    bar(b)
                    Text(verbatim: WidgetWords.plural("widget_days_left", b.daysLeft))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(widgetARGB: palette.onSurfaceVariant))
                } else {
                    label("widget_no_budget")
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("app_name")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(widgetARGB: palette.primary))
            Spacer(minLength: 0)
            Text("widget_open")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(widgetARGB: palette.onSurfaceVariant))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func label(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(widgetARGB: palette.onSurfaceVariant))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }

    /// An amount with its currency's drawn sign, as the app writes money.
    private func amount(_ minor: Int64, _ currency: String, size: CGFloat) -> some View {
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        return MoneyLine.text(MoneyWriting.amount(minor, currency, sign: .NONE), font: font, scale: displayScale)
            .font(Font(font as CTFont))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: MoneyWriting.spoken(minor, currency, sign: .NONE)))
    }

    /// How much of the budget is gone: the system's bar, in the app's tone for where it
    /// stands (red over, gold otherwise).
    private func bar(_ b: WidgetSnapshot.BudgetFigures) -> some View {
        ProgressView(value: b.fraction)
            .progressViewStyle(.linear)
            .tint(b.over ? Color(widgetARGB: palette.error) : Color(widgetARGB: palette.primary))
    }
}

// MARK: - Helpers

/// The widget's words with a number in them, Latin digits as Riyal writes every number
/// (the app's `AppStrings`, for the widget's own table).
enum WidgetWords {
    static func plural(_ key: String, _ n: Int) -> String {
        let format = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
        return String(format: format, locale: Dates.latinDigits(Locale.current), n)
    }
}

extension Color {
    /// An Android colour, `0xAARRGGBB` (the app's `Color(argb:)`, which the widget doesn't
    /// compile).
    init(widgetARGB argb: Int32) {
        let v = UInt32(bitPattern: argb)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: Double(v >> 24) / 255)
    }
}
