import Observation
import RiyalEngine
import SwiftUI
import UIKit

/// An amount as people expect to see money written: the figure with the currency's own
/// sign (the rial sign for rials) rather than its code. Android's `MoneyText`; the layout
/// rules are the engine's `MoneyWriting`.
///
/// `roll`: digits roll to a new value, up when it grows and down when it shrinks, rather
/// than being swapped. For the few headline figures that change in front of the user, as
/// a period is picked or a scan lands; a list row keeps still. iOS rolls them with its own
/// numeric-text transition, at Android's timing; when one rolls in from zero follows
/// Android (`Rolls`).
struct MoneyText: View {
    let minor: Int64
    let currency: String
    var sign: MoneySign = .NEGATIVE
    var style: UIFont.TextStyle = .body
    var weight: Int = 400
    var roll = false
    /// Too wide for its room: drawn smaller, in steps, down to about half.
    var shrink = false

    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.displayScale) private var scale
    @Environment(\.layoutDirection) private var direction
    @State private var shown: Int64?
    @State private var rolls = Rolls.shared

    var body: some View {
        let font = RiyalFont.uiFont(style, weight: weight, dynamicType: dynamicType, boldText: legibility == .bold)
        let value = roll ? (shown ?? minor) : minor
        Group {
            if shrink {
                // The full size whenever it fits, then smaller steps. Not
                // `minimumScaleFactor`: on a line with a drawn sign it shrank figures that
                // had room (H's iPhone check, the demo screenshots).
                ViewThatFits(in: .horizontal) {
                    line(value, font)
                    line(value, font.withSize(font.pointSize * 0.8))
                    // Last, and allowed to give way a little more, so it never overflows.
                    line(value, font.withSize(font.pointSize * 0.6), fixed: false)
                        .minimumScaleFactor(0.5)
                }
            } else {
                line(value, font)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: MoneyWriting.spoken(minor, currency, sign: sign)))
        .onAppear {
            guard roll else { return }
            if Rolls.shared.armed() { rollIn() } else { shown = minor }
        }
        .onChange(of: minor) { _, now in
            guard roll else { return }
            withAnimation(Rolls.spin) { shown = now }
        }
        .onChange(of: rolls.generation) { _, _ in
            if roll { rollIn() }
        }
    }

    /// The amount on one line at `font`, digits rolling when they change.
    /// `fixed`: at its own width, never squeezed, so `ViewThatFits` sees whether it fits.
    private func line(_ value: Int64, _ font: UIFont, fixed: Bool = true) -> some View {
        MoneyLine.text(MoneyWriting.amount(value, currency, sign: sign), font: font, scale: scale,
                       direction: direction)
            .font(Font(font as CTFont))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize(horizontal: fixed, vertical: false)
            .contentTransition(.numericText(value: Double(value)))
    }

    /// From zero to the figure, as when the app starts or a scan lands.
    private func rollIn() {
        shown = 0
        DispatchQueue.main.async {
            withAnimation(Rolls.spin) { shown = minor }
        }
    }
}

/// What an amount is on its screen, which sets its size: one scale for the whole app, so
/// a list row's amount reads the same on every tab and every figure grows with Dynamic
/// Type (owner, 2026-12-17: numbers were small across the app; iOS reads `.body`, 17 pt,
/// as normal text).
enum MoneyRole: CaseIterable {
    /// The one figure a screen is about: Home's net, a total at the head of a page.
    case hero
    /// A card's figures: Home's money out and in, a summary's totals.
    case figure
    /// A list row's amount: never smaller than the row's own text.
    case row
    /// A second amount beside a first: the charge in its own currency, a share.
    case second

    var style: UIFont.TextStyle {
        switch self {
        case .hero: .largeTitle
        case .figure: .title2
        case .row: .body
        case .second: .subheadline
        }
    }

    var weight: Int {
        switch self {
        case .hero: 700
        case .figure, .row: 600
        case .second: 400
        }
    }
}

extension MoneyText {
    /// An amount at its role's size. Every role shrinks a figure too wide for its room
    /// (down to half) rather than cutting it.
    init(minor: Int64, currency: String, sign: MoneySign = .NEGATIVE, role: MoneyRole, roll: Bool = false) {
        self.init(minor: minor, currency: currency, sign: sign, style: role.style, weight: role.weight,
                  roll: roll, shrink: true)
    }
}

/// When figures roll in from zero: for a moment after the app starts, and after each scan
/// or refresh lands, when `replay()` also rolls every rolling figure on screen in again. A
/// figure that appears outside those moments shows its value at once.
@Observable
final class Rolls {
    static let shared = Rolls()

    /// NumberFlow's timing, as Android has it: 900 ms, easing out hard so a spin settles
    /// rather than stops.
    static let spin = Animation.timingCurve(0.25, 1, 0.5, 1, duration: 0.9)

    /// How long after a start or a refresh a figure that appears still rolls in.
    private static let window: TimeInterval = 1.5

    private(set) var generation = 0
    @ObservationIgnored private var armedUntil = ProcessInfo.processInfo.systemUptime + Rolls.window

    func armed() -> Bool {
        ProcessInfo.processInfo.systemUptime < armedUntil
    }

    func replay() {
        armedUntil = ProcessInfo.processInfo.systemUptime + Rolls.window
        generation += 1
    }
}

/// A sentence that has amounts in it ("Over by OMR 4.500") with each one written the way
/// `MoneyText` writes it. For text built from strings around `Money.format`, so no
/// sentence has to be taken apart by hand to put a sign in it. Android's `MoneyAwareText`.
struct MoneyAwareText: View {
    let text: String
    var style: UIFont.TextStyle = .body
    var weight: Int = 400

    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.displayScale) private var scale
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let font = RiyalFont.uiFont(style, weight: weight, dynamicType: dynamicType, boldText: legibility == .bold)
        // In the screen's direction: a line of amounts alone ("− 12.500 · − 3.000", a day's
        // spending) has no word to set it by.
        MoneyLine.text(MoneyWriting.sentence(text, rightToLeft: direction == .rightToLeft),
                       font: font, scale: scale, direction: direction)
            .font(Font(font as CTFont))
            .accessibilityLabel(Text(verbatim: text))
    }
}

/// A currency's sign on its own, for a field's suffix or a picker row: the drawn sign where
/// there is one, the written symbol where not. Android's `CurrencySign`.
struct CurrencySign: View {
    let code: String
    var style: UIFont.TextStyle = .body
    var weight: Int = 400

    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.displayScale) private var scale
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let font = RiyalFont.uiFont(style, weight: weight, dynamicType: dynamicType, boldText: legibility == .bold)
        MoneyLine.text([Currencies.of(code)?.symbol != nil ? .sign(code) : .text(Currencies.of(code)?.glyph ?? code)],
                       font: font, scale: scale, direction: direction)
            .font(Font(font as CTFont))
            .accessibilityLabel(Text(verbatim: code))
    }
}
