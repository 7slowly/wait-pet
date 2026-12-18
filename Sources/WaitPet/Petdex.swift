import AppKit
import Foundation

/// Petdex (petdex.dev) pet package support: pet.json + spritesheet.{webp,png},
/// an 8x9 or v2 8x11 grid of 192x208 frames with nine state rows.
enum Petdex {
    static let states = ["idle", "running-right", "running-left", "waving", "jumping",
                         "failed", "waiting", "running", "review"]
    /// Frame counts from the Codex pet atlas spec; capped by the sheet column count.
    static let defaultFrames = [6, 8, 8, 4, 5, 8, 6, 6, 6]
    static let cellWidth = 192
    static let cellHeight = 208
    static let manifestURL = URL(string: "https://petdex.dev/api/manifest")!

    struct PetEntry: Codable, Sendable {
        var slug: String
        var displayName: String?
        var spritesheetUrl: String?
        var petJsonUrl: String?
        var zipUrl: String?
        var spriteVersionNumber: Int?
    }
    struct Manifest: Codable, Sendable {
        var generatedAt: String?
        var total: Int?
        var pets: [PetEntry]
    }
    struct PetJSON: Codable, Sendable {
        var id: String?
        var displayName: String?
        var description: String?
        var spriteVersionNumber: Int?
        var spritesheetPath: String?
    }
    struct Pet: Sendable, Equatable {
        var slug: String
        var name: String
        var sheetPath: String
        var columns: Int
        var rows: Int
        var frameWidth: Int
        var frameHeight: Int
        var frames: [Int]
    }

    static var petsRoot: URL {
        PetConfig.storeURL.deletingLastPathComponent().appendingPathComponent("pets", isDirectory: true)
    }
    static var manifestCache: URL {
        PetConfig.storeURL.deletingLastPathComponent().appendingPathComponent("petdex-manifest.json")
    }

