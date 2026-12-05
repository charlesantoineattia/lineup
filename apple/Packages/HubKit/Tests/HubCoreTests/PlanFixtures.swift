import Foundation
@testable import HubCore

/// The sessions of the web app's tests (`WORKOUT` in tests/test_guides.py, `UPPER_BODY` in
/// tests/test_workout_history.py), as the API sends them.
enum PlanFixtures {
    static let workoutJSON = """
    {
      "name": "Séance A",
      "notes": "",
      "circuits": [
        {
          "name": "Circuit A", "rounds": 3, "rest_between_exercises": 20, "rest_between_rounds": 90,
          "rest_after": 0, "notes": "",
          "exercises": [
            {"name": "Pompes", "reps": "12", "duration": 0, "load": "poids du corps", "instructions": "", "image": ""},
            {"name": "Rowing haltère", "reps": "10 par côté", "duration": 0, "load": "5 kg", "instructions": "", "image": ""},
            {"name": "Gainage", "reps": "", "duration": 40, "load": "", "instructions": "Dos plat.", "image": ""}
          ]
        },
        {
          "name": "Circuit B", "rounds": 2, "rest_between_exercises": 0, "rest_between_rounds": 0,
          "rest_after": 0, "notes": "",
          "exercises": [{"name": "Crunchs", "reps": "15", "duration": 0, "load": "", "instructions": "", "image": ""}]
        }
      ]
    }
    """

    static let upperBodyJSON = """
    {
      "name": "Séance",
      "circuits": [
        {
          "name": "Circuit A - haut du corps", "rounds": 3,
          "exercises": [
            {"name": "Développé couché haltères", "reps": "12", "load": "5 kg"},
            {"name": "Rowing haltère", "reps": "10 par côté", "load": "5 kg"}
          ]
        },
        {
          "name": "Circuit B - abdos", "rounds": 2,
          "exercises": [{"name": "Crunchs", "reps": 15}, {"name": "Gainage", "duration": 40}]
        }
      ]
    }
    """

    static var workout: SessionPlan { decode(workoutJSON) }
    static var upperBody: SessionPlan { decode(upperBodyJSON) }

    static func decode<T: Decodable>(_ json: String, as type: T.Type = T.self) -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try! decoder.decode(T.self, from: Data(json.utf8))
    }

    static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try! encoder.encode(value), as: UTF8.self)
    }

    /// A plain pair and a snake_case-converting pair: the wire types must read and write
    /// the API's keys with both.
    static var coderPairs: [(JSONEncoder, JSONDecoder)] {
        let plainEncoder = JSONEncoder()
        plainEncoder.outputFormatting = [.sortedKeys]
        let snakeEncoder = JSONEncoder()
        snakeEncoder.keyEncodingStrategy = .convertToSnakeCase
        snakeEncoder.outputFormatting = [.sortedKeys]
        let snakeDecoder = JSONDecoder()
        snakeDecoder.keyDecodingStrategy = .convertFromSnakeCase
        return [(plainEncoder, JSONDecoder()), (snakeEncoder, snakeDecoder)]
    }

    /// A stored log as `GET /logs/{id}` sends it, with the nulls the server keeps.
    static let storedLogJSON = """
    {
      "id": "a1b2c3d4e5f6", "session": "Séance A", "day": "2026-11-20", "time": "18:05",
      "duration_seconds": 1530, "feeling": 4, "notes": "Bien.", "source": "chat",
      "circuits": [
        {"name": "Circuit A", "rounds_done": null, "rounds_planned": 3,
         "exercises": [{"name": "Pompes", "reps": "12", "load": "", "done": true,
                        "efforts": [{"round": null, "rpe": 7, "note": ""}, {"round": 1, "rpe": null, "note": "Douleur"}]}]},
        {"name": "Circuit B", "rounds_done": 4, "rounds_planned": null,
         "exercises": [{"name": "Crunchs"}]},
        {"name": "Circuit C", "rounds_done": null, "rounds_planned": null, "exercises": []}
      ]
    }
    """

    static let paris = TimeZone(identifier: "Europe/Paris")!
}

extension String {
    /// The French catalog keeps a number and its unit together with no-break spaces.
    var nbsp: String { replacingOccurrences(of: " ", with: "\u{00A0}") }
}
