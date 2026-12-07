import Foundation
import Testing

@testable import HubStore

/// The identifiers a build keeps its data under, and the preference an earlier build named
/// differently (ARCHITECTURE §0, "Installing over an existing build").
struct IdentityTests {
    @Test("Without the build's Info.plist keys, the generic defaults")
    func defaults() {
        #expect(LineupIdentity.appGroup == "group.org.example.lineup")
        #expect(LineupIdentity.keychainService == "org.example.lineup")
        #expect(LineupIdentity.idPrefix == "lineup")
        #expect(LineupIdentity.scoped("attention") == "lineup.attention")
        #expect(LineupIdentity.scoped("control.timer", prefix: "com.example.app") == "com.example.app.control.timer")
        #expect(StorageLocation.appGroup == LineupIdentity.appGroup)
        #expect(KeychainStore.service == LineupIdentity.keychainService)
    }

    @Test("An unexpanded or empty build setting is not taken for a value")
    func unexpandedSettings() {
        #expect(LineupIdentity.value(for: "LineupIDPrefix") == nil)
    }

    @Test("The work titles choice an earlier build stored under another key is kept")
    func legacyHideTitles() throws {
        func decode(_ json: String) throws -> Preferences {
            try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        }
        #expect(try decode(#"{"hide_acme_titles": false}"#).hideWorkTitles == false)
        #expect(try decode(#"{"hide_work_titles": true, "hide_acme_titles": false}"#).hideWorkTitles)
        #expect(try decode(#"{"hide__titles": false}"#).hideWorkTitles)
        #expect(try decode("{}").hideWorkTitles)
        let written = try JSONEncoder().encode(try decode(#"{"hide_acme_titles": false}"#))
        #expect(try JSONDecoder().decode(Preferences.self, from: written).hideWorkTitles == false)
    }
}
