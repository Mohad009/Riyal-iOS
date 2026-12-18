import RiyalEngine
import SwiftUI

/// The app opening, after Android's `LaunchSplash` (itself after firePOS's): the rial sign
/// drawn as a line, its outline traced by a pen that runs once round it, then holds, fades
/// and starts again for as long as the app is still loading. Once `ready` (the records read
/// from disk) the trace in hand finishes, the sign fills in, and the splash scales down a
/// touch as it fades (`onLeaving`, then `onGone`).
///
/// It sits over the tabs from the first frame on the system launch screen's own colour
/// (`SplashBackground`), so the two read as one, and Home is built underneath it while it
/// plays. With Reduce Motion on, the sign is shown whole and the splash only fades.
struct LaunchSplash: View {
    let ready: () -> Bool
    let onLeaving: () -> Void
    let onGone: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var trace: CGFloat = 0
    @State private var ink: Double = 1
    @State private var fill: Double = 0
    @State private var brand: Double = 0
    @State private var leave: Double = 0

    /// firePOS's splash easing and timing: a deliberate trace, a hold, a fade, again.
    private static func ease(_ ms: Int) -> Animation { .timingCurve(0.4, 0, 0.2, 1, duration: Double(ms) / 1000) }
    static let TRACE_MS = 1_100
    static let HOLD_MS = 700
    static let FADE_MS = 350
    static let LEAVE_MS = 350
    /// However slow the phone, the app opens after this; the store is nearly always far sooner.
    static let LONGEST_MS = 4_000

    static let LINE: CGFloat = 2.5

    /// Android's `splash_background`, light and dark (also `SplashBackground` in the assets).
    static func background(_ scheme: ColorScheme) -> Int32 {
        scheme == .dark ? Int32(bitPattern: 0xFF0E_1414) : Int32(bitPattern: 0xFFE9_F5F5)
    }

    /// Android's `brand_teal`.
    static let BRAND_TEAL = Int32(bitPattern: 0xFF00_796B)

    var body: some View {
        let background = Self.background(scheme)
        // The brand teal, lightened on the dark splash or darkened on the light one, until
        // the name reads as text does: 4.5:1.
        let teal = Color(argb: Contrast.legibleOn(Self.BRAND_TEAL, background, Contrast.TEXT_CONTRAST))
        // The icon's teal alone: the app's other colours are the system's now.
        let pen = teal
        ZStack {
            Color(argb: background)
            VStack(spacing: 20) {
                ZStack {
                    RialSign().fill(pen).opacity(fill)
                    RialSign()
                        .trim(from: 0, to: trace)
                        .stroke(pen, style: StrokeStyle(lineWidth: Self.LINE, lineCap: .round, lineJoin: .round))
                        .opacity(ink)
                }
                .padding(Self.LINE)
                .frame(width: 150, height: 80)
                // The sign never turns round, in Arabic either.
                .drawnAsIs()
                Text("app_name")
                    .riyalFont(.title1, weight: 700)
                    .foregroundStyle(teal)
                    .opacity(brand)
                    .offset(y: (1 - brand) * 10)
            }
            .accessibilityHidden(true)
        }
        .ignoresSafeArea()
        .opacity(1 - leave)
        .scaleEffect(reduceMotion ? 1 : 1 - 0.06 * leave)
        .task { await play() }
    }

    private func sleep(_ ms: Int) async {
        try? await Task.sleep(for: .milliseconds(ms))
    }

    private func now() -> Int { Int(ProcessInfo.processInfo.systemUptime * 1000) }

    private func play() async {
        let start = now()
        if reduceMotion {
            brand = 1
            fill = 1
            while !ready() && now() - start < Self.LONGEST_MS { await sleep(50) }
        } else {
            Task {
                await sleep(450)
                withAnimation(Self.ease(500)) { brand = 1 }
            }
            while true {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    ink = 1
                    trace = 0
                }
                withAnimation(Self.ease(Self.TRACE_MS)) { trace = 1 }
                await sleep(Self.TRACE_MS)
                if ready() || now() - start > Self.LONGEST_MS { break }
                await sleep(Self.HOLD_MS)
                if ready() { break }
                withAnimation(Self.ease(Self.FADE_MS)) { ink = 0 }
                await sleep(Self.FADE_MS + 150)
            }
            withAnimation(Self.ease(300)) { fill = 1 }
            await sleep(300 + 120)
        }
        onLeaving()
        withAnimation(Self.ease(Self.LEAVE_MS)) { leave = 1 }
        await sleep(Self.LEAVE_MS)
        onGone()
    }
}

/// The Omani rial sign as the app icon draws it (Android's `ic_launcher_foreground`, which
/// the splash traces), fitted by its own bounds.
struct RialSign: Shape {
    static let DATA =
        "M259.9,219.89c-.63-49.2,11.44-95.41,35.76-137.75C331.7,19.4,371.24-.36,439.78,34.99c10.67,5.5," +
        "53.6,35.43,57.81,44.54,5.03,10.87-27.48,103.87-29.11,122.3-34.69-37.51-99.37-98.66-154.85-69.62" +
        "-45.05,23.58-12.02,62.54,11.46,87.68h406.25l-39.14,70.23-289.2-2c-1.11,4.66.87,3.3,2.53,4.6," +
        "12.44,9.72,80.97,31.54,94.75,31.54l172.05,1.99-39.49,71.25H10.03l39.24-71.24h272.14l-37.11-36.13" +
        "H69.33l39.23-70.23h151.33Z"

    /// The path moved so its bounds start at the origin, in a viewport the size of them.
    static let vector: VectorPath = {
        let raw = try! VectorPath(DATA, width: 1, height: 1)
        let b = raw.bounds
        return try! VectorPath(DATA, width: b.maxX - b.minX, height: b.maxY - b.minY,
                               translateX: -b.minX, translateY: -b.minY)
    }()

    func path(in rect: CGRect) -> Path {
        Path(SignShape.cgPath(Self.vector, fitting: rect))
    }
}
