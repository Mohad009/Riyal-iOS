import Foundation

/// The pure parts of Android's `ui/compose/Bits.kt`.
public enum Bits {

    /// Four is the shortest run worth collapsing: it saves nothing below that, and real
    /// names do carry two or three capitals in a row.
    private static let maskedRun = JRegex("X{4,}")

    /// A masked counterparty name, shortened for display only.
    ///
    /// Omani banks blank the middle of a name ("ABCDXXXXXXXXXXWXYZ"), and sometimes all of
    /// it after the first few letters. Rendered whole, the X's fill the row and the end of
    /// the name, the half that identifies it, is what gets cut off. Collapsing the run
    /// puts both readable ends back on screen: "ABCD…WXYZ".
    ///
    /// Display only: rules and grouping key on the stored name, which stays as the
    /// message wrote it.
    public static func unmasked(_ name: String) -> String {
        maskedRun.replace(name.kTrim, "…")
    }
}
