import Foundation

/// One word or phrase shown by the card. Mirrors the JSON served by the DSH plugin.
struct Entry: Codable, Equatable, Sendable {
    var word: String
    var zh: String
    var en: String

    init(word: String, zh: String, en: String = "") {
        self.word = word; self.zh = zh; self.en = en
    }
}

struct Wordbook: Codable, Equatable, Sendable {
    var words: [Entry] = []
    var phrases: [Entry] = []

    static func decode(_ data: Data) throws -> Wordbook {
        guard let book = WordbookParser.parse(data) else { throw CocoaError(.fileReadCorruptFile) }
        return book
    }

    func list(_ mode: Mode) -> [Entry] {
        mode == .phrase ? phrases : words
    }
}

enum Mode: String, CaseIterable, Codable, Sendable {
    case word = "word"
    case phrase = "phrase"

    var title: String { self == .word ? "单词" : "口语" }
}

enum GlossLanguage: String, CaseIterable, Codable, Sendable {
    case zh, both, en

    var title: String {
        switch self { case .zh: return "中"; case .both: return "双语"; case .en: return "EN" }
    }

    func text(_ entry: Entry) -> String {
        switch self {
        case .zh: return entry.zh
        case .en: return entry.en.isEmpty ? entry.zh : entry.en
        case .both: return entry.en.isEmpty ? entry.zh : entry.zh + " · " + entry.en
        }
    }

    var next: GlossLanguage {
        let all = GlossLanguage.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

/// Random order without repeats until the deck is exhausted. Kept in UserDefaults.
final class WordDeck {
    private let defaults: UserDefaults
    private var order: [Int]
    private var position: Int

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.order = (defaults.array(forKey: "waitpet.order") as? [Int]) ?? []
        self.position = defaults.integer(forKey: "waitpet.position")
    }

    func currentIndex(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        if order.count != count {
            order = Array(0..<count).shuffled()
            position = 0
            save()
        }
        return order[position % order.count]
    }

    func advance(_ count: Int) {
        guard count > 0 else { return }
        position = (position + 1) % count
        if position == 0 { order = Array(0..<count).shuffled() }
        save()
    }

    private func save() {
        defaults.set(order, forKey: "waitpet.order")
        defaults.set(position, forKey: "waitpet.position")
    }
}

/// Typed progress: spaces are skipped, wrong letters reset to the start.
struct TypingState: Equatable {
    var typed: Int = 0
    var revealed = false
    var completed = false
    private(set) var target = ""

    init(target: String) { self.target = target }

    private func nextExpected(_ from: Int) -> Int {
        var i = from
        let chars = Array(target)
        while i < chars.count, chars[i] == " " { i += 1 }
        return i
    }

    mutating func type(_ character: Character) {
        guard !completed, !revealed else { return }
        let chars = Array(target)
        guard !chars.isEmpty else { return }
        let pos = nextExpected(typed)
        guard pos < chars.count else { return }
        if String(chars[pos]).lowercased() == String(character).lowercased() {
            var next = pos + 1
            while next < chars.count, chars[next] == " " { next += 1 }
            typed = next
            if typed >= chars.count { completed = true }
        } else {
            typed = 0
        }
    }

    mutating func erase() {
        guard !completed else { return }
        revealed = false
        let chars = Array(target)
        var next = max(0, typed - 1)
        while next > 0, chars[next] == " " { next -= 1 }
        typed = next
    }

    mutating func clear() { typed = 0; revealed = false }

    mutating func peek() { revealed.toggle(); typed = 0 }

    func visibleGlyph(at index: Int) -> String {
        let chars = Array(target)
        guard index < chars.count else { return "" }
        return (revealed || index < typed) ? String(chars[index]) : ""
    }
}