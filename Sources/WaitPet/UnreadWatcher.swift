import AppKit
import ApplicationServices
import Foundation

/// Opt-in "new message" awareness for the pet.
/// Reads ONLY window titles of the apps you name (via Accessibility) and extracts a
/// badge-like number, e.g. "企业微信 (3)". Never reads message text, never stores,
/// never uploads. Disabled by default; requires the user to grant Accessibility.
@MainActor
final class UnreadWatcher {
    static let shared = UnreadWatcher()
    private var timer: Timer?
    private var names: [String] = []
    private var lastTotal = 0
    private var onChange: ((Int, Bool) -> Void)?

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        // The AX constant is a non-Sendable global in Swift 6; its documented value is a plain string key.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func start(appNames: [String], pollSeconds: Double, onChange: @escaping (Int, Bool) -> Void) {
        stop()
        names = appNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        self.onChange = onChange
        guard !names.isEmpty else { return }
        let interval = min(60, max(2, pollSeconds))
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        lastTotal = 0
        onChange = nil
    }

    private func tick() {
        // No Accessibility grant: stay completely quiet (no repeated prompts).
        guard Self.isTrusted else { return }
        let running = NSWorkspace.shared.runningApplications.filter { app in
            let id = (app.bundleIdentifier ?? "").lowercased()
            let name = (app.localizedName ?? "").lowercased()
            return names.contains(where: { id.contains($0) || name.contains($0) })
        }
        var total = 0
        for app in running {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
                  let windows = value as? [AXUIElement] else { continue }
            for window in windows.prefix(8) {
                var titleValue: CFTypeRef?
                guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleValue) == .success,
                      let title = titleValue as? String else { continue }
                total += Self.badge(in: title)
            }
        }
        let hasNew = total > lastTotal
        lastTotal = total
        onChange?(total, hasNew)
    }

    /// A badge-like number in a window title; no text fields / values are ever read.
    static func badge(in title: String) -> Int {
        let patterns = ["\\((\\d{1,3})\\)", "（(\\d{1,3})）", "\\[(\\d{1,3})\\]",
                       "未读\\s*(\\d{1,3})", "(\\d{1,3})\\s*条未读"]
        let ns = title as NSString
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            if let match = regex.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2 {
                return Int(ns.substring(with: match.range(at: 1))) ?? 0
            }
        }
        return 0
    }
}
