import AppKit
import Carbon

/// Floating, transparent, borderless panel hosting the pet sprite.
final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The full-size pet panel. `hitTest` returns nil outside the pet so clicks pass through.
final class PetView: NSView {
    weak var controller: AppController?
    private var dragOrigin: NSPoint?
    private var didDrag = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let controller, controller.petHitRect.contains(point) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        dragOrigin = event.locationInWindow
        didDrag = false
        controller?.petPressed()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let controller, controller.dragEnabled, let origin = dragOrigin,
              let window = window else { return }
        let now = event.locationInWindow
        let dx = now.x - origin.x, dy = now.y - origin.y
        if abs(dx) > 2 || abs(dy) > 2 { didDrag = true; controller.petDragged(dx: dx) }
        window.setFrameOrigin(NSPoint(x: window.frame.origin.x + dx, y: window.frame.origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        dragOrigin = nil
        controller?.petReleased(didDrag: didDrag)
        didDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.showPetMenu(with: event)
    }

    override var acceptsFirstResponder: Bool { false }
}

/// Draws either the vector pet, a legacy single-row strip, or a Petdex 8xN atlas.
final class PetRenderer: NSView {
    private(set) var image: NSImage?
    private var frameIndex = 0
    private var frameCount = 1
    private var stateRow = 0
    private var columns = 1
    private var rows = 1
    private var cellWidth: CGFloat = 192
    private var cellHeight: CGFloat = 208
    private var legacyStrip = true
    private var accent = NSColor.systemBlue

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    func configureLegacy(atlasPath: String, accent: NSColor, frameWidth: Int, frameHeight: Int, frames: Int) {
        frameIndex = 0
        frameCount = max(1, frames)
        stateRow = 0
        columns = max(1, frames)
        rows = 1
        cellWidth = CGFloat(frameWidth)
        cellHeight = CGFloat(frameHeight)
        legacyStrip = true
        self.accent = accent
        image = (!atlasPath.isEmpty && NSImage(contentsOfFile: atlasPath)?.isValid == true)
            ? NSImage(contentsOfFile: atlasPath) : nil
        needsDisplay = true
    }

    func configurePetdex(_ pet: Petdex.Pet, accent: NSColor) {
        frameIndex = 0
        frameCount = max(1, pet.frames.first ?? pet.columns)
        stateRow = 0
        columns = max(1, pet.columns)
        rows = max(1, pet.rows)
        cellWidth = CGFloat(pet.frameWidth)
        cellHeight = CGFloat(pet.frameHeight)
        legacyStrip = false
        self.accent = accent
        image = NSImage(contentsOfFile: pet.sheetPath)
        needsDisplay = true
    }

    func setState(_ state: String, pet: Petdex.Pet?) {
        guard let pet else { return }
        stateRow = Petdex.row(for: state, pet: pet)
        frameCount = max(1, Petdex.frames(for: state, pet: pet))
        frameIndex = 0
        needsDisplay = true
    }

    func setFrame(_ index: Int) {
        guard frameCount > 1 else { return }
        frameIndex = index % frameCount
        needsDisplay = true
    }

    var currentFrameCount: Int { frameCount }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        if let image {
            let src: NSRect
            if legacyStrip {
                let cellW = image.size.width / CGFloat(columns)
                src = NSRect(x: CGFloat(frameIndex) * cellW, y: 0, width: cellW, height: image.size.height)
            } else {
                src = NSRect(x: CGFloat(frameIndex) * cellWidth,
                             y: CGFloat(stateRow) * cellHeight,
                             width: cellWidth, height: cellHeight)
            }
            image.draw(in: bounds, from: src, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            drawMascot(in: ctx, in: bounds)
        }
    }

    private func drawMascot(in ctx: CGContext, in rect: NSRect) {
        let size = min(rect.width, rect.height)
        let cx = rect.midX, cy = rect.midY
        let body = CGRect(x: cx - size * 0.36, y: cy - size * 0.30, width: size * 0.72, height: size * 0.56)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.02), blur: size * 0.05, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        let bodyPath = CGPath(roundedRect: body, cornerWidth: size * 0.24, cornerHeight: size * 0.24, transform: nil)
        ctx.addPath(bodyPath)
        ctx.setFillColor(accent.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        let belly = CGRect(x: cx - size * 0.22, y: cy - size * 0.24, width: size * 0.44, height: size * 0.20)
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.22).cgColor)
        ctx.fillEllipse(in: belly)

