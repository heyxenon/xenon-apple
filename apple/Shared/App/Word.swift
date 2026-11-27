import Foundation

// A word Go tells the person, {"word","args"}, said in the person's language.
struct Word: Decodable {
    let word: String
    let args: [String: Hole]?

    var said: String { Words.format(word, args?.mapValues(\.text) ?? [:]) }

    // A hole's value; counts come as numbers.
    struct Hole: Decodable {
        let text: String

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            text = try (try? value.decode(String.self)) ?? String(value.decode(Int.self))
        }
    }

    // Says what Go sent: a word as JSON, or else plain text from outside xenon as it is.
    static func say(_ text: String) -> String {
        (try? JSONDecoder().decode(Word.self, from: Data(text.utf8)))?.said ?? text
    }
}

extension Error {
    // A Go call's error, said in the person's language.
    var said: String { Word.say(localizedDescription) }
}
