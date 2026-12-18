import AppKit
import Foundation

/// User-editable pet configuration, stored as JSON in Application Support.
struct PetConfig: Codable, Equatable {
    var name: String = "小鲸灵"
    var accentColor: String = "#5279D8"       // hex, used by the default pet and card accents
    var scale: Double = 1.0                    // 0.5 ... 2.0, sprite multiplier
    var opacity: Double = 1.0                  // 0.3 ... 1.0, whole-window opacity
    var alwaysOnTop: Bool = true
    var snapToEdges: Bool = true
    var draggable: Bool = true
    var idleTriggerSeconds: Double = 0         // 0 disables the idle trigger
    var clickShowsCard: Bool = true
    var hotkeyEnabled: Bool = true
    var hotkeyKeyCode: UInt32 = 7              // Carbon kVK_ANSI_V
    var hotkeyModifiers: UInt32 = 5120         // controlKey (4096) | optionKey (1024)
    var atlasPath: String = ""                 // legacy single-row PNG strip
    var frameWidth: Int = 192
    var frameHeight: Int = 208
    var framesIdle: Int = 6
    var petdexSlug: String = ""                // active Petdex pet (empty = built-in/legacy)
    var petdexDir: String = ""                // extra local pet directory
    var petdexAutoSwitch: Bool = true         // auto-switch to pets installed by `npx petdex install`
    var unreadWatcherEnabled: Bool = false    // opt-in Accessibility badge awareness
    var unreadApps: String = "企业微信,微信,WeChat,WeCom"
    var unreadPollSeconds: Double = 3.0
    var quoteWatcherEnabled: Bool = false   // opt-in westock quote polling
    var watchlist: String = "sh588000,sh512480,sz159949"
    var quotePollSeconds: Double = 60
    var alertPercent: Double = 2.0
    var quoteTradingHoursOnly: Bool = true
    var westockPath: String = ""
    var selectedQuote: String = ""             // code shown by the pet badge / menu bar

    static let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let root = dir.appendingPathComponent("WaitPet", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("pet.json")
    }()

    static let wordbookURL: URL = {
        storeURL.deletingLastPathComponent().appendingPathComponent("words.json")
    }()

    static func load() -> PetConfig {
        guard let data = try? Data(contentsOf: storeURL),
              let config = try? JSONDecoder().decode(PetConfig.self, from: data) else { return PetConfig() }
        return config.clamped
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(clamped) { try? data.write(to: Self.storeURL, options: .atomic) }
    }

    var clamped: PetConfig {
        var copy = self
        copy.scale = min(2.0, max(0.5, scale))
        copy.opacity = min(1.0, max(0.3, opacity))
        copy.idleTriggerSeconds = min(3600, max(0, idleTriggerSeconds))
        copy.frameWidth = min(1024, max(16, frameWidth))
        copy.frameHeight = min(1024, max(16, frameHeight))
        copy.framesIdle = min(32, max(1, framesIdle))
        copy.unreadPollSeconds = min(60, max(2, unreadPollSeconds))
        copy.quotePollSeconds = min(600, max(30, quotePollSeconds))
        copy.alertPercent = min(20, max(0.1, alertPercent))
        return copy
    }

    var accent: NSColor { NSColor(hex: accentColor) ?? NSColor(calibratedRed: 0.32, green: 0.47, blue: 0.85, alpha: 1) }

