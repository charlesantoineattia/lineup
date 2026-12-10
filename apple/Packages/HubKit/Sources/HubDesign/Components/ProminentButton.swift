import SwiftUI

extension View {
    /// The app's filled button: the tint, its label in `onTint` (DESIGN §14). The system label of
    /// `.borderedProminent` stays white, which reads 3.4:1 on the dark tint and 2.3:1 on the
    /// dark increased-contrast tint (#A5A3FF); `onTint` is the dark ink there (U14).
    /// On the Mac the system label is kept: the bezel of a window that is not key turns grey and
    /// the label switches with it, which a fixed colour would not.
    public func hubProminentButton() -> some View {
        #if os(iOS)
        buttonStyle(.borderedProminent).tint(Color.hub.tint).foregroundStyle(Color.hub.onTint)
        #else
        buttonStyle(.borderedProminent).tint(Color.hub.tint)
        #endif
    }
}
