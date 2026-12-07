import Foundation
import Testing
@testable import HubCore

@Suite("Universal links: https://<host>/lineup/<kind>/<rest> is hub://<kind>/<rest>")
struct UniversalLinkTests {
    let host = "hub.example.com"

    func hub(_ text: String, host: String? = nil) -> String? {
        UniversalLink.hubURL(for: URL(string: text)!, host: host ?? self.host)?.absoluteString
    }

    @Test("Every deep link of DESIGN §3.6 but pair maps to the same path")
    func sameDeepLinks() {
        let cases: [(String, String)] = [
            ("https://hub.example.com/lineup/pr/widgets-412-117f2240", "hub://pr/widgets-412-117f2240"),
            ("https://hub.example.com/lineup/review/a%2Fb", "hub://review/a%2Fb"),
            ("https://hub.example.com/lineup/run/r1", "hub://run/r1"),
            ("https://hub.example.com/lineup/issue/i1", "hub://issue/i1"),
            ("https://hub.example.com/lineup/reminder/appeler", "hub://reminder/appeler"),
            ("https://hub.example.com/lineup/handoff/h1", "hub://handoff/h1"),
            ("https://hub.example.com/lineup/session/s1?m=42", "hub://session/s1?m=42"),
            ("https://hub.example.com/lineup/guide/g1", "hub://guide/g1"),
            ("https://hub.example.com/lineup/log/b314700461e0", "hub://log/b314700461e0"),
            ("https://hub.example.com/lineup/workout/g1/2", "hub://workout/g1/2"),
            ("https://hub.example.com/lineup/meals/2026-11-26?new=photo", "hub://meals/2026-11-26?new=photo"),
            ("https://hub.example.com/lineup/meals", "hub://meals"),
            ("https://hub.example.com/lineup/timers", "hub://timers"),
            ("https://hub.example.com/lineup/note/acme-deploy-window", "hub://note/acme-deploy-window"),
            ("https://Hub.Example.com/lineup/today#top", "hub://today"),
            ("https://hub.example.com:443/lineup/pr/1", "hub://pr/1"),
        ]
        for (universal, deep) in cases {
            #expect(hub(universal) == deep, "\(universal)")
        }
    }

    @Test("Lineup's root opens Today")
    func rootIsToday() {
        #expect(hub("https://hub.example.com/lineup") == "hub://today")
        #expect(hub("https://hub.example.com/lineup/") == "hub://today")
    }

    @Test("Never a pairing link, whatever its case or query")
    func neverPairs() {
        #expect(hub("https://hub.example.com/lineup/pair?host=evil.example&code=K7M4P9X2QF") == nil)
        #expect(hub("https://hub.example.com/lineup/PAIR?host=evil.example&code=K7M4P9X2QF") == nil)
        #expect(hub("https://hub.example.com/lineup/Pair/x") == nil)
        #expect(hub("https://hub.example.com/lineup/%70air?host=evil.example&code=K7M4P9X2QF") == nil)
    }

    @Test("Other hosts, schemes, ports, credentials and paths are refused")
    func refusesTheRest() {
        #expect(hub("https://evil.example/lineup/pr/1") == nil)
        #expect(hub("https://hub.example.com.evil.example/lineup/pr/1") == nil)
        #expect(hub("http://hub.example.com/lineup/pr/1") == nil)
        #expect(hub("https://hub.example.com:8443/lineup/pr/1") == nil)
        #expect(hub("https://user:pw@hub.example.com/lineup/pr/1") == nil)
        #expect(hub("https://hub.example.com/guides/token/") == nil)
        #expect(hub("https://hub.example.com/lineupx/pr/1") == nil)
        #expect(hub("https://hub.example.com/hub/v1/pr/1") == nil)
        #expect(hub("https://hub.example.com/lineup/pr@evil.example/1") == nil)
        #expect(hub("https://hub.example.com/lineup/pr1/x") == nil)
        #expect(hub("hub://pr/1") == nil)
        #expect(hub("https://hub.example.com/lineup/pr/1", host: "") == nil)
    }

    let shared = "lineup-agent.tech"

    func viaShared(_ text: String, paired: String = "hub.example.com") -> String? {
        UniversalLink.hubURL(forShared: URL(string: text)!, host: shared, pairedHost: paired)?.absoluteString
    }

    @Test("A shared link to the paired hub is that hub's own link")
    func sharedLinks() {
        let cases: [(String, String)] = [
            ("https://lineup-agent.tech/h/hub.example.com/pr/widgets-412-117f2240", "hub://pr/widgets-412-117f2240"),
            ("https://lineup-agent.tech/h/hub.example.com/meals/2026-11-26?new=photo", "hub://meals/2026-11-26?new=photo"),
            ("https://lineup-agent.tech/h/hub.example.com/session/s1?m=42", "hub://session/s1?m=42"),
            ("https://lineup-agent.tech/h/Hub.Example.com/review/a%2Fb", "hub://review/a%2Fb"),
            ("https://Lineup-Agent.tech/h/hub.example.com/guide/g1", "hub://guide/g1"),
            ("https://lineup-agent.tech/h/hub.example.com", "hub://today"),
            ("https://lineup-agent.tech/h/hub.example.com/", "hub://today"),
        ]
        for (link, deep) in cases {
            #expect(viaShared(link) == deep, "\(link)")
        }
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com/pr/1", paired: "https://hub.example.com") == "hub://pr/1")
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com/pr/1", paired: "HUB.example.com:8443") == "hub://pr/1")
    }

    @Test("Another hub, a pairing link, another host or form is refused")
    func sharedRefusals() {
        #expect(viaShared("https://lineup-agent.tech/h/evil.example/pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com.evil.example/pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com/pair?host=evil.example&code=K7M4P9X2QF") == nil)
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com/%70air?host=evil.example&code=K7M4P9X2QF") == nil)
        #expect(viaShared("https://evil.example/h/hub.example.com/pr/1") == nil)
        #expect(viaShared("http://lineup-agent.tech/h/hub.example.com/pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech:8443/h/hub.example.com/pr/1") == nil)
        #expect(viaShared("https://user:pw@lineup-agent.tech/h/hub.example.com/pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech/lineup/pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech/hx/hub.example.com/pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com/pr1/x") == nil)
        #expect(viaShared("https://lineup-agent.tech/h//pr/1") == nil)
        #expect(viaShared("https://lineup-agent.tech/h/lineup-agent.tech/pr/1", paired: "lineup-agent.tech") == nil)
        #expect(viaShared("https://lineup-agent.tech/h/hub.example.com/pr/1", paired: "") == nil)
    }
}