    var unreadAppList: [String] {
        unreadApps.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    var watchlistCodes: [String] {
        watchlist.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    init() {}

    // Partial pet.json files are common (users edit only one key). Synthesized Decodable
    // requires every key, so decode each field with a default instead.
    private enum CodingKeys: String, CodingKey {
        case name, accentColor, scale, opacity, alwaysOnTop, snapToEdges, draggable, idleTriggerSeconds
        case clickShowsCard, hotkeyEnabled, hotkeyKeyCode, hotkeyModifiers, atlasPath, frameWidth
        case frameHeight, framesIdle, petdexSlug, petdexDir, petdexAutoSwitch
        case unreadWatcherEnabled, unreadApps, unreadPollSeconds
        case quoteWatcherEnabled, watchlist, quotePollSeconds, alertPercent, quoteTradingHoursOnly, westockPath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PetConfig()
        name = (try? c.decode(String.self, forKey: .name)) ?? d.name
        accentColor = (try? c.decode(String.self, forKey: .accentColor)) ?? d.accentColor
        scale = (try? c.decode(Double.self, forKey: .scale)) ?? d.scale
        opacity = (try? c.decode(Double.self, forKey: .opacity)) ?? d.opacity
        alwaysOnTop = (try? c.decode(Bool.self, forKey: .alwaysOnTop)) ?? d.alwaysOnTop
        snapToEdges = (try? c.decode(Bool.self, forKey: .snapToEdges)) ?? d.snapToEdges
        draggable = (try? c.decode(Bool.self, forKey: .draggable)) ?? d.draggable
        idleTriggerSeconds = (try? c.decode(Double.self, forKey: .idleTriggerSeconds)) ?? d.idleTriggerSeconds
        clickShowsCard = (try? c.decode(Bool.self, forKey: .clickShowsCard)) ?? d.clickShowsCard
        hotkeyEnabled = (try? c.decode(Bool.self, forKey: .hotkeyEnabled)) ?? d.hotkeyEnabled
        hotkeyKeyCode = (try? c.decode(UInt32.self, forKey: .hotkeyKeyCode)) ?? d.hotkeyKeyCode
        hotkeyModifiers = (try? c.decode(UInt32.self, forKey: .hotkeyModifiers)) ?? d.hotkeyModifiers
        atlasPath = (try? c.decode(String.self, forKey: .atlasPath)) ?? d.atlasPath
        frameWidth = (try? c.decode(Int.self, forKey: .frameWidth)) ?? d.frameWidth
        frameHeight = (try? c.decode(Int.self, forKey: .frameHeight)) ?? d.frameHeight
        framesIdle = (try? c.decode(Int.self, forKey: .framesIdle)) ?? d.framesIdle
        petdexSlug = (try? c.decode(String.self, forKey: .petdexSlug)) ?? d.petdexSlug
        petdexDir = (try? c.decode(String.self, forKey: .petdexDir)) ?? d.petdexDir
        petdexAutoSwitch = (try? c.decode(Bool.self, forKey: .petdexAutoSwitch)) ?? d.petdexAutoSwitch
        unreadWatcherEnabled = (try? c.decode(Bool.self, forKey: .unreadWatcherEnabled)) ?? d.unreadWatcherEnabled
        unreadApps = (try? c.decode(String.self, forKey: .unreadApps)) ?? d.unreadApps
        unreadPollSeconds = (try? c.decode(Double.self, forKey: .unreadPollSeconds)) ?? d.unreadPollSeconds
        quoteWatcherEnabled = (try? c.decode(Bool.self, forKey: .quoteWatcherEnabled)) ?? d.quoteWatcherEnabled
        watchlist = (try? c.decode(String.self, forKey: .watchlist)) ?? d.watchlist
        quotePollSeconds = (try? c.decode(Double.self, forKey: .quotePollSeconds)) ?? d.quotePollSeconds
        alertPercent = (try? c.decode(Double.self, forKey: .alertPercent)) ?? d.alertPercent
        quoteTradingHoursOnly = (try? c.decode(Bool.self, forKey: .quoteTradingHoursOnly)) ?? d.quoteTradingHoursOnly
        westockPath = (try? c.decode(String.self, forKey: .westockPath)) ?? d.westockPath
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(calibratedRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

@MainActor
final class ConfigStore {
    static let shared = ConfigStore()
    private(set) var config: PetConfig
    private var observers: [(PetConfig) -> Void] = []

    private init() { config = PetConfig.load() }

    func observe(_ handler: @escaping (PetConfig) -> Void) {
        observers.append(handler)
        handler(config)
    }

    func update(_ mutate: (inout PetConfig) -> Void) {
        var next = config
        mutate(&next)
        next = next.clamped
        guard next != config else { return }
        config = next
        config.save()
        observers.forEach { $0(next) }
    }
}
