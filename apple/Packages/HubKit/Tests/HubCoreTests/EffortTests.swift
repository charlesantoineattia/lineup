import Foundation
import Testing
@testable import HubCore

@Suite("effortWord, effortHue, quick notes, feelings")
struct EffortTests {
    @Test func wordsOfTheHighestThresholdReached() {
        #expect([1, 3, 6, 7, 9, 10].map(EffortScale.word) == ["Très facile", "Facile", "Modéré", "Dur", "Très dur", "À bloc"])
        #expect(EffortScale.word(2) == "Très facile")
        #expect(EffortScale.word(8) == "Dur")
        #expect(EffortScale.word(0) == nil)
    }

    @Test func hueFromGreenToRed() {
        #expect(EffortScale.hue(1) == 140)
        #expect(EffortScale.hue(10) == 0)
        #expect((1...10).map(EffortScale.hue) == [140, 124, 109, 93, 78, 62, 47, 31, 16, 0])
        #expect(EffortScale.hue(-3) == 140 && EffortScale.hue(42) == 0)
    }

    @Test func theTrackHasTenSegments() {
        #expect(EffortScale.rpe(atFraction: 0) == 1)
        #expect(EffortScale.rpe(atFraction: 0.099) == 1)
        #expect(EffortScale.rpe(atFraction: 0.1) == 2)
        #expect(EffortScale.rpe(atFraction: 0.65) == 7)
        #expect(EffortScale.rpe(atFraction: 1) == 10)
        #expect(EffortScale.rpe(atFraction: -0.4) == 1 && EffortScale.rpe(atFraction: 3) == 10)
        #expect(EffortScale.rpe(atFraction: .nan) == 1)
        #expect(EffortScale.rpe(atFraction: 1e30) == 10 && EffortScale.rpe(atFraction: -1e30) == 1)
    }

    @Test func numberKeysRate() {
        #expect((0...9).map(EffortScale.rpe(forDigit:)) == [10, 1, 2, 3, 4, 5, 6, 7, 8, 9])
        #expect(EffortScale.rpe(forDigit: 11) == nil)
    }

    @Test func quickNotesJoinWithCommas() {
        #expect(QuickNote.allCases.map(\.text) == ["Ça tire", "Douleur", "Trop lourd", "Trop léger", "Technique à revoir"])
        var note = ""
        note = QuickNote.pulls.toggled(in: note)
        #expect(note == "Ça tire")
        note = QuickNote.tooHeavy.toggled(in: note)
        #expect(note == "Ça tire, Trop lourd")
        #expect(QuickNote.tooHeavy.isSelected(in: note) && !QuickNote.pain.isSelected(in: note))
        note = QuickNote.pulls.toggled(in: note)
        #expect(note == "Trop lourd")
        #expect(QuickNote.pain.toggled(in: "genou gauche") == "genou gauche, Douleur")
        #expect(!QuickNote.pain.isSelected(in: "Douleurs"))
    }

    @Test("A note edited by hand: no space after the comma, spaces around, another case")
    func quickNotesInAHandEditedNote() {
        #expect(QuickNote.pain.isSelected(in: "Douleur,Trop lourd"))
        #expect(QuickNote.pain.toggled(in: "Douleur,Trop lourd") == "Trop lourd")
        #expect(QuickNote.pain.isSelected(in: " Douleur "))
        #expect(QuickNote.pain.toggled(in: " Douleur ") == "")
        #expect(QuickNote.pulls.isSelected(in: "ça tire, genou"))
        #expect(QuickNote.pulls.toggled(in: "ça tire, genou") == "genou")
        #expect(QuickNote.tooHeavy.toggled(in: "genou ,, ") == "genou, Trop lourd")
        #expect(QuickNote.pain.toggled(in: "Douleur, genou, douleur") == "genou")
    }

    @Test func feelings() {
        #expect(Feeling.allCases.map(\.label) == ["Très dur", "Dur", "Correct", "Bien", "Facile"])
        #expect(Feeling.allCases.map(\.rawValue) == [1, 2, 3, 4, 5])
        #expect(Feeling(logValue: 0) == nil && Feeling(logValue: nil) == nil && Feeling(logValue: 4) == .good)
        #expect(Feeling.choice(after: .good, current: nil) == .good)
        #expect(Feeling.choice(after: .good, current: .good) == nil)
        #expect(Feeling.choice(after: .easy, current: .good) == .easy)
    }
}