        let eyeSize = size * 0.11
        for sign in [-1.0, 1.0] {
            let eye = CGRect(x: cx + CGFloat(sign) * size * 0.15 - eyeSize / 2, y: cy + size * 0.04, width: eyeSize, height: eyeSize)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: eye)
            let pupil = eye.insetBy(dx: eyeSize * 0.28, dy: eyeSize * 0.28)
            ctx.setFillColor(NSColor(calibratedWhite: 0.12, alpha: 1).cgColor)
            ctx.fillEllipse(in: pupil)
        }
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: cx - size * 0.08, y: cy - size * 0.06))
        mouth.addQuadCurve(to: CGPoint(x: cx + size * 0.08, y: cy - size * 0.06), control: CGPoint(x: cx, y: cy - size * 0.15))
        ctx.addPath(mouth)
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.12, alpha: 1).cgColor)
        ctx.setLineWidth(size * 0.025)
        ctx.setLineCap(.round)
        ctx.strokePath()
        let tuft = CGMutablePath()
        tuft.move(to: CGPoint(x: cx - size * 0.03, y: cy + size * 0.25))
        tuft.addQuadCurve(to: CGPoint(x: cx + size * 0.06, y: cy + size * 0.38), control: CGPoint(x: cx - size * 0.02, y: cy + size * 0.38))
        tuft.addQuadCurve(to: CGPoint(x: cx + size * 0.03, y: cy + size * 0.25), control: CGPoint(x: cx + size * 0.10, y: cy + size * 0.32))
        ctx.addPath(tuft)
        ctx.setFillColor(accent.cgColor)
        ctx.fillPath()
    }
}

/// Renders the word card inside a non-activating floating panel.
final class CardView: NSView {
    var onType: ((Character) -> Void)?
    var onErase: (() -> Void)?
    var onClear: (() -> Void)?
    var onPeek: (() -> Void)?
    var onClose: (() -> Void)?
    var onLanguage: (() -> Void)?
    var onMode: ((Mode) -> Void)?
    var onRefresh: (() -> Void)?
    var onQuoteView: ((Bool) -> Void)?
    var onSelectQuote: ((String) -> Void)?

    private(set) var entry: Entry?
    private(set) var language: GlossLanguage = .zh
    private(set) var mode: Mode = .word
    private(set) var total = 0
    private(set) var index = 0
    private(set) var typing = TypingState(target: "")
    private(set) var notice = ""
    private(set) var statusMessage = ""
    private var buttons: [(rect: NSRect, action: () -> Void)] = []
    private(set) var quotes: [Quote] = []
    var selectedQuote: String = ""
    private(set) var quoteWatcherEnabled = false
    var showQuotes = false

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    func setQuotes(_ quotes: [Quote], enabled: Bool) {
        self.quotes = quotes
        self.quoteWatcherEnabled = enabled
        if !enabled { showQuotes = false }
        needsDisplay = true
    }

    func update(entry: Entry?, language: GlossLanguage, mode: Mode, index: Int, total: Int,
                notice: String, statusMessage: String, typing: TypingState) {
        self.entry = entry
        self.language = language
        self.mode = mode
        self.index = index
        self.total = total
        self.notice = notice
        self.statusMessage = statusMessage
        self.typing = typing
        needsDisplay = true
    }

    func setTyping(_ typing: TypingState) {
        self.typing = typing
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onClose?(); return }
        if event.keyCode == 48 { onPeek?(); return }
        if event.keyCode == 51 || event.keyCode == 117 { onErase?(); return }
        if event.keyCode == 36 || event.keyCode == 76 { onClear?(); return }
        guard let chars = event.charactersIgnoringModifiers, let first = chars.first else { return }
        if first == " " { return }
        if showQuotes { return }
        if first.isLetter { onType?(first) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        buttons = []
        let w = bounds.width, h = bounds.height
        let card = bounds.insetBy(dx: 4, dy: 4)
        let cardPath = CGPath(roundedRect: card, cornerWidth: 14, cornerHeight: 14, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 18, color: NSColor.black.withAlphaComponent(0.30).cgColor)
        ctx.addPath(cardPath)
        ctx.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(cardPath)
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.80, alpha: 1).cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()

