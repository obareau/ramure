import AppKit

/// Touche de machine : un capuchon qui s'enfonce, orange quand la fonction est active.
final class KeyCap: NSControl {
    let symbol: String, label: String
    var lit = false { didSet { if lit != oldValue { needsDisplay = true; setAccessibilityValue(lit ? 1 : 0) } } }
    private var down = false { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { if isEnabled != oldValue { needsDisplay = true } } }

    init(_ symbol: String, _ label: String, _ help: String, _ target: AnyObject?, _ action: Selector) {
        self.symbol = symbol; self.label = label
        super.init(frame: .zero)
        self.target = target; self.action = action
        toolTip = help
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        setAccessibilityHelp(help)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        DispatchQueue.main.async { self.sendAction(self.action, to: self.target) }
        return true
    }
    private var attributes: [NSAttributedString.Key: Any] {
        [.font: Theme.mono(9.5, bold: true), .foregroundColor: lit ? NSColor(hex: 0x171512) : Theme.cream]
    }
    override var intrinsicContentSize: NSSize { NSSize(width: max(38, (label as NSString).size(withAttributes: attributes).width + 12), height: 42) }

    override func mouseDown(with e: NSEvent) { if isEnabled { down = true } }
    override func mouseDragged(with e: NSEvent) { if isEnabled { down = bounds.contains(convert(e.locationInWindow, from: nil)) } }
    override func mouseUp(with e: NSEvent) { if down { down = false; sendAction(action, to: target) } }