    /// Local pet roots: Codex installs, Petdex desktop installs, our own cache, plus a user path.
    static func roots(_ extra: String = "") -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var result = [home.appendingPathComponent(".codex/pets"),
                      home.appendingPathComponent(".petdex/pets"),
                      petsRoot]
        if !extra.isEmpty { result.append(URL(fileURLWithPath: extra, isDirectory: true)) }
        return result
    }

    static func installedSlugs(_ extra: String = "") -> [String] {
        var slugs: [String] = []
        for root in roots(extra) {
            guard let dirs = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
            for dir in dirs where dir.hasDirectoryPath {
                if resolve(dir: dir) != nil { slugs.append(dir.lastPathComponent) }
            }
        }
        return Array(Set(slugs)).sorted()
    }

    /// Reads pet.json + spritesheet from a folder and derives the frame grid.
    static func resolve(dir: URL) -> Pet? {
        let fm = FileManager.default
        let manifest = dir.appendingPathComponent("pet.json")
        guard let data = try? Data(contentsOf: manifest),
              let meta = try? JSONDecoder().decode(PetJSON.self, from: data) else { return nil }
        let sheetName = meta.spritesheetPath ?? "spritesheet.webp"
        var sheet = dir.appendingPathComponent(sheetName)
        if !fm.fileExists(atPath: sheet.path) {
            let png = dir.appendingPathComponent("spritesheet.png")
            let webp = dir.appendingPathComponent("spritesheet.webp")
            if fm.fileExists(atPath: png.path) { sheet = png }
            else if fm.fileExists(atPath: webp.path) { sheet = webp }
            else { return nil }
        }
        guard let image = NSImage(contentsOf: sheet), image.isValid else { return nil }
        let w = Int(image.size.width), h = Int(image.size.height)
        guard w >= cellWidth, h >= cellHeight else { return nil }
        let columns = max(1, w / cellWidth)
        let rows = max(1, h / cellHeight)
        var frames: [Int] = []
        for i in 0..<rows {
            frames.append(min(columns, i < defaultFrames.count ? defaultFrames[i] : columns))
        }
        return Pet(slug: meta.id ?? dir.lastPathComponent,
                   name: meta.displayName ?? dir.lastPathComponent,
                   sheetPath: sheet.path, columns: columns, rows: rows,
                   frameWidth: cellWidth, frameHeight: cellHeight, frames: frames)
    }

    static func load(slug: String, extra: String = "") -> Pet? {
        for root in roots(extra) {
            if let pet = resolve(dir: root.appendingPathComponent(slug, isDirectory: true)) { return pet }
        }
        return nil
    }

    /// Accepts a slug, an `npx petdex[@latest] install <slug>` command, an install URL or a pet page URL.
    static func parseSlug(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        if let regex = try? NSRegularExpression(pattern: #"install\s+([a-z0-9][a-z0-9_-]*)"#),
           let match = regex.firstMatch(in: text, range: full), match.numberOfRanges >= 2 {
            return ns.substring(with: match.range(at: 1))
        }
        if let urlRegex = try? NSRegularExpression(pattern: #"petdex\.dev/(?:pets|install)/([a-z0-9][a-z0-9_-]*)"#),
           let match = urlRegex.firstMatch(in: text, range: full), match.numberOfRanges >= 2 {
            return ns.substring(with: match.range(at: 1))
        }
        if let url = URL(string: text), (url.host ?? "").contains("petdex.dev") {
            let parts = url.path.split(separator: "/")
            for key in ["pets", "install"] {
                if let index = parts.firstIndex(of: Substring(key)), index + 1 < parts.count {
                    return String(parts[index + 1])
                }
            }
        }
        let plain = try? NSRegularExpression(pattern: #"^[a-z0-9][a-z0-9_-]*$"#)
        if plain?.firstMatch(in: text, range: full) != nil { return text }
        return nil
    }

    static func row(for state: String, pet: Pet) -> Int {
        guard let index = states.firstIndex(of: state) else { return 0 }
        return min(index, pet.rows - 1)
    }
    static func frames(for state: String, pet: Pet) -> Int {
        let row = row(for: state, pet: pet)
        return pet.frames.indices.contains(row) ? pet.frames[row] : pet.columns
    }

    // MARK: - Network import

    static func manifest(force: Bool = false) async throws -> Manifest {
        if !force, let cached = try? Data(contentsOf: manifestCache),
           let value = try? JSONDecoder().decode(Manifest.self, from: cached) { return value }
        var request = URLRequest(url: manifestURL, timeoutInterval: 15)
        request.setValue("https://petdex.dev/", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        // The API may answer with a redirect to assets.petdex.dev; URLSession follows it.
        let value = try JSONDecoder().decode(Manifest.self, from: data)
        try? data.write(to: manifestCache, options: .atomic)
        return value
    }

    static func download(_ urlString: String, to destination: URL) async throws {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("https://petdex.dev/", forHTTPHeaderField: "Referer")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        try data.write(to: destination, options: .atomic)
    }

    /// Installs one pet by slug into <AppSupport>/WaitPet/pets/<slug>/.
    @discardableResult
    static func install(slug: String) async throws -> Pet {
        let clean = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw URLError(.badURL) }
        let list = try await manifest().pets
        guard let entry = list.first(where: { $0.slug == clean }),
              let sheetURL = entry.spritesheetUrl else {
            throw NSError(domain: "waitpet.petdex", code: 404,
                          userInfo: [NSLocalizedDescriptionKey: "manifest 里找不到 slug: \(clean)"])
        }
        let dir = petsRoot.appendingPathComponent(clean, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = sheetURL.hasSuffix(".png") ? "png" : "webp"
        let sheet = dir.appendingPathComponent("spritesheet.\(ext)")
        try await download(sheetURL, to: sheet)
        if let jsonURL = entry.petJsonUrl, let jsonData = try? await fetchData(jsonURL) {
            try? jsonData.write(to: dir.appendingPathComponent("pet.json"), options: .atomic)
        }
        // Minimal manifest if the petJsonUrl is unavailable.
        if !FileManager.default.fileExists(atPath: dir.appendingPathComponent("pet.json").path) {
            let meta = PetJSON(id: clean, displayName: entry.displayName, description: nil,
                               spriteVersionNumber: entry.spriteVersionNumber, spritesheetPath: sheet.lastPathComponent)
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(meta) { try? data.write(to: dir.appendingPathComponent("pet.json"), options: .atomic) }
        }
        guard let pet = resolve(dir: dir) else {
            throw NSError(domain: "waitpet.petdex", code: 422,
                          userInfo: [NSLocalizedDescriptionKey: "图集解析失败：\(sheet.path)"])
        }
        return pet
    }

    private static func fetchData(_ urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("https://petdex.dev/", forHTTPHeaderField: "Referer")
        let (data, _) = try await URLSession.shared.data(for: request)
        return data
    }
}