        let ink = NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.16, alpha: 1)
        let secondary = NSColor(calibratedRed: 0.42, green: 0.45, blue: 0.50, alpha: 1)
        let tertiary = NSColor(calibratedRed: 0.58, green: 0.61, blue: 0.66, alpha: 1)
        let green = NSColor(calibratedRed: 0.12, green: 0.55, blue: 0.25, alpha: 1)

        drawText(showQuotes ? "行情快照" : "等待时的单词卡", at: CGPoint(x: 18, y: h - 30), font: .systemFont(ofSize: 13, weight: .semibold), color: ink)
        if !showQuotes {
            let progress = total > 0 ? "\(index + 1) / \(total)" : "—"
            let progressWidth = textWidth(progress, font: .systemFont(ofSize: 11))
            drawText(progress, at: CGPoint(x: w - 96 - progressWidth, y: h - 28), font: .systemFont(ofSize: 11), color: tertiary)
        }

        addButton("↻", x: w - 96, y: h - 32, size: CGSize(width: 22, height: 22)) { self.onRefresh?() }
        addButton(language.title, x: w - 70, y: h - 32, size: CGSize(width: 40, height: 22)) { self.onLanguage?() }
        addButton("×", x: w - 26, y: h - 32, size: CGSize(width: 20, height: 22)) { self.onClose?() }

        var mx: CGFloat = 18
        for m in Mode.allCases {
            let title = m.title
            let bw = textWidth(title, font: .systemFont(ofSize: 11, weight: .medium)) + 20
            let active = !showQuotes && m == mode
            addButton(title, x: mx, y: h - 64, size: CGSize(width: bw, height: 22), active: active) {
                self.showQuotes = false
                self.onMode?(m)
            }
            mx += bw + 6
        }
        let qbw = textWidth("行情", font: .systemFont(ofSize: 11, weight: .medium)) + 20
        addButton("行情", x: mx, y: h - 64, size: CGSize(width: qbw, height: 22), active: showQuotes) {
            self.showQuotes.toggle()
            self.onQuoteView?(self.showQuotes)
            self.needsDisplay = true
        }

        if showQuotes {
            drawQuotePanel(in: ctx, width: w, height: h, ink: ink, secondary: secondary, tertiary: tertiary, green: green)
            return
        }

        if !notice.isEmpty {
            drawText(notice, at: CGPoint(x: 18, y: h - 90), font: .systemFont(ofSize: 11), color: secondary)
        } else if !quotes.isEmpty {
            // Keep this on ONE short line: full names live in the 行情 panel.
            let summary = "行情  " + quotes.prefix(3).map { String(format: "%+.2f%%", $0.changePercent) }.joined(separator: "  ·  ")
            let font = NSFont.systemFont(ofSize: 10.5)
            drawText(summary, at: CGPoint(x: (w - textWidth(summary, font: font)) / 2, y: h - 92),
                     font: font, color: tertiary)
        } else if quoteWatcherEnabled {
            drawText("盯盘已开启 · 点「行情」查看快照", at: CGPoint(x: 18, y: h - 92),
                     font: .systemFont(ofSize: 10.5), color: tertiary)
        }

        guard let entry else {
            let lines = statusMessage.isEmpty ? "暂无词条" : statusMessage
            drawWrapped(lines, in: CGRect(x: 22, y: 48, width: w - 44, height: 54), font: .systemFont(ofSize: 12), color: secondary, centered: true)
            return
        }

        drawWrapped(language.text(entry), in: CGRect(x: 18, y: h - 130, width: w - 36, height: 34), font: .systemFont(ofSize: 13), color: secondary, centered: true)

        let chars = Array(entry.word)
        let cellW: CGFloat = mode == .phrase ? 16 : 21
        let gap: CGFloat = 2
        let totalW = CGFloat(chars.count) * (cellW + gap) - gap
        var lx = (w - totalW) / 2
        let baselineY: CGFloat = 52
        let font = NSFont.monospacedSystemFont(ofSize: mode == .phrase ? 16 : 20, weight: .semibold)
        for (i, ch) in chars.enumerated() {
            if ch == " " { lx += cellW * 0.6; continue }
            let visible = typing.revealed || i < typing.typed
            let isCursor = i == typing.typed && !typing.revealed && !typing.completed
            let color: NSColor = visible ? (i < typing.typed && !typing.revealed ? green : secondary) : ink
            let glyph = visible ? String(ch) : ""
            let gw = textWidth(glyph, font: font)
            drawText(glyph, at: CGPoint(x: lx + (cellW - gw) / 2, y: baselineY), font: font, color: color)
            let line = CGRect(x: lx, y: baselineY - 3, width: cellW, height: 2)
            let underline = visible ? color : NSColor(calibratedWhite: 0.68, alpha: isCursor ? 0.45 : 1)
            ctx.setFillColor(underline.cgColor)
            ctx.fill(line)
            lx += cellW + gap
        }

        drawWrapped("点击卡片后拼写 · 退格删一个字母 · 回车清空 · Tab 看答案 · Esc 隐藏",
                    in: CGRect(x: 14, y: 12, width: w - 28, height: 32), font: .systemFont(ofSize: 10.5), color: tertiary, centered: true)
    }

    private func drawQuotePanel(in ctx: CGContext, width w: CGFloat, height h: CGFloat,
                               ink: NSColor, secondary: NSColor, tertiary: NSColor, green: NSColor) {
        if quotes.isEmpty {
            drawWrapped(quoteWatcherEnabled ? "暂无行情（非交易时段或未安装 westock CLI）" : "未开启盯盘模式",
                        in: CGRect(x: 18, y: 60, width: w - 36, height: 60),
                        font: .systemFont(ofSize: 12), color: secondary, centered: true)
            return
        }
        var y = h - 96
        for q in quotes.prefix(3) {
            let rowRect = CGRect(x: 14, y: y - 6, width: w - 28, height: 24)
            if q.code == selectedQuote {
                ctx.setFillColor(NSColor(calibratedRed: 0.88, green: 0.93, blue: 1.0, alpha: 0.8).cgColor)
                ctx.addPath(CGPath(roundedRect: rowRect, cornerWidth: 6, cornerHeight: 6, transform: nil))
                ctx.fillPath()
            }
            let code = q.code
            buttons.append((rect: rowRect, action: { self.onSelectQuote?(code) }))
            drawText(q.name, at: CGPoint(x: 18, y: y), font: .systemFont(ofSize: 11, weight: .medium), color: ink)
            let price = String(format: "%.3f", q.price)
            let pw = textWidth(price, font: .monospacedSystemFont(ofSize: 11, weight: .regular))
            drawText(price, at: CGPoint(x: w - 18 - pw - 66, y: y), font: .monospacedSystemFont(ofSize: 11, weight: .regular), color: secondary)
            let change = String(format: "%+.2f%%", q.changePercent)
            let cw = textWidth(change, font: .systemFont(ofSize: 11, weight: .semibold))
            let up = q.changePercent >= 0
            drawText(change, at: CGPoint(x: w - 18 - cw, y: y), font: .systemFont(ofSize: 11, weight: .semibold),
                     color: up ? green : NSColor(calibratedRed: 0.75, green: 0.20, blue: 0.20, alpha: 1))
            y -= 26
        }
        let time = quotes.first?.time ?? ""
        drawWrapped("westock 数据 \(time) · 量比/延迟以交易所为准 · 不构成投资建议",
                    in: CGRect(x: 14, y: 14, width: w - 28, height: 30), font: .systemFont(ofSize: 10), color: tertiary, centered: true)
    }

    private func textWidth(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func drawText(_ text: String, at point: CGPoint, font: NSFont, color: NSColor) {
        (text as NSString).draw(at: point, withAttributes: [.font: font, .foregroundColor: color])
    }

    private func drawWrapped(_ text: String, in rect: CGRect, font: NSFont, color: NSColor, centered: Bool) {
        let style = NSMutableParagraphStyle()
        style.alignment = centered ? .center : .left
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private func addButton(_ title: String, x: CGFloat, y: CGFloat, size: CGSize, active: Bool = false, action: @escaping () -> Void) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
        buttons.append((rect: rect, action: action))
        let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(path)
        let fill = active ? NSColor(calibratedRed: 0.32, green: 0.47, blue: 0.85, alpha: 0.16) : NSColor(calibratedWhite: 0.97, alpha: 1)
        ctx.setFillColor(fill.cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        let stroke = active ? NSColor(calibratedRed: 0.32, green: 0.47, blue: 0.85, alpha: 1) : NSColor(calibratedWhite: 0.80, alpha: 1)
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(1)
        ctx.strokePath()
        let font = NSFont.systemFont(ofSize: 11, weight: active ? .semibold : .regular)
        let tw = textWidth(title, font: font)
        let th = font.ascender - font.descender
        let textColor = active ? NSColor(calibratedRed: 0.24, green: 0.40, blue: 0.78, alpha: 1) : NSColor(calibratedRed: 0.20, green: 0.22, blue: 0.25, alpha: 1)
        drawText(title, at: CGPoint(x: rect.midX - tw / 2, y: rect.midY - th / 2 + 1), font: font, color: textColor)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for button in buttons where button.rect.contains(p) {
            button.action()
            return
        }
    }
}
