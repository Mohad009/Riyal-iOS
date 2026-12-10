import RiyalEngine
import SwiftUI

/// The category wheel on Analysis (Android's `CategoryWheel`): one round-ended arc per
/// category over a track, the middle free for `center`. It fills clockwise from the top,
/// slice after slice, with the rolling figures' timing: when first drawn, when a scan or
/// refresh lands (`Rolls`), and when its slices change. Reduce Motion shows it whole.
struct CategoryWheel<Center: View>: View {
    let slices: [Stats.Slice]
    var size: CGFloat = 210
    var thickness: CGFloat = 16
    @ViewBuilder var center: () -> Center

    @Environment(\.riyal) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fill: Double = 0
    private let rolls = Rolls.shared

    var body: some View {
        let radius = (size - thickness) / 2
        // Degrees of arc one stroke-width covers on this ring: a round end reaches half of
        // that past each end of the arc it caps. And a 3-point gap between slices.
        let capDegrees = Float(thickness / radius) * 180 / .pi
        let gapDegrees = Float(3 / radius) * 180 / .pi
        let angles = wheelAngles(slices.map(\.fraction), minDegrees: capDegrees + gapDegrees + 0.5)

        ZStack {
            Circle()
                .stroke(colors.surfaceContainerHigh, lineWidth: thickness)
                .padding(thickness / 2)
            if slices.count == 1 {
                // One category is the whole circle: a ring, with no ends to round.
                WheelArc(fill: fill, from: 0, sweep: 360)
                    .stroke(colors.category(slices[0].categoryId), style: StrokeStyle(lineWidth: thickness, lineCap: .butt))
                    .padding(thickness / 2)
            } else {
                ForEach(Array(slices.enumerated()), id: \.element.categoryId) { i, s in
                    let start = angles.prefix(i).reduce(Float(0), +)
                    let sweep = max(angles[i] - capDegrees - gapDegrees, 0.01)
                    WheelArc(fill: fill, from: Double(start + (capDegrees + gapDegrees) / 2), sweep: Double(sweep))
                        .stroke(colors.category(s.categoryId), style: StrokeStyle(lineWidth: thickness, lineCap: .round))
                        .padding(thickness / 2)
                }
            }
            center()
        }
        .frame(width: size, height: size)
        .onAppear(perform: spin)
        .onChange(of: slices) { spin() }
        .onChange(of: rolls.generation) { spin() }
    }

    private func spin() {
        if reduceMotion {
            fill = 1
            return
        }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { fill = 0 }
        withAnimation(Rolls.spin) { fill = 1 }
    }
}

/// One slice: the part of `sweep` degrees from `from` (clockwise from the top) that the
/// fill has reached. A slice the fill hasn't reached draws nothing, so its round end isn't
/// left as a dot ahead of the fill.
private struct WheelArc: Shape {
    var fill: Double
    let from: Double
    let sweep: Double

    var animatableData: Double {
        get { fill }
        set { fill = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let shown = min(max(fill * 360 - from, 0), sweep)
        var p = Path()
        guard shown > 0 else { return p }
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                 startAngle: .degrees(from - 90), endAngle: .degrees(from - 90 + shown), clockwise: false)
        return p
    }
}
