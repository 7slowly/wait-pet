import Foundation

/// Loads the wordbook from ~/Library/Application Support/WaitPet/words.json,
/// then the bundled Resources, then the DSH plugin data directory.
@MainActor
final class WordbookSource {
    static let shared = WordbookSource()
    private(set) var book = Wordbook()
    private(set) var origin = "尚未加载"
    private var onReload: [(Wordbook) -> Void] = []

    private init() { reload() }

    func observe(_ handler: @escaping (Wordbook) -> Void) {
        onReload.append(handler)
        handler(book)
    }

    func candidates() -> [URL] {
        var urls: [URL] = [PetConfig.wordbookURL]
        if let bundled = Bundle.main.resourceURL { urls.append(bundled.appendingPathComponent("words.json")) }
        urls.append(Bundle.main.bundleURL.appendingPathComponent("Resources/words.json"))
        urls.append(URL(fileURLWithPath: "/Users/lukachihanbao/Study/wait-pet/Resources/words.json"))
        urls.append(URL(fileURLWithPath: "/Users/lukachihanbao/Study/dsh-tcloud-dashboard/plugins/wait-words/data/words.json"))
        urls.append(URL(fileURLWithPath: "/Users/lukachihanbao/Study/dsh-tcloud-dashboard/plugins/wait-words/data/phrases.json"))
        return urls
    }

    /// Reads a JSON file that is either words or phrases; returns the raw book.
    @discardableResult
    func reload() -> Wordbook {
        var merged = Wordbook()
        var used: [String] = []
        for url in candidates() {
            guard let data = try? Data(contentsOf: url), let part = WordbookParser.parse(data) else { continue }
            if !part.words.isEmpty { merged.words = part.words; used.append(url.lastPathComponent) }
            if !part.phrases.isEmpty { merged.phrases = part.phrases; used.append(url.lastPathComponent) }
            if !merged.words.isEmpty && !merged.phrases.isEmpty { break }
        }
        if !merged.words.isEmpty || !merged.phrases.isEmpty {
            book = merged
            origin = used.joined(separator: " + ")
        } else {
            origin = "未找到词库文件"
        }
        onReload.forEach { $0(book) }
        return book
    }
}

/// Reads any supported shape: {"words":[...],"phrases":[...]} or a bare array of
/// {word, zh, en} objects (treated as words).
enum WordbookParser {
    struct Keyed: Codable { var words: [Entry]?; var phrases: [Entry]? }
    static func parse(_ data: Data) -> Wordbook? {
        let decoder = JSONDecoder()
        if let keyed = try? decoder.decode(Keyed.self, from: data), keyed.words != nil || keyed.phrases != nil {
            return Wordbook(words: keyed.words ?? [], phrases: keyed.phrases ?? [])
        }
        if let entries = try? decoder.decode([Entry].self, from: data) {
            return Wordbook(words: entries.filter { !$0.word.isEmpty }, phrases: [])
        }
        return nil
    }
}
/// Copies the example wordbook into place on first launch so the user can edit it.
enum FirstRun {
    static func installExampleWordbook() {
        let target = PetConfig.wordbookURL
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        var words: [[String: String]] = []
        var phrases: [[String: String]] = []
        for name in ["words", "phrases"] {
            guard let data = resourceJSON(name) else { continue }
            guard let items = try? JSONDecoder().decode([[String: String]].self, from: data) else { continue }
            let rows = items.filter { !($0["word"] ?? "").isEmpty }
            if name == "words", !rows.isEmpty { words = rows }
            if name == "phrases", !rows.isEmpty { phrases = rows }
        }
        guard !words.isEmpty || !phrases.isEmpty else { return }
        let payload: [String: Any] = ["words": words, "phrases": phrases]
        guard let encoded = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? encoded.write(to: target, options: .atomic)
    }

    /// Reads data from the app bundle, the SwiftPM checkout, or the DSH plugin data dir.
    static func resourceJSON(_ name: String) -> Data? {
        let fileName = name + ".json"
        var candidates: [URL] = []
        if let dir = Bundle.main.resourceURL { candidates.append(dir.appendingPathComponent(fileName)) }
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        candidates.append(exe.appendingPathComponent("../Resources/" + fileName).standardizedFileURL)
        candidates.append(exe.appendingPathComponent("../../Resources/" + fileName).standardizedFileURL)
        candidates.append(URL(fileURLWithPath: "/Users/lukachihanbao/Study/wait-pet/Resources/" + fileName))
        candidates.append(URL(fileURLWithPath: "/Users/lukachihanbao/Study/dsh-tcloud-dashboard/plugins/wait-words/data/" + fileName))
        for url in candidates {
            if let data = try? Data(contentsOf: url), !data.isEmpty { return data }
        }
        return nil
    }
}