import RiyalEngine
import SwiftUI

extension LocalDate {
    /// The start of this day, as a `Date` for formatting and pickers.
    func date(_ zone: TimeZone = .current) -> Date {
        Date(timeIntervalSince1970: Double(atStartOfDay(zone)) / 1000)
    }

    static func of(_ date: Date, _ zone: TimeZone = .current) -> LocalDate {
        .of(Int64((date.timeIntervalSince1970 * 1000).rounded(.down)), zone)
    }
}

extension TimeSlice {
    /// What the period bar says: "October 2026", "Last 3 months", "1 Oct 26 to 7 Oct 26".
    var title: String {
        switch name {
        case .month(let m):
            return Dates.pattern("MMMM yyyy").string(from: m.atDay(1).date(zone))
        case .days(let a, let b):
            let f = Dates.pattern("d MMM yy")
            return Words.string("period_range", f.string(from: a.date(zone)), f.string(from: b.date(zone)))
        case .lastMonths(let n):
            return Words.string("period_last_n_months", n)
        case .year(let y):
            return String(y)
        case .allTime:
            return Words.string("period_all_time")
        }
    }

    /// The days it covers, first to last: "1 Oct to 31 Oct 2026".
    var span: String {
        let first = firstDay, last = lastDay
        let from = Dates.pattern(first.year == last.year ? "d MMM" : "d MMM yyyy").string(from: first.date(zone))
        return Words.string("period_range", from, Dates.pattern("d MMM yyyy").string(from: last.date(zone)))
    }

    func covers(sameDaysAs other: TimeSlice) -> Bool {
        start == other.start && endExclusive == other.endExclusive
    }
}

/// The period control on Home, Analysis, the budget and a category page: chevrons step by
/// the period's own length, and the middle opens the date tiles plus a range of one's
/// own (Android's `PeriodBar`).
struct PeriodBar: View {
    @Binding var slice: TimeSlice
    let txns: [Txn]
    var allowFuture = false

    @State private var picking = false
    @State private var ranging = false
    /// The custom tile was chosen: the range sheet opens once the tiles' sheet has gone
    /// (asked for while it is still closing, iOS may drop it).
    @State private var rangeNext = false
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        HStack {
            // Every bar sits in a List row, and a row fires each of its plain-styled
            // buttons on any tap: back and forward then undid each other. Borderless
            // buttons take only their own taps.
            Button { slice = slice.shifted(back: true) } label: {
                Image(systemName: "chevron.backward")
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("period_earlier"))
            .accessibilityIdentifier("period-back")
            Spacer(minLength: 4)
            Button { picking = true } label: {
                HStack(spacing: 8) {
                    // At the largest sizes the period's name needs the room more than its icons.
                    if !dynamicType.isAccessibilitySize { Image(systemName: "calendar") }
                    // One line, drawn smaller if need be: a month's name broken over two
                    // lines read as "Decem-ber 20…" at the largest size.
                    Text(verbatim: slice.title)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !dynamicType.isAccessibilitySize {
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    }
                }
                .riyalFont(.subheadline, weight: 500)
            }
            .glassButton()
            .buttonBorderShape(.capsule)
            .accessibilityHint(Text("period_pick"))
            .accessibilityIdentifier("period-title")
            Spacer(minLength: 4)
            Button { slice = slice.shifted(back: false) } label: {
                Image(systemName: "chevron.forward")
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(!allowFuture && slice.endExclusive > Prefs.nowMillis())
            .accessibilityLabel(Text("period_later"))
            .accessibilityIdentifier("period-forward")
        }
        .sheet(isPresented: $picking, onDismiss: {
            if rangeNext {
                rangeNext = false
                ranging = true
            }
        }) {
            PresetSheet(title: Text("period_pick"), presets: presets)
        }
        .sheet(isPresented: $ranging) {
            RangeSheet(initial: slice, allowFuture: allowFuture) { slice = $0 }
        }
    }

