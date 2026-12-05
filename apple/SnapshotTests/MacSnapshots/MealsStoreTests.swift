import AppKit
import Foundation
import HubAPI
import HubCore
import HubStore
import XCTest

@testable import Lineup

/// `MealsStore` against the mock hub (ARCHITECTURE §10: cached, fresh, failed, offline write),
/// and the pure parts of the journal: the day's content, the draft, the photo size.
@MainActor
final class MealsStoreTests: XCTestCase {
    private var client: MockHubClient!
    private var stores: HubStores!
    private var store: MealsStore!
    private let day = LocalDay(MockOptions.fixedDate, in: .current)

    override func setUp() async throws {
        client = MockHubClient(options: .fixed)
        stores = HubStores(location: .temporary(), keychain: KeychainStore(storage: MemorySecretStorage()))
        store = MealsStore(repository: Repository(client: client, stores: stores))
    }

    func testRefreshPublishesTheFreshDay() async throws {
        await store.refresh(day: day)
        let state = store.state(day: day)
        XCTAssertTrue(state.isFresh)
        XCTAssertEqual(state.value?.meals.count, 3)
        XCTAssertNotNil(store.checkedAt[day])
    }

    func testASecondStoreStartsFromTheCache() async throws {
        await store.refresh(day: day)
        await client.setOffline(true)
        let again = MealsStore(repository: Repository(client: client, stores: stores))
        await again.refresh(day: day)
        let state = again.state(day: day)
        XCTAssertEqual(state.error, .offline)
        XCTAssertEqual(state.value?.meals.count, 3, "the cached day stays on screen")
    }

    func testFailureWithoutCacheKeepsNothing() async throws {
        await client.setOffline(true)
        await store.refresh(day: day)
        XCTAssertNil(store.state(day: day).value)
        XCTAssertEqual(store.state(day: day).error, .offline)
    }

    func testCreateShowsPendingThenTheServersMeal() async throws {
        await store.refresh(day: day)
        let input = MealIn(date: day, time: LocalTime(hour: 19, minute: 45), moment: .dinner, text: "Soupe et pain", photo: .empty)
        store.create(input, photo: nil)
        XCTAssertEqual(store.pending(on: day).count, 1)
        try await waitUntil { self.store.pending.isEmpty }
        let meals = store.state(day: day).value?.meals ?? []
        XCTAssertTrue(meals.contains { $0.text == "Soupe et pain" })
        let created = try XCTUnwrap(meals.first { $0.text == "Soupe et pain" })
        XCTAssertTrue(store.state(day: day).value?.estimating.contains(created.id) ?? false)
    }

