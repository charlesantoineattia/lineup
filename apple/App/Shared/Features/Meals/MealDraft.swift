import Foundation
import HubCore
import Observation

/// The meal sheet's draft (DESIGN §7.10), held for as long as the sheet is presented so folding
/// the phone keeps it (§19.5). The moment follows the time until the person picks one.
@Observable @MainActor
final class MealDraft {
    enum Photo: Equatable {
        case none
        /// The meal's photo on the server, kept as it is.
        case existing(String)
        /// A photo picked now, already resized to the upload size.
        case picked(Data)
    }

    static let textLimit = 1000

    let day: LocalDay
    let editing: Meal?
    var time: Date {
        didSet { if !momentChosen { moment = MealMoment(Moment.likely(at: localTime)) } }
    }
    private(set) var moment: MealMoment
    var text: String {
        didSet { if text.count > Self.textLimit { text = String(text.prefix(Self.textLimit)) } }
    }
    var photo: Photo
    /// A picked photo being decoded and resized.
    var isPreparingPhoto = false
    /// Set by a save with neither a photo nor words: the sheet shows the rule.
    var showsValidation = false
    private var momentChosen: Bool
    private let initial: Snapshot
    private let timeZone: TimeZone

    private struct Snapshot: Equatable {
        var time: LocalTime
        var moment: MealMoment
        var text: String
        var photo: Photo
    }

    init(day: LocalDay, now: Date, timeZone: TimeZone = .current) {
        self.day = day
        editing = nil
        self.timeZone = timeZone
        let clock = LocalTime(now, in: timeZone)
        time = day.instant(at: clock, in: timeZone)
        moment = MealMoment(Moment.likely(at: clock))
        text = ""
        photo = .none
        momentChosen = false
        initial = Snapshot(time: clock, moment: MealMoment(Moment.likely(at: clock)), text: "", photo: .none)
    }

    init(editing meal: Meal, timeZone: TimeZone = .current) {
        day = meal.date
        editing = meal
        self.timeZone = timeZone
        let clock = meal.localTime ?? LocalTime(hour: 12, minute: 0)
        let moment: MealMoment = meal.moment == .unknown ? .snack : meal.moment
        let photo: Photo = meal.hasPhoto ? .existing(meal.photo) : .none
        time = meal.date.instant(at: clock, in: timeZone)
        self.moment = moment
        text = meal.text
        self.photo = photo
        momentChosen = true
        initial = Snapshot(time: clock, moment: moment, text: meal.text, photo: photo)
    }

    var localTime: LocalTime { LocalTime(time, in: timeZone) }

    var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var hasPhoto: Bool { photo != .none }

    /// "Une photo ou quelques mots, au moins."
    var isValid: Bool { hasPhoto || !trimmedText.isEmpty }

    var isDirty: Bool {
        Snapshot(time: localTime, moment: moment, text: text, photo: photo) != initial
    }

    var pickedPhoto: Data? {
        if case .picked(let data) = photo { return data }
        return nil
    }

    func choose(_ moment: MealMoment) {
        self.moment = moment
        momentChosen = true
    }

    /// What `POST /meals` or `PUT /meals/{id}` sends: the phone's local day and time, its zone.
    func input() -> MealIn {
        let change: MealIn.Photo
        switch photo {
        case .picked(let data): change = .jpeg(data)
        case .existing: change = .keep
        case .none: change = editing?.hasPhoto == true ? .remove : .empty
        }
        return MealIn(
            date: day, time: localTime, moment: moment, text: trimmedText, photo: change, tz: timeZone.identifier)
    }
}

extension MealMoment {
    init(_ moment: Moment) {
        self = MealMoment(rawValue: moment.rawValue) ?? .snack
    }

    /// The five the sheet offers, in the order of the day.
    static let offered: [MealMoment] = [.breakfast, .lunch, .snack, .aperitif, .dinner]
}