    override func draw(_ r: NSRect) {
        let c = NSGraphicsContext.current?.cgContext
        c?.saveGState()
        c?.setAlpha(isEnabled ? 1 : 0.4)
        c?.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { c?.endTransparencyLayer(); c?.restoreGState() }
        let lip: CGFloat = down ? 1 : 3
        let base = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        (lit ? NSColor(hex: 0x9A440A) : NSColor(hex: 0x0F0E0D)).setFill()
        base.fill()
        let cap = NSRect(x: 1, y: 4 - lip, width: bounds.width - 2, height: bounds.height - 5)
        let top = NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4)
        (lit ? NSGradient(starting: NSColor(hex: 0xFF8A3A), ending: Theme.accent)! : NSGradient(starting: NSColor(hex: 0x35322E), ending: NSColor(hex: 0x272522))!)
            .draw(in: top, angle: 90)
        NSColor(white: 1, alpha: lit ? 0.35 : 0.12).setStroke()
        let edge = NSBezierPath()
        edge.move(to: NSPoint(x: cap.minX + 4, y: cap.minY + 0.5)); edge.line(to: NSPoint(x: cap.maxX - 4, y: cap.minY + 0.5)); edge.stroke()
        let ink = lit ? NSColor(hex: 0x171512) : Theme.cream
        if let i = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold).applying(.init(paletteColors: [ink]))) {
            i.draw(in: NSRect(x: cap.midX - i.size.width / 2, y: cap.minY + 13 - i.size.height / 2, width: i.size.width, height: i.size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let s = (label as NSString).size(withAttributes: attributes)
        (label as NSString).draw(at: NSPoint(x: cap.midX - s.width / 2, y: cap.maxY - s.height - 2), withAttributes: attributes)
    }
}

/// Petit afficheur : ce que contient la carte, en vrais chiffres.
final class Screen: NSView {
    var cells: [(String, String)] = [] { didSet { needsDisplay = true; setAccessibilityLabel(cells.map { "\($0.0) \($0.1)" }.joined(separator: ", ")) } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
        NSColor(hex: 0x1A0E06).setFill(); p.fill()
        NSColor(hex: 0x3B3732).setStroke(); p.lineWidth = 2; p.stroke()
        let w = (bounds.width - 16) / CGFloat(max(1, cells.count))
        for (i, c) in cells.enumerated() {
            let x = 10 + CGFloat(i) * w
            (c.0 as NSString).draw(at: NSPoint(x: x, y: 6), withAttributes: [.font: Theme.mono(8, bold: true), .foregroundColor: Theme.accent.withAlphaComponent(0.6), .kern: 1.5])
            (c.1 as NSString).draw(at: NSPoint(x: x, y: 17), withAttributes: [.font: Theme.mono(15, bold: true), .foregroundColor: Theme.accent])
        }
    }
}

/// Façade du haut : le nom, les touches, l'afficheur, la recherche.
final class Header: NSView {
    let groups: [[KeyCap]]
    let screen = Screen(frame: .zero)
    let search = NSSearchField()

    init(groups: [[KeyCap]]) {
        self.groups = groups
        super.init(frame: .zero)
        groups.joined().forEach(addSubview)
        addSubview(screen)
        search.placeholderString = "Chercher"
        search.font = .systemFont(ofSize: 12)
        search.sendsSearchStringImmediately = true
        addSubview(search)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    override func layout() {
        super.layout()
        let y: CGFloat = 8
        var x: CGFloat = 140
        for g in groups {
            for k in g where !k.isHidden {
                let s = k.intrinsicContentSize
                k.frame = NSRect(x: x, y: y, width: s.width, height: s.height)
                x += s.width + 4
            }
            if g.contains(where: { !$0.isHidden }) { x += 7 }
        }
        var right = bounds.width - 16
        let room = right - x
        let w = min(180, max(110, room - 226))
        search.frame = NSRect(x: right - w, y: y + 9, width: w, height: 24)
        right -= w + 12
        let wide = min(210, right - x + 8)
        screen.frame = NSRect(x: right - wide, y: y, width: max(0, wide), height: 42)
        screen.isHidden = wide < 150
    }

    override func draw(_ r: NSRect) {
        NSGradient(starting: NSColor(hex: 0x1B1A18), ending: NSColor(hex: 0x100F0E))!.draw(in: bounds, angle: 90)
        Theme.accent.withAlphaComponent(0.55).setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        let t = NSMutableAttributedString(string: "RAMURE", attributes: [.font: Theme.mono(16, bold: true), .foregroundColor: Theme.cream, .kern: 7])
        t.addAttribute(.foregroundColor, value: Theme.accent, range: NSRange(location: 3, length: 1))
        t.draw(at: NSPoint(x: 18, y: 19))
    }
}

/// Fiche de l'idée choisie : note, détail affiché sous le texte, attributs, lien.
final class NotePanel: NSView, NSTextViewDelegate, NSTextFieldDelegate, NSMenuItemValidation {
    private final class Sheet: NSTextView {
        override func drawBackground(in r: NSRect) {
            super.drawBackground(in: r)
            NSColor(hex: 0xD8CFBE).setFill()
            var y = textContainerInset.height + 17
            while y < bounds.maxY { NSRect(x: 0, y: y, width: bounds.width, height: 1).fill(); y += 19 }
        }
    }
    /// Une feuille : ce qu'elle lit dans l'idée, ce qu'elle y écrit.
    private struct Page {
        var title: String, undo: String, text = Sheet(frame: NSRect(x: 0, y: 0, width: 200, height: 60)), scroll = NSScrollView()
        var get: (Idea) -> String, set: (inout Idea, String) -> Void
    }

    let editor: Editor
    private let title = NSTextField(wrappingLabelWithString: "")
    private let link = NSTextField(), time = NSTextField()
    private var pages: [Page] = []
    private let strokes = UndoManager()
    private var target: UUID?, typing: Int?

    init(editor: Editor) {
        self.editor = editor
        super.init(frame: .zero)
        title.font = Theme.mono(12, bold: true)
        title.textColor = Theme.cream
        title.maximumNumberOfLines = 2
        title.cell?.truncatesLastVisibleLine = true
        pages = [
            Page(title: "NOTE", undo: "Écrire la note", get: { $0.note }, set: { $0.note = $1 }),
            Page(title: "DÉTAIL", undo: "Écrire le détail", get: { $0.detail }, set: { $0.detail = $1 }),
            Page(title: "ATTRIBUTS", undo: "Écrire les attributs", get: { $0.attributes.map { $0.value.isEmpty ? $0.name : "\($0.name) : \($0.value)" }.joined(separator: "\n") },
                 set: { $0.attributes = Self.attributes($1) }),
        ]
        for p in pages { style(p); addSubview(p.scroll) }
        pages[1].text.toolTip = "Affiché en petit sous l'idée"
        pages[2].text.toolTip = "Un par ligne, « nom : valeur »"
        link.placeholderString = "https://… ou adresse d'une idée"
        link.font = .systemFont(ofSize: 11.5)
        link.delegate = self
        link.cell?.usesSingleLineMode = true
        link.setAccessibilityLabel("Lien")
        time.font = Theme.mono(11.5)
        time.delegate = self
        time.cell?.usesSingleLineMode = true
        time.toolTip = "3 = trois minutes, 3:20, 90s, 1h15. Sur un parent, vaut pour toute la branche."
        time.setAccessibilityLabel("Durée")
        [title, link, time].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    static func attributes(_ s: String) -> [Attribute] {
        s.components(separatedBy: .newlines).compactMap { l in
            let l = l.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty else { return nil }
            guard let k = l.firstIndex(of: ":") else { return Attribute(name: l, value: "") }
            return Attribute(name: l[..<k].trimmingCharacters(in: .whitespaces), value: l[l.index(after: k)...].trimmingCharacters(in: .whitespaces))
        }
    }

    private func style(_ page: Page) {
        let text = page.text, scroll = page.scroll, p = NSMutableParagraphStyle()
        p.minimumLineHeight = 19; p.maximumLineHeight = 19
        text.delegate = self
        text.isRichText = false
        text.allowsUndo = true
        text.font = Theme.mono(12)
        text.textColor = NSColor(hex: 0x171512)
        text.backgroundColor = NSColor(hex: 0xFBF7EE)
        text.insertionPointColor = Theme.accent
        text.selectedTextAttributes = [.backgroundColor: Theme.accent.withAlphaComponent(0.35)]
        text.defaultParagraphStyle = p
        text.typingAttributes = [.font: Theme.mono(12), .foregroundColor: NSColor(hex: 0x171512), .paragraphStyle: p]
        text.textContainerInset = NSSize(width: 10, height: 6)
        text.isVerticallyResizable = true
        text.autoresizingMask = .width
        text.maxSize = NSSize(width: 10000, height: 1e7)
        text.textContainer?.widthTracksTextView = true
        text.setAccessibilityLabel(page.title.capitalized)
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.appearance = NSAppearance(named: .aqua)
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 4
    }

    private let small: CGFloat = 70
    private func top(_ k: Int) -> CGFloat {
        // La note prend la place libre ; le reste est ancré en bas.
        k == 0 ? 82 : bounds.height - 66 - CGFloat(pages.count - k) * (small + 28) + 22
    }

    override func layout() {
        super.layout()
        let w = bounds.width - 32
        title.frame = NSRect(x: 16, y: 34, width: w, height: 36)
        for (k, p) in pages.enumerated() {
            p.scroll.frame = NSRect(x: 16, y: top(k), width: w, height: k == 0 ? max(40, top(1) - 34 - top(0)) : small)
            p.text.minSize = NSSize(width: 0, height: p.scroll.contentSize.height)
            p.text.frame.size = NSSize(width: p.scroll.contentSize.width, height: max(p.text.frame.height, p.scroll.contentSize.height))
        }
        link.frame = NSRect(x: 16, y: bounds.height - 38, width: w - 86, height: 24)
        time.frame = NSRect(x: 16 + w - 78, y: bounds.height - 38, width: 78, height: 24)
    }

    override func draw(_ r: NSRect) {
        Theme.panel.setFill(); bounds.fill()
        NSColor(hex: 0x000000).setFill(); NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        let a: [NSAttributedString.Key: Any] = [.font: Theme.mono(9, bold: true), .foregroundColor: Theme.accent, .kern: 5]
        for (k, p) in pages.enumerated() { (p.title as NSString).draw(at: NSPoint(x: 16, y: k == 0 ? 16 : top(k) - 17), withAttributes: a) }
        ("LIEN" as NSString).draw(at: NSPoint(x: 16, y: bounds.height - 55), withAttributes: a)
        ("DURÉE" as NSString).draw(at: NSPoint(x: bounds.width - 94, y: bounds.height - 55), withAttributes: a)
    }

    func refresh() {
        guard typing == nil else { return }
        let i = editor.current
        title.stringValue = i.text.isEmpty ? "Idée" : i.text
        for p in pages where p.text.string != p.get(i) {
            p.text.string = p.get(i)
            p.text.textStorage?.setAttributes(p.text.typingAttributes, range: NSRange(location: 0, length: (p.text.string as NSString).length))
        }
        if link.currentEditor() == nil || target != i.id { link.stringValue = i.link }
        if time.currentEditor() == nil || target != i.id { time.stringValue = i.seconds.map(Clock.text) ?? "" }
        time.placeholderString = i.sound.map { Clock.text($0.seconds) } ?? "0:00"
        if target != i.id { strokes.removeAllActions(); target = i.id }
    }

    func focus() { window?.makeFirstResponder(pages[0].text) }

    func textDidChange(_ n: Notification) {
        if let k = pages.firstIndex(where: { $0.text === n.object as? NSTextView }) { typed(k) }
    }
    private func typed(_ k: Int) {
        guard let target else { return }
        let p = pages[k], s = p.text.string
        typing = k
        editor.type { $0.root.mutate(target) { p.set(&$0, s) } }
    }
    func textDidEndEditing(_ n: Notification) { commit() }
    func undoManager(for view: NSTextView) -> UndoManager? { strokes }

    // Les frappes de la note d'abord ; quand il n'y en a plus, la carte.
    private var typed: UndoManager? { pages.contains { $0.text === window?.firstResponder } ? strokes : nil }
    /// Reporte dans la carte le texte annulé ou rétabli, qu'AppKit n'annonce pas ; il peut toucher une autre feuille.
    private func follow() {
        guard let target else { return }
        for (k, p) in pages.enumerated() where editor.map.root.find(target).map(p.get) != p.text.string { typed(k) }
    }
    @objc func undo(_ sender: Any?) {
        if let t = typed { if t.canUndo { t.undo(); follow(); return }; commit(); t.removeAllActions() }
        editor.undo?.undo()
    }
    @objc func redo(_ sender: Any?) {
        if let t = typed { if t.canRedo { t.redo(); follow(); return }; commit(); t.removeAllActions() }
        editor.undo?.redo()
    }
    func validateMenuItem(_ m: NSMenuItem) -> Bool {
        switch m.action {
        case #selector(undo(_:)):
            let t = typed?.canUndo == true
            m.title = t ? "Annuler la frappe" : editor.undo?.undoMenuItemTitle ?? "Annuler"
            return t || editor.undo?.canUndo == true
        case #selector(redo(_:)):
            let t = typed?.canRedo == true
            m.title = t ? "Rétablir la frappe" : editor.undo?.redoMenuItemTitle ?? "Rétablir"
            return t || editor.undo?.canRedo == true
        default: return true
        }
    }
    func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool {
        guard s == #selector(cancelOperation(_:)) else { return false }
        window?.makeFirstResponder((window?.windowController as? MapWindow)?.canvas)
        return true
    }

    func commit() {
        guard let k = typing else { return }
        typing = nil
        editor.endTyping(pages[k].undo)
    }

    func controlTextDidEndEditing(_ n: Notification) { commitLink() }

    /// Aussi appelé avant d'enregistrer ou de fermer, quand le champ a encore le clavier.
    func commitLink() {
        guard let target else { return }
        let s = link.stringValue.trimmingCharacters(in: .whitespaces)
        editor.perform("Changer le lien") { $0.root.mutate(target) { $0.link = s } }
        let t = time.stringValue.trimmingCharacters(in: .whitespaces), v = Clock.parse(t)
        let now = editor.map.root.find(target)?.seconds
        if !t.isEmpty, t != "0", v == nil { NSSound.beep() }
        else if t != (now.map(Clock.text) ?? "") { editor.perform("Changer la durée") { $0.root.mutate(target) { $0.seconds = v } } }
        time.stringValue = editor.map.root.find(target)?.seconds.map(Clock.text) ?? ""
    }
}