    private var presets: [Preset] {
        let now = YearMonth.of(Prefs.nowMillis())
        let choices: [(String, String, TimeSlice)] = [
            ("calendar.day.timeline.left", Words.string("period_this_week"), .thisWeek()),
            ("calendar", Words.string("period_this_month"), .ofMonth(now)),
            ("calendar.badge.clock", Words.string("period_last_month"), .ofMonth(now.minusMonths(1))),
            ("calendar.badge.plus", Words.string("period_last_n_months", 3), .lastMonths(3)),
            ("calendar.badge.plus", Words.string("period_last_n_months", 6), .lastMonths(6)),
            ("calendar.circle", Words.string("period_this_year"), .thisYear()),
            ("infinity", Words.string("period_all_time"), .allTime(txns)),
        ]
        let custom = !choices.contains { $0.2.covers(sameDaysAs: slice) }
        return choices.map { symbol, name, choice in
            Preset(symbol: symbol, title: name, detail: choice.span, selected: choice.covers(sameDaysAs: slice)) {
                slice = choice
                picking = false
            }
        } + [Preset(symbol: "square.and.pencil", title: Words.string("period_custom"),
                    detail: custom ? slice.span : Words.string("period_custom_detail"), selected: custom) {
            rangeNext = true
            picking = false
        }]
    }
}

/// One choice among a few: an icon to find it by, what it is, and what it covers.
struct Preset: Identifiable {
    let symbol: String
    let title: String
    /// What it covers, in dates where it has them.
    let detail: String
    let selected: Bool
    let action: () -> Void

    var id: String { title }
}

/// Choices as tiles, two to a row: an icon, the name, and the dates each covers, so
/// "Last 3 months" says which three. The one in use is filled in (Android's `PresetGrid`).
struct PresetGrid: View {
    let presets: [Preset]

    @Environment(\.riyal) private var colors

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Array(presets.enumerated()), id: \.element.id) { index, p in
                Button(action: p.action) {
                    VStack(alignment: .leading, spacing: 0) {
                        Image(systemName: p.symbol)
                            .font(.title3)
                            .foregroundStyle(p.selected ? colors.onPrimaryContainer : colors.primary)
                            .padding(.bottom, 10)
                        Text(verbatim: p.title)
                            .riyalFont(.subheadline, weight: 500)
                            .lineLimit(1)
                        // Two lines kept whether or not they are filled, so every tile is
                        // the same size and the grid reads as a grid.
                        Text(verbatim: p.detail)
                            .riyalFont(.footnote)
                            .foregroundStyle(p.selected ? colors.onPrimaryContainer : colors.onSurfaceVariant)
                            .lineLimit(2, reservesSpace: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .foregroundStyle(p.selected ? colors.onPrimaryContainer : colors.onSurface)
                    .background(p.selected ? colors.primaryContainer : colors.surfaceContainerHigh,
                                in: .rect(cornerRadius: 12))
                    .contentShape(.rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(p.selected ? .isSelected : [])
                .accessibilityIdentifier("preset-\(index)")
            }
        }
    }
}

/// `PresetGrid` in a sheet under its title, for a choice opened from elsewhere.
struct PresetSheet: View {
    let title: Text
    let presets: [Preset]

    var body: some View {
        NavigationStack {
            ScrollView {
                PresetGrid(presets: presets).padding(16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// A range of one's own: the first and the last day.
private struct RangeSheet: View {
    let allowFuture: Bool
    let onApply: (TimeSlice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var first: Date
    @State private var last: Date

    init(initial: TimeSlice, allowFuture: Bool, onApply: @escaping (TimeSlice) -> Void) {
        self.allowFuture = allowFuture
        self.onApply = onApply
        _first = State(initialValue: initial.firstDay.date(initial.zone))
        _last = State(initialValue: min(initial.lastDay.date(initial.zone), allowFuture ? .distantFuture : Date()))
    }

    var body: some View {
        let latest = allowFuture ? Date.distantFuture : Date()
        NavigationStack {
            Form {
                DatePicker(selection: $first, in: ...latest, displayedComponents: .date) {
                    Text("period_first_day", tableName: "IOS")
                }
                .latinDigits()
                DatePicker(selection: $last, in: first...max(first, latest), displayedComponents: .date) {
                    Text("period_last_day", tableName: "IOS")
                }
                .latinDigits()
            }
            .navigationTitle(Text("period_custom"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onApply(.ofDays(.of(first), .of(max(first, last))))
                        dismiss()
                    } label: { Text("action_apply") }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
