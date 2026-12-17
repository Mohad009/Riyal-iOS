import SwiftUI

/// A determinate bar with its wave drawn but standing still: a goal's (Android's
/// `StillWaveBar`, Material's wavy bar at `waveSpeed = 0`). Saving towards something is a
/// way still to go, and the wave says so; it does not move, as nothing is happening while
/// it is looked at. Flat at either end, as Material draws it, so a goal not yet begun or
/// reached reads as a line. iOS has no wavy bar, so it is drawn here, to Material's sizes:
/// a 4 pt stroke, a 3 pt wave 40 pt long, a 4 pt gap before the track, and the track's
/// stop dot at its end.
struct StillWaveBar: View {
    let fraction: Double
    let color: Color

    @Environment(\.riyal) private var colors
    @Environment(\.layoutDirection) private var direction

    private static let stroke: CGFloat = 4
    private static let amplitude: CGFloat = 3
    private static let wavelength: CGFloat = 40
    private static let gap: CGFloat = 4

    var body: some View {
        let f = min(max(fraction, 0), 1)
        // Material's own rule: no wave near the ends.
        let amplitude = f <= 0.1 || f >= 0.95 ? 0 : Self.amplitude
        let track = colors.secondaryContainer
        // Plain values for the drawing, which may run off the main actor.
        let stroke = Self.stroke, wavelength = Self.wavelength, gap = Self.gap
        Canvas { context, size in
            let mid = size.height / 2
            let half = stroke / 2
            let style = StrokeStyle(lineWidth: stroke, lineCap: .round)
            let end = size.width * f
            if f > 0 {
                var wave = Path()
                let from = half
                let to = max(from, end - half)
                wave.move(to: CGPoint(x: from, y: mid))
                var x = from
                while x < to {
                    x = min(x + 1, to)
                    wave.addLine(to: CGPoint(x: x, y: mid + amplitude * sin(2 * .pi * (x - from) / wavelength)))
                }
                context.stroke(wave, with: .color(color), style: style)
            }
            let trackFrom = f > 0 ? end + gap + half : half
            let trackTo = size.width - half
            if trackFrom < trackTo {
                var line = Path()
                line.move(to: CGPoint(x: trackFrom, y: mid))
                line.addLine(to: CGPoint(x: trackTo, y: mid))
                context.stroke(line, with: .color(track), style: style)
                // The stop dot: where the bar is going.
                context.fill(Path(ellipseIn: CGRect(x: trackTo - half, y: mid - half, width: stroke, height: stroke)),
                             with: .color(color))
            }
        }
        .frame(height: Self.stroke + 2 * Self.amplitude)
        // Drawn left to right, then turned round in Arabic so it fills from the right:
        // left to SwiftUI, a drawing's direction is not one to count on.
        .drawnAsIs()
        .scaleEffect(x: direction == .rightToLeft ? -1 : 1, y: 1)
        .accessibilityElement()
        .accessibilityValue(Text(verbatim: Words.string("an_percent", Int(f * 100))))
    }
}
