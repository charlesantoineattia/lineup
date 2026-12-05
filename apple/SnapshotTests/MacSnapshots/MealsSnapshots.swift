import HubAPI
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

/// The journal on the Mac (ARCHITECTURE §9.4): the day with "Jours précédents" beside it, its
/// empty and offline states, and the three sheets at a sheet's size.
@MainActor
final class MealsSnapshots: XCTestCase {
    func testDay() throws {
        try snapshotScreen(.meals(.day(nil)), named: "day")
    }

    func testEmptyDay() throws {
        let model = AppModel.preview(MockOptions(scenario: .empty, clock: MockOptions.fixed.clock))
        try snapshotScreen(.meals(.day(nil)), named: "day-empty", model: model)
    }

    func testOfflineFirstLoad() throws {
        let model = AppModel.preview(MockOptions(scenario: .offline, clock: MockOptions.fixed.clock))
        try snapshotScreen(.meals(.day(nil)), named: "day-offline", model: model)
    }

    func testSheets() throws {
        let model = AppModel.preview()
        // The day loads first, so the edit and correction sheets find their meal.
        _ = try sheet(.meals(.day(nil)), named: nil, model: model)
        let meals = model.meals.days.values.compactMap(\.value).flatMap(\.meals)
        let withPhoto = try XCTUnwrap(meals.first(where: \.hasPhoto))
        try sheet(.meals(.new(day: nil, capture: .text)), named: "sheet-new", model: model)
        try sheet(.meals(.edit(id: withPhoto.id)), named: "sheet-edit", model: model)
        try sheet(.meals(.correctEstimate(id: withPhoto.id)), named: "correct", model: model)
        try sheet(.meals(.photo(name: withPhoto.photo)), named: "photo", model: model, size: CGSize(width: 900, height: 640))
    }

    @discardableResult
    private func sheet(_ route: Route, named name: String?, model: AppModel, size: CGSize = CGSize(width: 540, height: 720))
        throws -> Bool
    {
        let view = NavigationStack { RouteView(route: route) }
            .lineupEnvironment(model)
        for scheme in [ColorScheme.light, .dark] {
            let data = try XCTUnwrap(MacSnapshot.png(of: view, size: size, colorScheme: scheme), name ?? "warm-up")
            guard let name else { return true }
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        return true
    }
}
