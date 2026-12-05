import Foundation
import Testing
@testable import HubDesign

@Suite("Workout components")
struct WorkoutComponentTests {
    @Test("The number on every effort fill keeps 4.5:1 in both appearances", arguments: 1...10)
    func effortInk(rpe: Int) {
        let palette = EffortPalette(value: rpe)
        for lightness in [0.40, 0.52, 0.32, 0.60] {
            let fill = EffortPalette.luminance(palette.rgb(lightness: lightness))
            let white = HubColors.inkWhite(on: palette, lightness: lightness)
            let inkLuminance = EffortPalette.luminance((white, white, white))
            let (light, dark) = (max(fill, inkLuminance), min(fill, inkLuminance))
            #expect((light + 0.05) / (dark + 0.05) >= 4.5, "effort \(rpe) at lightness \(lightness)")
        }
    }

    @Test("The workout words resolve from their own table")
    func copy() {
        #expect(WorkoutCopy.effortLabel == "Ressenti")
        #expect(WorkoutCopy.effortValue(7) == "7 sur 10, Dur")
        #expect(WorkoutCopy.roundShort(2) == "T2")
        #expect(WorkoutCopy.pillLabel(round: 1, rpe: 7, hasNote: false) == "Tour 1, effort 7")
        #expect(WorkoutCopy.pillLabel(round: 3, rpe: nil, hasNote: false) == "Tour 3, pas noté")
        #expect(WorkoutCopy.pillLabel(round: 2, rpe: nil, hasNote: true) == "Tour 2, note seulement")
    }
}
