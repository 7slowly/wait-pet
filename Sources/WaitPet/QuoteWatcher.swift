import AppKit
import Foundation

/// One quote row from `westock quote <codes>`.
struct Quote: Equatable, Sendable {
    var code: String
    var name: String
    var price: Double
    var changePercent: Double
    var volumeRatio: Double
    var time: String
}

/// Opt-in "watch the market" adapter over the westock CLI (腾讯自选股数据接口).
/// Polls structured quotes and maps them to Petdex animation states. No trading,
/// no credentials, no upload; outside A-share trading hours it stays silent.
@MainActor
final class QuoteWatcher {
    static let shared = QuoteWatcher()
    private var timer: Timer?
    private var codes: [String] = []
    private var cliPath: String?
    private var alertPercent: Double = 2
    private var tradingHoursOnly = true
    private var onChange: (([Quote], String?) -> Void)?
    private var lastAlertKey = ""

    /// GUI apps do not inherit shell PATH; probe the usual CLI locations.
    nonisolated static func resolveCLI(_ configured: String) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var candidates = [configured, "\(home)/.local/bin/westock", "/opt/homebrew/bin/westock",
                          "/usr/local/bin/westock", "/usr/bin/westock"]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for dir in path.split(separator: ":") { candidates.append("\(dir)/westock") }
        }
        for candidate in candidates where !candidate.isEmpty {
            if fm.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    /// A-share sessions with a small margin; weekdays only.
    nonisolated static func isTradingHours(_ date: Date = Date()) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, (2...6).contains(weekday),
              let hour = parts.hour, let minute = parts.minute else { return false }
        let minutes = hour * 60 + minute
        return (555...695).contains(minutes) || (775...910).contains(minutes)
    }

    /// Parses the Markdown table emitted by `westock quote` into typed rows.
    nonisolated static func parse(_ output: String) -> [Quote] {
        let lines = output.split(separator: "\n").map(String.init)
        guard lines.count >= 3 else { return [] }
        let cells = { (line: String) -> [String] in
            line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        }
        let headers = cells(lines[0])
        func column(_ name: String) -> Int? { headers.firstIndex(of: name) }
        guard let ci = column("code"), let ni = column("name"), let pi = column("price"),
              let cpi = column("change_percent") else { return [] }
        let vri = column("volume_ratio"), ti = column("time")
        var result: [Quote] = []
        for line in lines.dropFirst(2) {
            let row = cells(line)
            guard row.count > max(ci, ni, pi, cpi) else { continue }
            let code = row[ci]
            guard ["sh", "sz", "bj", "hk", "us"].contains(where: { code.hasPrefix($0) }) else { continue }
            let price = Double(row[pi]) ?? 0
            let change = Double(row[cpi]) ?? 0
            let ratio = vri.flatMap { row.indices.contains($0) ? Double(row[$0]) : nil } ?? 0
            let time = ti.flatMap { row.indices.contains($0) ? row[$0] : nil } ?? ""
            result.append(Quote(code: code, name: row[ni], price: price,
                                changePercent: change, volumeRatio: ratio, time: time))
        }
        return result
    }

    /// Runs the CLI off the main thread; the completion only carries Sendable values.
    nonisolated static func fetch(cli: String, codes: [String], completion: @escaping @Sendable (String?) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: cli)
        process.arguments = ["quote", codes.joined(separator: ",")]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        process.terminationHandler = { _ in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            completion(String(data: data, encoding: .utf8))
        }
        do { try process.run() } catch { completion(nil) }
    }

    func start(codes: [String], pollSeconds: Double, alertPercent: Double,
              tradingHoursOnly: Bool, cliPath: String,
              onChange: @escaping ([Quote], String?) -> Void) {
        stop()
        self.codes = codes.filter { !$0.isEmpty }
        self.alertPercent = alertPercent
        self.tradingHoursOnly = tradingHoursOnly
        self.cliPath = Self.resolveCLI(cliPath)
        self.onChange = onChange
        guard !self.codes.isEmpty, self.cliPath != nil else { return }
        let interval = min(600, max(30, pollSeconds))
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        lastAlertKey = ""
        onChange = nil
        cliPath = nil
    }

    func refresh() { tick(force: true) }

    private func tick(force: Bool = false) {
        guard let cli = cliPath, !codes.isEmpty else { return }
        if tradingHoursOnly && !force && !Self.isTradingHours() { return }
        let codes = self.codes
        QuoteWatcher.fetch(cli: cli, codes: codes) { output in
            let quotes = output.map { QuoteWatcher.parse($0) } ?? []
            Task { @MainActor in QuoteWatcher.shared.handle(quotes) }
        }
    }

    private func handle(_ quotes: [Quote]) {
        guard onChange != nil else { return }
        let strongest = quotes.max(by: { abs($0.changePercent) < abs($1.changePercent) })
        var state: String?
        if let top = strongest {
            if top.changePercent >= alertPercent { state = "jumping" }
            else if top.changePercent <= -alertPercent { state = "failed" }
            else if abs(top.changePercent) >= alertPercent / 2 || quotes.contains(where: { $0.volumeRatio >= 2.5 }) {
                state = "waving"
            }
        }
        let key = quotes.map { "\($0.code):\(Int($0.changePercent * 100))" }.joined(separator: "|")
        let alertKey = state.map { key + "|" + $0 } ?? ""
        let fired = state != nil && alertKey != lastAlertKey
        lastAlertKey = alertKey
        onChange?(quotes, fired ? state : nil)
    }
}
