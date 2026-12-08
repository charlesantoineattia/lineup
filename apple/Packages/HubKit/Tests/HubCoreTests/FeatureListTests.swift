import Foundation
import HubFixtures
import Testing

@testable import HubCore

@Suite("Réglages › Fonctionnalités as the user reads it (hub-api.md §2.5, §2.6)")
struct FeatureListTests {
    @Test("Each feature has one clear state: on, off, to connect, on each device")
    func kinds() throws {
        let list = try Fixtures.decode(FeatureList.self, from: "features")
        let byName = Dictionary(uniqueKeysWithValues: list.features.map { ($0.name, $0) })
        #expect(byName["reminders"]?.kind == .on && byName["reminders"]?.hasSwitch == true)
        #expect(byName["sessions"]?.kind == .off && byName["sessions"]?.hasSwitch == true)
        #expect(byName["jobs"]?.kind == .toConnect && byName["jobs"]?.hasSwitch == false)
        #expect(byName["push"]?.kind == .onEachDevice && byName["push"]?.hasSwitch == false)
        #expect(byName["handoff_signing"]?.kind == .off && byName["handoff_signing"]?.setOnServerOnly == true)
        // Every row says what it does in its own words.
        let lines = list.features.compactMap(\.summary)
        #expect(lines.count == list.features.count && Set(lines).count == lines.count)
    }

    @Test("A hub that serves its features without letting the app switch them shows them on")
    func servedButNotSwitchable() throws {
        let list = try Fixtures.decode(FeatureList.self, from: "features-compat")
        let byName = Dictionary(uniqueKeysWithValues: list.features.map { ($0.name, $0) })
        #expect(byName["reminders"]?.kind == .on && byName["reminders"]?.hasSwitch == false)
        #expect(byName["chat"]?.kind == .on)
        #expect(byName["push"]?.kind == .onEachDevice)
        #expect(byName["car"]?.kind == .toConnect)
        #expect(list.features.filter { $0.served }.allSatisfy { $0.kind == .on || $0.kind == .onEachDevice })
        // No group named by the hub: one list, no heading.
        let groups = list.grouped(other: "Autres")
        #expect(groups.count == 1 && groups[0].label == nil)
    }

    @Test("Grouped as the setup, in its order, what is still to connect last in a group")
    func groups() throws {
        let list = try Fixtures.decode(FeatureList.self, from: "features")
        let groups = list.grouped(other: "Autres")
        #expect(groups.map(\.key) == ["learns", "talk", "mail_calendar", "home_car", "health_outdoors", "places", "work_code", "money", "web_browser"])
        #expect(groups.first?.label == "Ce qu'il apprend de vous")
        let work = try #require(groups.first { $0.key == "work_code" })
        #expect(work.features.last?.name == "jobs")
        #expect(work.features.first?.name == "reminders")
    }

    @Test("A feature newer than the app goes under Autres, after the setup's groups")
    func unknownGroup() {
        let list = FeatureList(features: [
            FeatureState(name: "zeta", label: "Zêta", on: true, served: true, switchable: true),
            FeatureState(name: "meals", label: "Repas", on: true, served: true, switchable: true, group: "health_outdoors", groupLabel: "Santé"),
        ])
        let groups = list.grouped(other: "Autres")
        #expect(groups.map(\.label) == ["Santé", "Autres"])
    }

    @Test("The guide of a feature is its published page")
    func docs() {
        #expect(FeatureDocs.url("meals.md")?.absoluteString == "https://lineup-agent.tech/docs/meals/")
        #expect(FeatureDocs.url("hub-api.md#21-portrait")?.absoluteString == "https://lineup-agent.tech/docs/hub-api/")
        #expect(FeatureDocs.url(nil) == nil && FeatureDocs.url("../x") == nil)
    }

    @Test("GET /to-connect decodes")
    func toConnect() throws {
        let list = try Fixtures.decode(ToConnectList.self, from: "to-connect")
        #expect(list.count == 3 && list.items.map(\.key) == ["mail", "calendar", "drives"])
        #expect(list.items[0].groupLabel == "Mails et agenda" && list.items[0].doc == "mail-calendar.md")
    }
}
