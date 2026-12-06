import CoreGraphics

/// The few sizes of the Sport screens that `HubDesign` has no token for yet, kept in one place
/// so the merge can move them into `Metrics.swift`. Views use these names, never the numbers.
enum SportMetrics {
    /// The widest a card feed grows on a large window before it stays centred.
    static let feedMaxWidth: CGFloat = 1160
    /// The content width from which a card feed shows two columns.
    #if os(macOS)
    static let twoColumns: CGFloat = 860
    #else
    static let twoColumns: CGFloat = 560
    #endif
    /// The rounded tile that leads Sport rows, before Dynamic Type scales it.
    static let symbolTile: CGFloat = 36
    /// A day of the week strip, before Dynamic Type scales it.
    static let weekDay: CGFloat = 38
    /// The exercise picture's height in the exercise sheet.
    static let exerciseImageHeight: CGFloat = 260
    /// The minutes field of the log form.
    static let minutesField: CGFloat = 64

    /// Sheets on the Mac: the log form, the exercise sheet and the effort editor.
    static let formSheetMin = CGSize(width: 460, height: 560)
    static let formSheetIdealWidth: CGFloat = 560
    static let exerciseSheetMin = CGSize(width: 440, height: 520)
    static let effortSheetMin = CGSize(width: 420, height: 440)
}