    func testCreateWhileOfflineGoesToTheOutbox() async throws {
        await store.refresh(day: day)
        await client.setOffline(true)
        let input = MealIn(date: day, time: LocalTime(hour: 19, minute: 45), moment: .dinner, text: "Soupe", photo: .empty)
        store.create(input, photo: nil)
        try await waitUntil { self.store.pending.first?.phase == .queued }
        let entries = await stores.outbox.all
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.label, "Repas de 19:45")
    }

    func testDeleteHidesThenRemoves() async throws {
        await store.refresh(day: day)
        let meal = try XCTUnwrap(store.state(day: day).value?.meals.first)
        store.hide(meal)
        let content = MealsDayContent(day: try XCTUnwrap(store.state(day: day).value), hidden: store.hidden)
        XCTAssertFalse(content.cards.contains { $0.id == meal.id })
        try await store.commitDelete(meal)
        XCTAssertFalse(store.state(day: day).value?.meals.contains(meal) ?? true)
        XCTAssertFalse(store.hidden.contains(meal.id))
    }

    func testCorrectionIsAppliedAtOnceAndKeptByTheServer() async throws {
        await store.refresh(day: day)
        let meal = try XCTUnwrap(store.state(day: day).value?.meals.first { $0.estimate != nil })
        try await store.correctEstimate(meal, EstimateCorrection(proteinG: 50, kcal: 600))
        let corrected = try XCTUnwrap(store.meal(id: meal.id))
        XCTAssertEqual(corrected.estimate?.proteinG, 50)
        XCTAssertEqual(corrected.estimate?.by, .user)
    }

    func testAFailedCorrectionPutsTheMealBack() async throws {
        await store.refresh(day: day)
        let meal = try XCTUnwrap(store.state(day: day).value?.meals.first { $0.estimate != nil })
        await client.fail("PUT /meals/*/estimate", with: .invalid(field: "kcal", detail: "0 to 5000"))
        do {
            try await store.correctEstimate(meal, EstimateCorrection(proteinG: 50, kcal: 600))
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(store.meal(id: meal.id)?.estimate, meal.estimate)
        }
    }

    // MARK: The day's advice

    func testAskingAgainDimsTheAdviceUntilTheNewOneIsWritten() async throws {
        let past = day.adding(days: -2)
        await store.refresh(day: past)
        let before = try XCTUnwrap(store.state(day: past).value?.advice)
        XCTAssertTrue(before.fresh)
        XCTAssertEqual(store.content(day: past).advice, .shown(before, stale: false, updating: false))
        try await store.requestAdvice(day: past)
        XCTAssertEqual(store.content(day: past).advice, .shown(before, stale: false, updating: true))
    }

    func testAFailedAskPutsTheDayBackAndAnAdviceThatIsOffHidesTheAsk() async throws {
        let past = day.adding(days: -2)
        await store.refresh(day: past)
        await client.fail("POST /meals/advice", with: .disabled(detail: "off"))
        do {
            try await store.requestAdvice(day: past)
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(error, .disabled(detail: "off"))
            XCTAssertEqual(store.state(day: past).value?.advising, false)
            XCTAssertTrue(store.adviceOff)
        }
    }

    func testADeleteOutdatesTheAdviceAtOnce() async throws {
        let past = day.adding(days: -2)
        await store.refresh(day: past)
        let meal = try XCTUnwrap(store.state(day: past).value?.meals.first)
        try await store.commitDelete(meal)
        guard case .shown(_, let stale, let updating) = store.content(day: past).advice else {
            return XCTFail("the advice stays shown")
        }
        XCTAssertTrue(stale && updating)
    }

    func testTheAdviceShowsOnlyOnADayWithMeals() {
        let advice = MealAdvice(balanced: true, headline: "Journée équilibrée")
        let meal = Meal(id: "a1", date: day, time: "12:40", moment: .lunch, text: "Riz", estimate: MealEstimate(proteinG: 40, kcal: 700))
        XCTAssertEqual(MealsDayContent(day: MealsDay(date: day, advice: advice)).advice, .none)
        XCTAssertEqual(MealsDayContent(day: MealsDay(date: day, meals: [meal], advising: true)).advice, .advising)
        let hidden = MealsDayContent(day: MealsDay(date: day, meals: [meal], advice: advice), hidden: ["a1"])
        XCTAssertEqual(hidden.advice, .none)
        let estimating = MealsDayContent(day: MealsDay(date: day, meals: [meal], estimating: ["a1"]))
        XCTAssertFalse(estimating.canAskAdvice)
        XCTAssertTrue(MealsDayContent(day: MealsDay(date: day, meals: [meal])).canAskAdvice)
    }

    // MARK: Pure parts

    func testContentCountsPendingMealsAndBuildsTheStrip() throws {
        let meal = Meal(id: "a1", date: day, time: "12:40", moment: .lunch, text: "Riz",
                        estimate: MealEstimate(proteinG: 40, kcal: 700))
        let summary = MealDaySummary(date: day.adding(days: -2), proteinG: 110, meals: 3)
        let value = MealsDay(date: day, meals: [meal], days: [summary]).withTotals()
        let pending = MealsStore.PendingMeal(
            id: "p", idempotencyKey: "k",
            input: MealIn(date: day, time: LocalTime(hour: 8, minute: 0), moment: .breakfast, text: "Café", photo: .empty),
            photo: nil, phase: .sending)
        let content = MealsDayContent(day: value, pending: [pending])
        XCTAssertEqual(content.cards.map(\.id), ["pending-p", "a1"])
        XCTAssertEqual(content.shownTotals.meals, 2)
        XCTAssertEqual(content.shownTotals.proteinG, 40)
        XCTAssertEqual(content.strip.count, 7)
        XCTAssertEqual(content.strip.last?.date, day)
        XCTAssertEqual(content.strip[4].proteinG, 110)
        XCTAssertEqual(content.previous.map(\.date), [day.adding(days: -2)])
        XCTAssertEqual(content.daysWithMeals, [day, day.adding(days: -2)])
    }

    func testStatusLine() {
        XCTAssertNil(MealsCopy.estimateStatus(MealTotals()))
        XCTAssertEqual(MealsCopy.estimateStatus(MealTotals(meals: 3, estimated: 3)), "Estimé par l’assistant, 3 repas.")
        XCTAssertEqual(MealsCopy.estimateStatus(MealTotals(meals: 3, estimated: 2)), "L’assistant a estimé 2 repas sur 3.")
        XCTAssertEqual(
            MealsCopy.estimateStatus(MealTotals(meals: 3, estimated: 3), corrected: 1), "L’assistant a estimé 2 repas sur 3, toi 1.")
        XCTAssertEqual(MealsCopy.estimateStatus(MealTotals(meals: 2, estimated: 2), corrected: 2), "Tes chiffres pour 2 repas sur 2.")
    }

    // MARK: Outbox across launches

    func testAQueuedMealComesBackAfterARelaunchAndSettlesOnceSent() async throws {
        await store.refresh(day: day)
        await client.setOffline(true)
        store.create(MealIn(date: day, time: LocalTime(hour: 19, minute: 45), moment: .dinner, text: "Soupe", photo: .empty), photo: nil)
        try await waitUntil { self.store.pending.first?.phase == .queued }

        let relaunched = MealsStore(repository: Repository(client: client, stores: stores))
        await relaunched.refresh(day: day)
        XCTAssertEqual(relaunched.pending(on: day).map(\.input.text), ["Soupe"])
        XCTAssertTrue(relaunched.content(day: day).cards.contains { $0.id.hasPrefix("pending-") })

        await client.setOffline(false)
        _ = await stores.outbox.flush(using: client)
        await relaunched.outboxDidChange()
        XCTAssertTrue(relaunched.pending.isEmpty)
        XCTAssertTrue(relaunched.state(day: day).value?.meals.contains { $0.text == "Soupe" } ?? false)
    }

    func testAQueuedDeleteKeepsTheMealHiddenAfterARelaunch() async throws {
        await store.refresh(day: day)
        let meal = try XCTUnwrap(store.state(day: day).value?.meals.first)
        await client.setOffline(true)
        store.hide(meal)
        try await store.commitDelete(meal)

        let relaunched = MealsStore(repository: Repository(client: client, stores: stores))
        await relaunched.refresh(day: day)
        XCTAssertTrue(relaunched.hidden.contains(meal.id))
        XCTAssertFalse(relaunched.content(day: day).cards.contains { $0.id == meal.id })

        await client.setOffline(false)
        _ = await stores.outbox.flush(using: client)
        await relaunched.outboxDidChange()
        XCTAssertFalse(relaunched.hidden.contains(meal.id))
        XCTAssertFalse(relaunched.state(day: day).value?.meals.contains { $0.id == meal.id } ?? true)
    }

    func testTheFirstOpenOfflineStillShowsWhatWasNotedHere() async throws {
        await client.setOffline(true)
        await store.refresh(day: day)
        store.create(MealIn(date: day, time: LocalTime(hour: 8, minute: 0), moment: .breakfast, text: "Café", photo: .empty), photo: nil)
        try await waitUntil { self.store.pending.first?.phase == .queued }
        XCTAssertNil(store.state(day: day).value)
        XCTAssertEqual(store.content(day: day).cards.count, 1)
        XCTAssertTrue(store.daysWithMeals.contains(day))
    }

    func testDraftFollowsTheTimeUntilAMomentIsPicked() {
        let zone = TimeZone(identifier: "Europe/Paris")!
        let morning = day.instant(at: LocalTime(hour: 7, minute: 30), in: zone)
        let draft = MealDraft(day: day, now: morning, timeZone: zone)
        XCTAssertEqual(draft.moment, .breakfast)
        XCTAssertFalse(draft.isValid)
        draft.time = day.instant(at: LocalTime(hour: 20, minute: 0), in: zone)
        XCTAssertEqual(draft.moment, .dinner)
        draft.choose(.aperitif)
        draft.time = day.instant(at: LocalTime(hour: 12, minute: 0), in: zone)
        XCTAssertEqual(draft.moment, .aperitif)
        draft.text = String(repeating: "a", count: 1200)
        XCTAssertEqual(draft.text.count, MealDraft.textLimit)
        XCTAssertTrue(draft.isValid)
        let input = draft.input()
        XCTAssertEqual(input.photo, .empty)
        XCTAssertEqual(input.time, LocalTime(hour: 12, minute: 0))
        XCTAssertEqual(input.tz, "Europe/Paris")
    }

    func testEditingWithoutThePhotoRemovesIt() {
        let meal = Meal(id: "a1", date: day, time: "12:40", moment: .lunch, text: "Riz", photo: "abc.jpg")
        let draft = MealDraft(editing: meal)
        XCTAssertFalse(draft.isDirty)
        XCTAssertEqual(draft.input().photo, .keep)
        draft.photo = .none
        XCTAssertTrue(draft.isDirty)
        XCTAssertEqual(draft.input().photo, .remove)
    }

    func testPhotoIsResizedTo1600OnTheLongSide() throws {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 4000, height: 3000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.5, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        let image = try XCTUnwrap(context.makeImage())
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        let jpeg = try XCTUnwrap(PhotoProcessing.resized(png))
        XCTAssertEqual(PhotoProcessing.pixelSize(of: jpeg), CGSize(width: 1600, height: 1200))
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
    }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: @escaping @MainActor () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return XCTFail("condition not met in \(timeout) s") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}

extension MockOptions {
    static var fixedDate: Date {
        if case .fixed(let date) = MockOptions.fixed.clock { return date }
        return Date()
    }
}
