import Foundation

/// The category wheel's slices, in degrees, from each category's share, none drawn
/// narrower than `minDegrees`. A round-ended arc is drawn `minDegrees` wide however small
/// its share, so without this a run of small categories would be dots drawn on top of
/// each other; the large slices give up the difference, in proportion.
///
/// Ported from Android's `wheelAngles` (`ui/compose/Indicators.kt`), in Float as it was.
public func wheelAngles(_ fractions: [Float], minDegrees: Float) -> [Float] {
    let n = fractions.count
    if n == 0 { return [] }
    let even = [Float](repeating: 360 / Float(n), count: n)
    if Float(n) * minDegrees >= 360 { return even }
    var angles = fractions.map { max($0 * 360, 0) }
    // Pinning one slice at the minimum shrinks the others, which can push another one
    // under it, so this settles in at most n rounds.
    for _ in 0..<n {
        let pinned = angles.map { $0 < minDegrees }
        let freeTotal = angles.indices.filter { !pinned[$0] }.reduce(Float(0)) { $0 + angles[$1] }
        if freeTotal <= 0 { return even }
        let scale = (360 - Float(pinned.filter { $0 }.count) * minDegrees) / freeTotal
        let next = angles.indices.map { pinned[$0] ? minDegrees : angles[$0] * scale }
        if next.indices.allSatisfy({ abs(next[$0] - angles[$0]) < 0.01 }) { return next }
        angles = next
    }
    return angles
}
