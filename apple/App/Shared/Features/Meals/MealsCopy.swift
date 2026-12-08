import Foundation
import HubAPI
import HubCore
import HubDesign

/// The words of the food journal (`Meals.xcstrings`), and the French number formats it shows.
enum MealsCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Meals", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    /// "Repas de 12:40", the outbox entry's label in Réglages › Données.
    static func outboxLabel(_ time: LocalTime?) -> String {
        string("meals.outbox.label \(time?.description ?? "–")")
    }

    /// "2 380", "64", "12,5": French grouping, no decimals past one.
    static func number(_ value: Double, fraction: Int = 0) -> String {
        value.formatted(.number.locale(.hub).precision(.fractionLength(0...fraction)))
    }

    static func grams(_ value: Double) -> String { string("meals.unit.g \(number(value))") }
    static func kcal(_ value: Double) -> String { string("meals.unit.kcal \(number(value))") }

    static func band(_ band: Band, unit: Unit) -> String {
        let low = number(band.low)
        let high = number(band.high)
        return unit == .grams ? string("meals.band.g \(low) \(high)") : string("meals.band.kcal \(low) \(high)")
    }

    enum Unit {
        case grams
        case kcal
    }

    static func moment(_ moment: MealMoment) -> String {
        Moment(rawValue: moment.rawValue)?.label ?? Moment.snack.label
    }

    static func momentSymbol(_ moment: MealMoment) -> String {
        Moment(rawValue: moment.rawValue)?.symbolName ?? Moment.snack.symbolName
    }

    /// "Estimé par l’assistant, 3 repas.", "L’assistant a estimé 2 repas sur 3.", "L’assistant a estimé 2 repas sur
    /// 3, toi 1.", or nil with no meal. `corrected` meals carry the person's figures, not the assistant's.
    static func estimateStatus(_ totals: MealTotals, corrected: Int = 0) -> String? {
        guard totals.meals > 0 else { return nil }
        let byAssistant = max(totals.estimated - corrected, 0)
        if byAssistant >= totals.meals { return string("meals.status.all \(totals.meals)") }
        if totals.estimated == 0 { return string("meals.status.none") }
        if corrected == 0 { return string("meals.status.partial \(byAssistant) \(totals.meals)") }
        if byAssistant == 0 { return string("meals.status.user \(corrected) \(totals.meals)") }
        return string("meals.status.mixed \(byAssistant) \(totals.meals) \(corrected)")
    }

    /// What VoiceOver reads for the advice's verdict icon.
    static func adviceVerdict(balanced: Bool) -> String {
        balanced ? string("meals.advice.a11y.balanced") : string("meals.advice.a11y.unbalanced")
    }

    /// "Repas · mar. 24 nov." for another day than today.
    static func sheetTitle(day: LocalDay, today: LocalDay, editing: Bool) -> String {
        if editing { return string("meals.sheet.title.edit") }
        if day == today { return string("meals.sheet.title.new") }
        return string("meals.sheet.title.day \(Formatters.shortDay(day, withMonth: true))")
    }
}

extension APIError {
    /// The case of DESIGN §10 whose French copy `ErrorCopy` holds.
    var errorCase: ErrorCase {
        switch self {
        case .unauthorized, .notPaired: .unauthorized
        case .notFound: .notFound
        case .runsByItself: .runsByItself
        case .hostUnreachable: .hostUnreachable
        case .hostRefused(let detail): .hostRefused(detail: detail)
        case .nameTaken: .nameTaken
        case .changedElsewhere: .changedElsewhere
        case .tooLarge: .tooLarge
        case .invalid(let field, let detail): .invalid(field: field, detail: detail)
        case .rateLimited: .rateLimited
        case .upstream: .upstream(dataFrom: nil)
        case .offline: .offline
        case .timedOut, .transport, .server, .disabled: .server(lastSync: nil)
        default: .unknown
        }
    }
}
