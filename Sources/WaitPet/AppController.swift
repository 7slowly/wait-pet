import AppKit
import Carbon
import Foundation

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var petPanel: PetPanel!
    private var petView: PetView!
    private var petRenderer: PetRenderer!
    private var cardPanel: NSPanel!
    private var cardView: CardView!
    private var timer: Timer?
    private var hotkeyRef: EventHotKeyRef?
    private var hotkeyHandler: EventHandlerRef?
    private var config = PetConfig()
    private var deck = WordDeck()
    private var book = Wordbook()
    private var mode: Mode = .word
    private var language: GlossLanguage = .zh
    private var currentIndex = 0
    private var frame = 0
    private var cardVisible = false
    private var idleFired = false
    private var lastActivity = Date()
    private var typing = TypingState(target: "")
    private var petdexPet: Petdex.Pet?
    private var petState = "idle"
    private var stateReset: Timer?
    private var petdexScanTimer: Timer?
    private var knownPetdexSlugs: Set<String> = []
    private var quoteMenu: NSMenu?
    private var lastQuotes: [Quote] = []
    private var quoteBadge: NSPanel?
    private var badgeField: NSTextField?

    /// Above full-screen app windows; NSFloatingWindowLevel (3) is hidden in full-screen Spaces.
    private let overlayLevel = NSWindow.Level.popUpMenu

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        terminateDevInstances()
        FirstRun.installExampleWordbook()
        book = WordbookSource.shared.reload()
        buildStatusItem()
        buildPetPanel()
        buildCardPanel()
        ConfigStore.shared.observe { [weak self] config in self?.apply(config) }
        WordbookSource.shared.observe { [weak self] book in
            guard let self else { return }
            self.book = book
            self.currentIndex = self.deck.currentIndex(self.currentList().count)
            self.refreshCard()
        }
        WatchPaths.shared.start { [weak self] in self?.reloadWordbook() }
        startTimers()
        startPetdexScanner()
    }

    /// A leftover `npm run start` dev build draws a second menu-bar icon.
    /// Only Electron apps whose bundle lives inside our own repo are terminated.
    private func terminateDevInstances() {
        for app in NSWorkspace.shared.runningApplications {
            guard let path = app.bundleURL?.path,
                  path.contains("wait-pet/desktop/node_modules/electron/dist/Electron.app"),
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { continue }
            // NSRunningApplication.terminate() asks politely and Electron can ignore it;
            // a POSIX SIGTERM reliably ends the dev process (helpers exit with it).
            kill(app.processIdentifier, SIGTERM)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        unregisterHotkey()
        UnreadWatcher.shared.stop()
    }

    // MARK: - Build UI

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐳"
        statusItem.button?.toolTip = "WaitPet — 点击宠物开始拼写"
        let menu = NSMenu()
        let toggle = NSMenuItem(title: "显示 / 隐藏单词卡", action: #selector(toggleCard), keyEquivalent: "v")
        toggle.target = self; menu.addItem(toggle)
        menu.addItem(.separator())
        for m in Mode.allCases {
            let item = NSMenuItem(title: "模式：" + m.title, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = m.rawValue
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let custom = NSMenuItem(title: "自定义…", action: #selector(openSettings), keyEquivalent: ",")
        custom.target = self; menu.addItem(custom)
        let importSlug = NSMenuItem(title: "导入 Petdex 宠物…", action: #selector(importSlugPrompt), keyEquivalent: "i")
        importSlug.target = self; menu.addItem(importSlug)
        let importDir = NSMenuItem(title: "导入本地宠物目录…", action: #selector(importDirectory), keyEquivalent: "")
        importDir.target = self; menu.addItem(importDir)
        let reload = NSMenuItem(title: "重新加载词库", action: #selector(reloadWordbook), keyEquivalent: "r")
        reload.target = self; menu.addItem(reload)
        menu.addItem(.separator())
        let quotes = NSMenuItem(title: "行情快照（westock）", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        quotes.submenu = submenu
        quoteMenu = submenu
        submenu.addItem(withTitle: "开启盯盘模式后显示", action: nil, keyEquivalent: "")
        menu.addItem(quotes)
        let quoteToggle = NSMenuItem(title: "盯盘模式（westock 行情）", action: #selector(toggleQuoteWatcher), keyEquivalent: "d")
        quoteToggle.target = self; menu.addItem(quoteToggle)
        let quoteRefresh = NSMenuItem(title: "立即刷新行情", action: #selector(refreshQuotes), keyEquivalent: "")
        quoteRefresh.target = self; menu.addItem(quoteRefresh)
        let unread = NSMenuItem(title: "开启 / 关闭 新消息感应（只读角标）", action: #selector(toggleUnreadWatcher), keyEquivalent: "u")
        unread.target = self; menu.addItem(unread)
        let auto = NSMenuItem(title: "自动切换到新安装的 Petdex 宠物", action: #selector(togglePetdexAutoSwitch), keyEquivalent: "")
        auto.target = self; menu.addItem(auto)
        let openPets = NSMenuItem(title: "打开 Codex 宠物目录…", action: #selector(openCodexPetsDir), keyEquivalent: "")
        openPets.target = self; menu.addItem(openPets)
        let privacy = NSMenuItem(title: "辅助功能授权设置…", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        privacy.target = self; menu.addItem(privacy)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 WaitPet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func buildPetPanel() {
        let size = NSSize(width: 120, height: 120)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: screen.maxX - size.width - 40, y: screen.minY + 60)
        petPanel = PetPanel(contentRect: NSRect(origin: origin, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        petPanel.isOpaque = false
        petPanel.backgroundColor = .clear
        petPanel.hasShadow = false
        petPanel.level = overlayLevel
        petPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        petPanel.isMovableByWindowBackground = false
        petRenderer = PetRenderer(frame: NSRect(origin: .zero, size: size))
        petRenderer.autoresizingMask = [.width, .height]
        petView = PetView(frame: NSRect(origin: .zero, size: size))
        petView.autoresizingMask = [.width, .height]
        petView.controller = self
        petView.addSubview(petRenderer)
        petPanel.contentView = petView
        petPanel.orderFrontRegardless()
    }

    var dragEnabled: Bool { config.draggable }

    var petHitRect: NSRect {
        let size = petPanel.frame.size
        let side = min(size.width, size.height) * 0.78
        return NSRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side).insetBy(dx: -6, dy: -6)
    }

    private func buildCardPanel() {
        let size = NSSize(width: 300, height: 220)
        cardPanel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        cardPanel.isOpaque = false
        cardPanel.backgroundColor = .clear
        cardPanel.hasShadow = false
        cardPanel.level = overlayLevel
        cardPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        cardPanel.isReleasedWhenClosed = false
        cardView = CardView(frame: NSRect(origin: .zero, size: size))
        cardView.onType = { [weak self] ch in self?.type(ch) }
        cardView.onErase = { [weak self] in self?.erase() }
        cardView.onClear = { [weak self] in self?.clear() }
        cardView.onPeek = { [weak self] in self?.peek() }
        cardView.onClose = { [weak self] in self?.hideCard() }
        cardView.onLanguage = { [weak self] in
            guard let self else { return }
            self.language = self.language.next
            self.refreshCard()
        }
        cardView.onMode = { [weak self] m in self?.switchMode(m) }
        cardView.onRefresh = { [weak self] in self?.reloadWordbook() }
        cardView.onQuoteView = { showing in
            if showing { QuoteWatcher.shared.refresh() }
        }
        cardView.onSelectQuote = { code in
            ConfigStore.shared.update { $0.selectedQuote = ($0.selectedQuote == code) ? "" : code }
        }
        cardView.selectedQuote = config.selectedQuote
        cardPanel.contentView = cardView
    }

    // MARK: - Config

    private func apply(_ config: PetConfig) {
        self.config = config
        let side = CGFloat(112.0 * config.scale)
        let origin = petPanel.frame.origin
        petPanel.setFrame(NSRect(x: origin.x, y: origin.y, width: side, height: side), display: true)
        petPanel.alphaValue = CGFloat(config.opacity)
        petPanel.level = config.alwaysOnTop ? overlayLevel : .normal
        if !config.petdexSlug.isEmpty, let pet = Petdex.load(slug: config.petdexSlug, extra: config.petdexDir) {
            petdexPet = pet
            petRenderer.configurePetdex(pet, accent: config.accent)
        } else {
            petdexPet = nil
            petRenderer.configureLegacy(atlasPath: config.atlasPath, accent: config.accent,
                                        frameWidth: config.frameWidth, frameHeight: config.frameHeight,
                                        frames: config.framesIdle)
        }
        petRenderer.setState(petState, pet: petdexPet)
        if config.hotkeyEnabled { registerHotkey() } else { unregisterHotkey() }
        configureUnreadWatcher()
        configureQuoteWatcher()
        cardView.selectedQuote = config.selectedQuote
        updateQuoteBadge()
        refreshCard()
    }

    // MARK: - Market watch (westock CLI)

    private func configureQuoteWatcher() {
        if config.quoteWatcherEnabled {
            QuoteWatcher.shared.start(codes: config.watchlistCodes, pollSeconds: config.quotePollSeconds,
                                      alertPercent: config.alertPercent, tradingHoursOnly: config.quoteTradingHoursOnly,
                                      cliPath: config.westockPath) { [weak self] quotes, state in
                Task { @MainActor in self?.quoteChanged(quotes, state: state) }
            }
            statusItem.button?.toolTip = "WaitPet — 盯盘模式已开启（westock 行情）"
            cardView.setQuotes(lastQuotes, enabled: true)
        } else {
            QuoteWatcher.shared.stop()
            lastQuotes = []
            cardView.setQuotes([], enabled: false)
            quoteMenu?.removeAllItems()
            quoteMenu?.addItem(withTitle: "开启盯盘模式后显示", action: nil, keyEquivalent: "")
            if !(statusItem.button?.toolTip ?? "").contains("未读") {
                statusItem.button?.title = "🐳"
            }
        }
    }

    private func quoteChanged(_ quotes: [Quote], state: String?) {
        lastQuotes = quotes
        cardView.setQuotes(quotes, enabled: config.quoteWatcherEnabled)
        cardView.selectedQuote = config.selectedQuote
        let strongest = quotes.max(by: { abs($0.changePercent) < abs($1.changePercent) })
        let focused = config.selectedQuote.isEmpty ? nil : quotes.first(where: { $0.code == config.selectedQuote })
        let display = focused ?? strongest
        if let top = display, !quotes.isEmpty {
            let sign = top.changePercent >= 0 ? "+" : ""
            statusItem.button?.title = "🐳 \(sign)\(String(format: "%.2f", top.changePercent))%"
            let lines = quotes.map { "\($0.name) \(String(format: "%.2f", $0.price))  \(String(format: "%+.2f", $0.changePercent))%" }.joined(separator: "  ·  ")
            statusItem.button?.toolTip = focused == nil ? lines : "当前展示：\(top.name)\n" + lines
        }
        updateQuoteBadge()
        quoteMenu?.removeAllItems()
        if quotes.isEmpty {
            quoteMenu?.addItem(withTitle: "暂无行情（非交易时段或未安装 westock CLI）", action: nil, keyEquivalent: "")
        } else {
            for q in quotes {
                quoteMenu?.addItem(withTitle: "\(q.name)  \(String(format: "%.2f", q.price))  \(String(format: "%+.2f", q.changePercent))%",
                                   action: nil, keyEquivalent: "")
            }
        }
        if let state {
            setState(state)
        } else if ["jumping", "failed", "waving"].contains(petState) {
            setState(cardVisible ? "waiting" : "idle")
        }
    }

    private func ensureQuoteBadge() -> NSPanel {
        if let panel = quoteBadge { return panel }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 230, height: 32),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = overlayLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = true
        let field = NSTextField(labelWithString: "")
        field.frame = NSRect(x: 6, y: 5, width: 218, height: 22)
        field.alignment = .center
        field.font = .systemFont(ofSize: 11, weight: .semibold)
        field.textColor = .white
        field.wantsLayer = true
        field.layer?.cornerRadius = 9
        field.layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.24, blue: 0.48, alpha: 0.9).cgColor
        panel.contentView?.addSubview(field)
        badgeField = field
        quoteBadge = panel
        return panel
    }

    /// Small label above the pet showing the code picked in the 行情 panel.
    private func updateQuoteBadge() {
        let code = config.selectedQuote
        guard config.quoteWatcherEnabled, !code.isEmpty,
              let quote = lastQuotes.first(where: { $0.code == code }),
              let pet = petPanel else { quoteBadge?.orderOut(nil); return }
        let panel = ensureQuoteBadge()
        badgeField?.stringValue = "\(quote.name)  \(String(format: "%.3f", quote.price))  \(String(format: "%+.2f%%", quote.changePercent))"
        let f = pet.frame
        var x = f.midX - panel.frame.width / 2
        var y = f.maxY + 8
        if let screen = NSScreen.main?.visibleFrame {
            x = min(max(x, screen.minX + 8), screen.maxX - panel.frame.width - 8)
            y = min(y, screen.maxY - panel.frame.height - 8)
        }
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.orderFrontRegardless()
    }
    @objc private func toggleQuoteWatcher(_ sender: NSMenuItem) {
        ConfigStore.shared.update { $0.quoteWatcherEnabled.toggle() }
        sender.state = config.quoteWatcherEnabled ? .on : .off
    }

    @objc private func refreshQuotes() { QuoteWatcher.shared.refresh() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(togglePetdexAutoSwitch) {
            menuItem.state = config.petdexAutoSwitch ? .on : .off
        }
        if menuItem.action == #selector(toggleQuoteWatcher) {
            menuItem.state = config.quoteWatcherEnabled ? .on : .off
        }
        return true
    }

    // MARK: - New-message awareness (metadata only)

    private func configureUnreadWatcher() {
        if config.unreadWatcherEnabled {
            if !UnreadWatcher.isTrusted {
                statusItem.button?.toolTip = "WaitPet — 新消息感应需要「辅助功能」授权（菜单栏可打开设置）"
            }
            UnreadWatcher.shared.start(appNames: config.unreadAppList, pollSeconds: config.unreadPollSeconds) { [weak self] total, hasNew in
                Task { @MainActor in self?.unreadChanged(total, hasNew: hasNew) }
            }
        } else {
            UnreadWatcher.shared.stop()
            statusItem.button?.title = "🐳"
            statusItem.button?.toolTip = "WaitPet — 点击宠物开始拼写"
        }
    }

    private func unreadChanged(_ total: Int, hasNew: Bool) {
        statusItem.button?.title = total > 0 ? "🐳 \(min(total, 99))" : "🐳"
        statusItem.button?.toolTip = total > 0
            ? "WaitPet — 检测到 \(total) 条未读角标（只读窗口标题数字）"
            : "WaitPet — 点击宠物开始拼写"
        if hasNew {
            flashState("waving")
        } else if total == 0, petState == "waving" {
            setState(cardVisible ? "waiting" : "idle")
        }
    }

    @objc private func toggleUnreadWatcher() {
        if !config.unreadWatcherEnabled && !UnreadWatcher.isTrusted {
            UnreadWatcher.requestPermission()
            notify(title: "需要辅助功能授权",
                  text: "请在 系统设置 → 隐私与安全性 → 辅助功能 里勾选 WaitPet，再开启「新消息感应」。本功能只读取窗口标题里的未读数字，不读消息正文、不联网、不落盘。")
        }
        ConfigStore.shared.update { $0.unreadWatcherEnabled.toggle() }
    }

    @objc private func openAccessibilitySettings() { UnreadWatcher.openPrivacySettings() }

    // MARK: - Wordbook and card state

    private func currentList() -> [Entry] { book.list(mode) }

    private func currentEntry() -> Entry? {
        let list = currentList()
        guard !list.isEmpty else { return nil }
        return list[currentIndex % list.count]
    }

    @objc private func reloadWordbook() {
        book = WordbookSource.shared.reload()
        currentIndex = deck.currentIndex(currentList().count)
        refreshCard()
    }

    private func refreshCard() {
        let list = currentList()
        let entry = currentEntry()
        typing = TypingState(target: entry?.word ?? "")
        let empty = book.words.isEmpty && book.phrases.isEmpty
        cardView.update(entry: entry, language: language, mode: mode, index: currentIndex, total: list.count,
                        notice: "", statusMessage: empty ? "词库为空：" + WordbookSource.shared.origin : "", typing: typing)
    }

    private func switchMode(_ next: Mode) {
        guard next != mode else { return }
        mode = next
        currentIndex = deck.currentIndex(currentList().count)
        refreshCard()
    }

    // MARK: - Typing

    private func type(_ ch: Character) {
        guard cardVisible, currentEntry() != nil else { return }
        typing.type(ch)
        if typing.completed {
            flashState("jumping")
            deck.advance(currentList().count)
            currentIndex = deck.currentIndex(currentList().count)
            refreshCard()
        } else {
            if typing.typed == 0 { flashState("failed") }
            cardView.setTyping(typing)
        }
    }

    private func erase() {
        guard cardVisible, currentEntry() != nil else { return }
        typing.erase()
        cardView.setTyping(typing)
    }

    private func clear() {
        guard cardVisible, currentEntry() != nil else { return }
        typing.clear()
        cardView.setTyping(typing)
    }

    private func peek() {
        guard cardVisible, currentEntry() != nil else { return }
        typing.peek()
        cardView.setTyping(typing)
    }

    // MARK: - Showing the card

    fileprivate func showCard() {
        guard !cardVisible else { refreshCard(); return }
        let petFrame = petPanel.frame
        let cardFrame = cardPanel.frame
        var x = petFrame.midX - cardFrame.width / 2
        var y = petFrame.minY - cardFrame.height + 24
        if let screen = NSScreen.main?.visibleFrame {
            x = min(max(x, screen.minX + 8), screen.maxX - cardFrame.width - 8)
            y = min(max(y, screen.minY + 8), screen.maxY - cardFrame.height - 8)
        }
        cardPanel.setFrameOrigin(NSPoint(x: x, y: y))
        cardVisible = true
        setState("waiting")
        refreshCard()
        cardPanel.orderFrontRegardless()
        cardPanel.makeKey()
        cardPanel.makeFirstResponder(cardView)
    }

    fileprivate func hideCard() {
        cardVisible = false
        cardPanel.orderOut(nil)
        petPanel.orderFrontRegardless()
        flashState("review")
    }

    fileprivate var isCardVisible: Bool { cardVisible }

    @objc private func toggleCard() {
        if cardVisible { hideCard() } else { showCard() }
    }

    // MARK: - Pet interaction

    func petPressed() {
        lastActivity = Date(); idleFired = false
        setState("waving")
    }

    func petDragged(dx: CGFloat) {
        setState(dx < 0 ? "running-left" : "running-right")
        updateQuoteBadge()
    }

    private func setState(_ state: String) {
        petState = state
        petRenderer.setState(state, pet: petdexPet)
    }

    /// Plays a state briefly, then returns to idle (or waiting while the card is open).
    private func flashState(_ state: String) {
        stateReset?.invalidate()
        setState(state)
        stateReset = Timer.scheduledTimer(withTimeInterval: 1.3, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.setState(self.cardVisible ? "waiting" : "idle")
            }
        }
    }

    func petReleased(didDrag: Bool) {
        if didDrag { updateQuoteBadge() }
        if didDrag, config.snapToEdges { snapToNearestEdge() }
        if didDrag { setState("idle"); return }
        guard config.clickShowsCard else { return }
        if cardVisible { hideCard() } else { showCard() }
    }

    private func snapToNearestEdge() {
        guard let screen = NSScreen.main?.visibleFrame ?? petPanel.screen?.visibleFrame else { return }
        let f = petPanel.frame
        let leftX = screen.minX + 12, rightX = screen.maxX - f.width - 12
        let x = (abs(f.minX - leftX) < abs(f.minX - rightX)) ? leftX : rightX
        let y = min(max(f.minY, screen.minY + 12), screen.maxY - f.height - 12)
        petPanel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func showPetMenu(with event: NSEvent) {
        let menu = NSMenu()
        let start = NSMenuItem(title: cardVisible ? "隐藏单词卡" : "开始拼写", action: #selector(toggleCard), keyEquivalent: "")
        start.target = self; menu.addItem(start)
        let custom = NSMenuItem(title: "自定义…", action: #selector(openSettings), keyEquivalent: "")
        custom.target = self; menu.addItem(custom)
        let reload = NSMenuItem(title: "重新加载词库", action: #selector(reloadWordbook), keyEquivalent: "")
        reload.target = self; menu.addItem(reload)
        let petdex = NSMenuItem(title: "导入 Petdex 宠物…", action: #selector(importSlugPrompt), keyEquivalent: "")
        petdex.target = self; menu.addItem(petdex)
        let auto = NSMenuItem(title: "自动切换到新安装的 Petdex 宠物", action: #selector(togglePetdexAutoSwitch), keyEquivalent: "")
        auto.target = self; menu.addItem(auto)
        let unread = NSMenuItem(title: "开启 / 关闭 新消息感应", action: #selector(toggleUnreadWatcher), keyEquivalent: "")
        unread.target = self; menu.addItem(unread)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 WaitPet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        NSMenu.popUpContextMenu(menu, with: event, for: petView)
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let m = Mode(rawValue: raw) { switchMode(m) }
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    // MARK: - Petdex auto-detection (CLI-installed pets)

    private func startPetdexScanner() {
        knownPetdexSlugs = Set(Petdex.installedSlugs(config.petdexDir))
        petdexScanTimer?.invalidate()
        petdexScanTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scanPetdex() }
        }
    }

    private func scanPetdex() {
        let slugs = Set(Petdex.installedSlugs(config.petdexDir))
        let added = slugs.subtracting(knownPetdexSlugs)
        knownPetdexSlugs = slugs
        guard config.petdexAutoSwitch, let newest = added.sorted().last else { return }
        ConfigStore.shared.update { $0.petdexSlug = newest }
        setState("waving")
        statusItem.button?.toolTip = "WaitPet — 已自动切换到新宠物 \(newest)"
    }

    @objc private func togglePetdexAutoSwitch(_ sender: NSMenuItem) {
        ConfigStore.shared.update { $0.petdexAutoSwitch.toggle() }
        sender.state = config.petdexAutoSwitch ? .on : .off
    }

    @objc private func openCodexPetsDir() {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/pets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    // MARK: - Petdex import

    @objc func importSlugPrompt() {
        let alert = NSAlert()
        alert.messageText = "导入 Petdex 宠物"
        alert.informativeText = "可以直接粘贴 npx petdex@latest install shinchan、宠物页链接，或只填 slug（例如 boba）。也会自动检测你在终端里用官方 CLI 安装的宠物。"
        alert.addButton(withTitle: "导入")
        alert.addButton(withTitle: "取消")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "npx petdex@latest install shinchan / boba"
        field.stringValue = config.petdexSlug
        alert.accessoryView = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let slug = Petdex.parseSlug(field.stringValue) else {
            notify(title: "无法识别", text: "请输入 slug、npx petdex install <slug> 命令或 petdex.dev 宠物链接")
            return
        }
        Task { @MainActor in
            do {
                let pet = try await Petdex.install(slug: slug)
                ConfigStore.shared.update { $0.petdexSlug = pet.slug }
                self.setState("waving")
                self.notify(title: "已导入 Petdex 宠物", text: "\(pet.name) · \(pet.columns)×\(pet.rows) 图集")
            } catch {
                self.notify(title: "导入失败", text: error.localizedDescription)
            }
        }
    }

    @objc func importDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "选择包含 pet.json 与 spritesheet.webp/png 的宠物目录"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        guard let pet = Petdex.resolve(dir: dir) else {
            notify(title: "导入失败", text: "目录里找不到 pet.json 或可解码的 spritesheet")
            return
        }
        ConfigStore.shared.update {
            $0.petdexDir = dir.deletingLastPathComponent().path
            $0.petdexSlug = dir.lastPathComponent
        }
        setState("waving")
        notify(title: "已导入本地宠物", text: "\(pet.name) · \(pet.columns)×\(pet.rows) 图集")
    }

    private func notify(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    // MARK: - Timers and hotkey

    private func startTimers() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.frame &+= 1
                self.petRenderer.setFrame(self.frame / 6)  // ~1s per frame; Petdex sheets are 700–1000ms
                self.idleTick()
            }
        }
    }

    private func idleTick() {
        // Only react while the app is running and the card is hidden.
        guard config.idleTriggerSeconds > 0, !idleFired, !cardVisible else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved)
        if idle < 2 { lastActivity = Date(); return }
        if Date().timeIntervalSince(lastActivity) >= config.idleTriggerSeconds {
            idleFired = true
            showCard()
        }
    }

    private func registerHotkey() {
        unregisterHotkey()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let userData, let event else { return noErr }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let controller = Unmanaged<AppController>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { controller.toggleCard() }
            return noErr
        }, 1, &eventType, selfPtr, &hotkeyHandler)
        let id = EventHotKeyID(signature: OSType(0x57505454), id: 1)
        RegisterEventHotKey(config.hotkeyKeyCode, config.hotkeyModifiers, id, GetApplicationEventTarget(), 0, &hotkeyRef)
    }

    private func unregisterHotkey() {
        if let ref = hotkeyRef { UnregisterEventHotKey(ref); hotkeyRef = nil }
        if let handler = hotkeyHandler { RemoveEventHandler(handler); hotkeyHandler = nil }
    }
}

// MARK: - Filesystem watcher for wordbook hot reload

@MainActor
final class WatchPaths {
    static let shared = WatchPaths()
    private var sources: [DispatchSourceFileSystemObject] = []
    private var timer: Timer?
    private var handler: (() -> Void)?
    private var directoryFD: Int32 = -1

    func start(_ handler: @escaping () -> Void) {
        self.handler = handler
        let dir = PetConfig.storeURL.deletingLastPathComponent()
        directoryFD = open(dir.path, O_EVTONLY)
        guard directoryFD >= 0 else { return }
        let fd = directoryFD
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        // Frameworks can invoke this block on a background queue; hop to the main actor before
        // touching AppKit-owned state (Timer, handler).
        source.setEventHandler { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.timer?.invalidate()
                self.timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
                    Task { @MainActor in self.handler?() }
                }
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        sources.append(source)
    }
}

// MARK: - Settings window

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var fields: [String: NSTextField] = [:]
    private var sliders: [String: NSSlider] = [:]
    private var checks: [String: NSButton] = [:]
    private var hotkeyButton: NSButton?

    private lazy var settingsWindow: NSWindow = {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
                           styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        win.title = "WaitPet 自定义"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        win.contentView = makeContent()
        win.setFrameAutosaveName("WaitPetSettings")
        return win
    }()

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        syncFields()
        settingsWindow.makeKeyAndOrderFront(nil)
    }

    private func row(_ label: String, _ control: NSView) -> NSView {
        let l = NSTextField(labelWithString: label)
        l.alignment = .right
        l.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let stack = NSStackView(views: [l, control])
        stack.orientation = .horizontal
        stack.spacing = 10
        return stack
    }

    private func textField(_ key: String, width: CGFloat = 240) -> NSTextField {
        let field = NSTextField(string: "")
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        field.identifier = NSUserInterfaceItemIdentifier(key)
        field.target = self
        field.action = #selector(fieldChanged(_:))
        fields[key] = field
        return field
    }

    private func slider(_ key: String, min: Double, max: Double, value: Double) -> NSSlider {
        let s = NSSlider(value: value, minValue: min, maxValue: max, target: self, action: #selector(sliderChanged(_:)))
        s.identifier = NSUserInterfaceItemIdentifier(key)
        s.widthAnchor.constraint(equalToConstant: 220).isActive = true
        sliders[key] = s
        return s
    }

    private func check(_ key: String, _ title: String) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: #selector(checkChanged(_:)))
        b.identifier = NSUserInterfaceItemIdentifier(key)
        checks[key] = b
        return b
    }

    private func makeContent() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)

        stack.addArrangedSubview(row("名称", textField("name")))
        stack.addArrangedSubview(row("主题色 (#RRGGBB)", textField("accentColor")))
        stack.addArrangedSubview(row("缩放（0.5–2.0）", slider("scale", min: 0.5, max: 2.0, value: 1.0)))
        stack.addArrangedSubview(row("不透明度（0.3–1.0）", slider("opacity", min: 0.3, max: 1.0, value: 1.0)))
        stack.addArrangedSubview(row("空闲触发（秒，0=关闭）", textField("idleTriggerSeconds")))

        let box = NSStackView(views: [check("alwaysOnTop", "始终置顶"), check("snapToEdges", "拖动后吸附屏幕边缘"),
                                       check("draggable", "允许拖动"), check("clickShowsCard", "点击宠物弹出单词卡"),
                                       check("hotkeyEnabled", "启用全局热键 Ctrl+Option+V"),
                                       check("unreadWatcherEnabled", "有未读消息时挥手（需辅助功能授权，只读角标）"),
                                       check("quoteWatcherEnabled", "盯盘模式（westock 行情）")])
        box.orientation = .vertical
        box.alignment = .leading
        stack.addArrangedSubview(box)

        stack.addArrangedSubview(row("宠物图集（PNG 帧条）", textField("atlasPath", width: 220)))
        let pick = NSButton(title: "选择图集…", target: self, action: #selector(pickAtlas))
        stack.addArrangedSubview(pick)
        stack.addArrangedSubview(row("单帧尺寸（宽×高）与帧数", makeAtlasRow()))

        let petdexLabel = NSTextField(labelWithString: "Petdex 宠物（petdex.dev）")
        petdexLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        stack.addArrangedSubview(petdexLabel)
        stack.addArrangedSubview(row("当前 slug（空=不用）", textField("petdexSlug")))
        let importRow = NSStackView()
        importRow.orientation = NSUserInterfaceLayoutOrientation.horizontal
        importRow.spacing = 10
        importRow.addArrangedSubview(NSButton(title: "从 Petdex 导入…", target: NSApp.delegate, action: #selector(AppController.importSlugPrompt)))
        importRow.addArrangedSubview(NSButton(title: "导入本地目录…", target: NSApp.delegate, action: #selector(AppController.importDirectory)))
        stack.addArrangedSubview(importRow)
        stack.addArrangedSubview(row("本地宠物根目录（可选）", textField("petdexDir")))

        let unreadLabel = NSTextField(labelWithString: "新消息感应（只读元信息，默认关闭）")
        unreadLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        stack.addArrangedSubview(unreadLabel)
        stack.addArrangedSubview(row("监视的 App 名（逗号分隔）", textField("unreadApps")))
        stack.addArrangedSubview(row("轮询秒数（2–60）", textField("unreadPollSeconds", width: 60)))
        let auth = NSButton(title: "请求辅助功能授权…", target: self, action: #selector(requestAccessibility))
        stack.addArrangedSubview(auth)
        let unreadHint = NSTextField(wrappingLabelWithString: "只通过 macOS 辅助功能读取指定 App 的窗口标题里形如「(3) / 未读 3」的数字，用来切换宠物动作；不读取消息正文、不读取聊天数据库、不联网、不落盘。未授权时保持静默。工作电脑请先确认公司合规要求。")
        unreadHint.font = .systemFont(ofSize: 11)
        unreadHint.textColor = .secondaryLabelColor
        unreadHint.widthAnchor.constraint(equalToConstant: 420).isActive = true
        stack.addArrangedSubview(unreadHint)

        let quoteLabel = NSTextField(labelWithString: "盯盘模式（westock CLI，默认关闭）")
        quoteLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        stack.addArrangedSubview(quoteLabel)
        stack.addArrangedSubview(row("自选代码（逗号分隔，带前缀）", textField("watchlist")))
        stack.addArrangedSubview(row("轮询秒数（30–600）", textField("quotePollSeconds", width: 60)))
        stack.addArrangedSubview(row("异动阈值 %（0.1–20）", textField("alertPercent", width: 60)))
        stack.addArrangedSubview(row("westock CLI 路径（空=自动）", textField("westockPath")))
        let hours = check("quoteTradingHoursOnly", "只在 A 股交易时段轮询")
        stack.addArrangedSubview(hours)
        let quoteHint = NSTextField(wrappingLabelWithString: "通过本机 westock CLI（腾讯自选股数据接口）读取客观行情，涨/跌/异动映射到宠物动作；只做提醒、不代下单、不上传持仓。行情可能有延迟，以交易所官方为准，不构成投资建议。")
        quoteHint.font = .systemFont(ofSize: 11)
        quoteHint.textColor = .secondaryLabelColor
        quoteHint.widthAnchor.constraint(equalToConstant: 420).isActive = true
        stack.addArrangedSubview(quoteHint)

        let hint = NSTextField(wrappingLabelWithString: "词库：~/Library/Application Support/WaitPet/words.json（改完自动热加载）。Petdex 图集缓存在同目录 pets/<slug>/；素材版权归各自提交者，仅在本机导入使用，不随应用分发。图集留空且未设 slug 时使用内置小鲸鱼。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.widthAnchor.constraint(equalToConstant: 420).isActive = true
        stack.addArrangedSubview(hint)

        let reset = NSButton(title: "恢复默认", target: self, action: #selector(resetDefaults))
        let close = NSButton(title: "完成", target: self, action: #selector(closeWindow))
        let buttons = NSStackView(views: [reset, close])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        stack.addArrangedSubview(buttons)
        return stack
    }

    private func makeAtlasRow() -> NSView {
        let w = textField("frameWidth", width: 52)
        let h = textField("frameHeight", width: 52)
        let n = textField("framesIdle", width: 52)
        let s = NSStackView(views: [w, NSTextField(labelWithString: "×"), h, NSTextField(labelWithString: "帧数"), n])
        s.orientation = .horizontal
        s.spacing = 6
        return s
    }

    private func syncFields() {
        let c = ConfigStore.shared.config
        fields["name"]?.stringValue = c.name
        fields["accentColor"]?.stringValue = c.accentColor
        fields["idleTriggerSeconds"]?.stringValue = String(Int(c.idleTriggerSeconds))
        fields["atlasPath"]?.stringValue = c.atlasPath
        fields["frameWidth"]?.stringValue = String(c.frameWidth)
        fields["frameHeight"]?.stringValue = String(c.frameHeight)
        fields["framesIdle"]?.stringValue = String(c.framesIdle)
        fields["petdexSlug"]?.stringValue = c.petdexSlug
        fields["petdexDir"]?.stringValue = c.petdexDir
        sliders["scale"]?.doubleValue = c.scale
        sliders["opacity"]?.doubleValue = c.opacity
        checks["alwaysOnTop"]?.state = c.alwaysOnTop ? .on : .off
        checks["snapToEdges"]?.state = c.snapToEdges ? .on : .off
        checks["draggable"]?.state = c.draggable ? .on : .off
        checks["clickShowsCard"]?.state = c.clickShowsCard ? .on : .off
        checks["hotkeyEnabled"]?.state = c.hotkeyEnabled ? .on : .off
        checks["unreadWatcherEnabled"]?.state = c.unreadWatcherEnabled ? .on : .off
        checks["quoteWatcherEnabled"]?.state = c.quoteWatcherEnabled ? .on : .off
        checks["quoteTradingHoursOnly"]?.state = c.quoteTradingHoursOnly ? .on : .off
        fields["watchlist"]?.stringValue = c.watchlist
        fields["quotePollSeconds"]?.stringValue = String(Int(c.quotePollSeconds))
        fields["alertPercent"]?.stringValue = String(c.alertPercent)
        fields["westockPath"]?.stringValue = c.westockPath
        fields["unreadApps"]?.stringValue = c.unreadApps
        fields["unreadPollSeconds"]?.stringValue = String(Int(c.unreadPollSeconds))
    }

    @objc private func fieldChanged(_ sender: NSTextField) {
        guard let key = sender.identifier?.rawValue else { return }
        let value = sender.stringValue
        ConfigStore.shared.update { c in
            switch key {
            case "name": c.name = value
            case "accentColor": if NSColor(hex: value) != nil { c.accentColor = value }
            case "idleTriggerSeconds": c.idleTriggerSeconds = Double(value) ?? c.idleTriggerSeconds
            case "atlasPath": c.atlasPath = value
            case "frameWidth": c.frameWidth = Int(value) ?? c.frameWidth
            case "frameHeight": c.frameHeight = Int(value) ?? c.frameHeight
            case "framesIdle": c.framesIdle = Int(value) ?? c.framesIdle
            case "petdexSlug": c.petdexSlug = value
            case "petdexDir": c.petdexDir = value
            case "unreadApps": c.unreadApps = value
            case "unreadPollSeconds": c.unreadPollSeconds = Double(value) ?? c.unreadPollSeconds
            case "watchlist": c.watchlist = value
            case "quotePollSeconds": c.quotePollSeconds = Double(value) ?? c.quotePollSeconds
            case "alertPercent": c.alertPercent = Double(value) ?? c.alertPercent
            case "westockPath": c.westockPath = value
            default: break
            }
        }
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        guard let key = sender.identifier?.rawValue else { return }
        ConfigStore.shared.update { c in
            if key == "scale" { c.scale = sender.doubleValue } else { c.opacity = sender.doubleValue }
        }
    }

    @objc private func checkChanged(_ sender: NSButton) {
        guard let key = sender.identifier?.rawValue else { return }
        let on = sender.state == .on
        ConfigStore.shared.update { c in
            switch key {
            case "alwaysOnTop": c.alwaysOnTop = on
            case "snapToEdges": c.snapToEdges = on
            case "draggable": c.draggable = on
            case "clickShowsCard": c.clickShowsCard = on
            case "hotkeyEnabled": c.hotkeyEnabled = on
            case "unreadWatcherEnabled": c.unreadWatcherEnabled = on
            case "quoteWatcherEnabled": c.quoteWatcherEnabled = on
            case "quoteTradingHoursOnly": c.quoteTradingHoursOnly = on
            default: break
            }
        }
    }

    @objc private func requestAccessibility() { UnreadWatcher.requestPermission() }

    @objc private func pickAtlas() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            fields["atlasPath"]?.stringValue = url.path
            ConfigStore.shared.update { $0.atlasPath = url.path }
        }
    }

    @objc private func resetDefaults() {
        ConfigStore.shared.update { $0 = PetConfig() }
        syncFields()
    }

    @objc private func closeWindow() { settingsWindow.close() }
}
