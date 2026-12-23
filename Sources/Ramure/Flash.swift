import AppKit
import Carbon.HIToolbox

extension MindMap {
    static let inbox = "À ranger"

    /// La branche où tombent les idées notées à la volée, si la carte en a déjà une.
    var inboxID: UUID? {
        root.children.first { $0.gathers.isEmpty && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).compare(Self.inbox, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }?.id
    }

    /// Range une idée notée à la volée : sous `parent`, sinon dans « À ranger », créée au besoin. Une branche repliée le reste.
    mutating func capture(_ idea: Idea, under parent: UUID? = nil) {
        let target: UUID
        if let parent, root.find(parent) != nil { target = parent }
        else if let id = inboxID { target = id }
        else { let b = Idea(Self.inbox); insert(b, in: root.id); target = b.id }
        let shut = root.find(target)?.folded == true
        insert(idea, in: target)
        if shut { root.mutate(target) { $0.folded = true } }
    }
}

/// Le raccourci qui marche partout. Carbon est la seule voie qui ne demande aucune autorisation d'accessibilité.
final class HotKey {
    struct Combo { let name: String, code: Int, mods: Int, key: String, flags: NSEvent.ModifierFlags }
    static let combos = [
        Combo(name: "⌃⌥I", code: kVK_ANSI_I, mods: controlKey | optionKey, key: "i", flags: [.control, .option]),
        Combo(name: "⌃⌥Espace", code: kVK_Space, mods: controlKey | optionKey, key: " ", flags: [.control, .option]),
        Combo(name: "⌃⌘I", code: kVK_ANSI_I, mods: controlKey | cmdKey, key: "i", flags: [.control, .command]),
    ]
    static let signature: OSType = 0x524D5552 // RMUR
    private var ref: EventHotKeyRef?, handler: EventHandlerRef?
    let fire: () -> Void

    init(_ fire: @escaping () -> Void) {
        self.fire = fire
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            guard let me, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue().fire()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    deinit { set(nil); if let handler { RemoveEventHandler(handler) } }

    /// Faux si une autre app tient déjà ce raccourci.
    @discardableResult
    func set(_ c: Combo?) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let c else { return true }
        return RegisterEventHotKey(UInt32(c.code), UInt32(c.mods), EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &ref) == noErr
    }
}

/// Saisie éclair : un boîtier qui surgit par-dessus n'importe quelle app, prend une idée, et la range dans une carte.
final class Flash: NSObject, NSTextViewDelegate, NSWindowDelegate {
    /// Où l'idée peut aller. `editor` nul : une carte neuve.
    struct Slot { weak var editor: Editor?; var parent: UUID?; var map: String, branch: String }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        /// Le panneau s'ouvre sans activer Ramure : les raccourcis de la carte ne doivent pas l'atteindre par derrière.
        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            guard e.modifierFlags.contains(.command), let t = firstResponder as? NSTextView else { return super.performKeyEquivalent(with: e) }
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "x": t.cut(nil)
            case "c": t.copy(nil)
            case "v": t.pasteAsPlainText(nil)
            case "a": t.selectAll(nil)
            case "z": if e.modifierFlags.contains(.shift) { t.undoManager?.redo() } else { t.undoManager?.undo() }
            case "q", "h": return false
            default: if e.keyCode == 36 || e.keyCode == 76 { return false }
            }
            return true
        }
    }

    private final class Case: NSView {
        var text = "", map = "", branch = "", many = false
        override var isFlipped: Bool { true }
        static let box: CGFloat = 44, foot: CGFloat = 46
        var card: CGRect { CGRect(x: 58, y: 18, width: bounds.width - 76, height: bounds.height - 18 - Self.foot) }

        override func draw(_ r: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 11, yRadius: 11)
            NSColor(hex: 0x141311).setFill(); body.fill()
            c.saveGState()
            body.addClip()
            Renderer.paper(c, bounds, .night, scale: 1)
            // L'idée attend au bout de son câble.
            let k = card
            Renderer.cable(c, from: CGPoint(x: 0, y: bounds.height - Self.foot + 6), to: CGPoint(x: k.minX - 10, y: k.midY), width: 5, color: Theme.accent, shine: NSColor(hex: 0xFFC79A), scale: 1)
            c.restoreGState()
            Theme.accent.setFill()
            NSRect(x: k.minX - 11, y: k.midY - 5, width: 11, height: 10).fill()
            let box = NSBezierPath(roundedRect: k, xRadius: 6, yRadius: 6)
            NSColor(hex: 0xEDE8DD).setFill(); box.fill()
            c.saveGState()
            box.addClip()
            // La trame est celle qu'aura la branche : elle change à chaque lettre.
            Renderer.weave(c, text, CGRect(x: k.minX, y: k.minY, width: 14, height: k.height), Theme.accent)
            c.restoreGState()
            if text.isEmpty {
                ("Une idée…" as NSString).draw(at: CGPoint(x: k.minX + 26, y: k.minY + 12), withAttributes: [.font: Theme.mono(15, bold: true), .foregroundColor: NSColor(hex: 0x171512).withAlphaComponent(0.35)])
            }
            let y = bounds.height - Self.foot + 14, cut = NSMutableParagraphStyle()
            cut.lineBreakMode = .byTruncatingTail
            let keys = (many ? "Tab : ailleurs   " : "") + "Retour : ranger   Échap : plus tard"
            let ka: [NSAttributedString.Key: Any] = [.font: Theme.mono(9.5), .foregroundColor: Theme.cream.withAlphaComponent(0.55)], kw = (keys as NSString).size(withAttributes: ka).width
            (keys as NSString).draw(at: CGPoint(x: bounds.maxX - 18 - kw, y: y + 2), withAttributes: ka)
            let place = NSMutableAttributedString(string: map, attributes: [.font: Theme.mono(11), .foregroundColor: Theme.cream.withAlphaComponent(0.8), .paragraphStyle: cut])
            place.insert(NSAttributedString(string: "→ \(branch)  ", attributes: [.font: Theme.mono(11, bold: true), .foregroundColor: Theme.accent, .paragraphStyle: cut]), at: 0)
            place.draw(with: CGRect(x: k.minX, y: y, width: max(40, bounds.maxX - 36 - kw - k.minX), height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            NSColor(hex: 0x4A453E).setStroke(); body.lineWidth = 1.5; body.stroke()
        }
    }

    let field = Field()
    private let panel: Panel, face = Case(), scroll = NSScrollView()
    private(set) var slots: [Slot] = [], at = 0
    private let editors: () -> [(Editor, String)], fresh: (MindMap) -> Void

    /// `editors` : les cartes ouvertes, la plus récente d'abord. `fresh` ouvre une carte neuve quand il n'y en a aucune.
    init(editors: @escaping () -> [(Editor, String)], fresh: @escaping (MindMap) -> Void) {
        self.editors = editors; self.fresh = fresh
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 108), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.title = "Saisie éclair"
        panel.delegate = self
        panel.contentView = face
        field.delegate = self
        field.onKey = { [weak self] in self?.key($0) ?? false }
        field.drawsBackground = false
        field.isRichText = false
        field.allowsUndo = true
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.font = Theme.mono(15, bold: true)
        field.textColor = NSColor(hex: 0x171512)
        field.insertionPointColor = Theme.accent
        field.selectedTextAttributes = [.backgroundColor: Theme.accent.withAlphaComponent(0.45)]
        field.textContainerInset = .zero
        field.textContainer?.lineFragmentPadding = 0
        field.isVerticallyResizable = true
        field.autoresizingMask = .width
        field.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        field.setAccessibilityLabel("Idée à noter")
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = field
        face.addSubview(scroll)
        fit()
    }

    var isOpen: Bool { panel.isVisible }

    /// Le même raccourci ouvre et referme.
    func toggle() { if panel.isVisible { close() } else { open() } }

    func open() {
        aim()
        let mouse = NSEvent.mouseLocation, s = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame ?? .zero
        fit()
        panel.setFrameTopLeftPoint(NSPoint(x: s.midX - panel.frame.width / 2, y: s.maxY - s.height * 0.22))
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        field.selectAll(nil)
    }

    /// Ce qui est écrit reste là jusqu'à la prochaine ouverture.
    func close() { panel.orderOut(nil) }
    func windowDidResignKey(_ n: Notification) { close() }

    /// La branche « À ranger » de la carte du dessus d'abord, puis l'idée qui y est choisie, puis les autres cartes.
    func aim() {
        func line(_ s: String) -> String { s.components(separatedBy: .newlines).joined(separator: " ") }
        slots = []
        for (n, (e, name)) in editors().enumerated() {
            slots.append(Slot(editor: e, parent: nil, map: name, branch: MindMap.inbox))
            let i = e.current
            if n == 0, i.id != e.map.root.id, i.id != e.map.inboxID, !i.text.isEmpty { slots.append(Slot(editor: e, parent: i.id, map: name, branch: "sous « \(String(line(i.text).prefix(28))) »")) }
        }
        if slots.isEmpty { slots = [Slot(editor: nil, parent: nil, map: "une carte neuve", branch: MindMap.inbox)] }
        at = 0
        show()
    }

    func next() { at = (at + 1) % max(1, slots.count); show() }

    private func show() {
        face.map = slots[at].map; face.branch = slots[at].branch; face.many = slots.count > 1
        face.needsDisplay = true
        field.setAccessibilityHelp("Ira dans \(slots[at].map), \(slots[at].branch). Retour range l'idée.")
    }

    /// Range l'idée. Rend faux s'il n'y a rien à ranger.
    @discardableResult
    func send() -> Bool {
        let t = field.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        var idea = Idea(t)
        // Une adresse seule devient un lien, comme au collage dans la carte.
        if !t.contains(where: \.isWhitespace), let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let host = u.host {
            idea.link = t
            idea.text = host + (u.path == "/" ? "" : u.path)
        }
        let s = slots[at]
        if let e = s.editor { e.perform("Noter une idée") { $0.capture(idea, under: s.parent) } }
        else {
            var m = MindMap(root: Idea("En vrac"))
            m.capture(idea)
            fresh(m)
        }
        write("")
        return true
    }

    func write(_ s: String) { field.string = s; field.undoManager?.removeAllActions(withTarget: field.textStorage as Any); fit() }

    // MARK: frappe

    func textDidChange(_ n: Notification) { fit() }

    private func key(_ e: NSEvent) -> Bool {
        let m = e.modifierFlags.intersection([.command, .option, .control, .shift])
        switch Int(e.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if !m.isDisjoint(with: [.shift, .option]) { field.insertNewlineIgnoringFieldEditor(nil) } else if send() { close() } else { NSSound.beep() }
        case kVK_Tab: next()
        case kVK_Escape: close()
        default: return false
        }
        return true
    }

    /// Le boîtier grandit avec le texte, jusqu'à huit lignes.
    private func fit() {
        face.text = field.string
        let w: CGFloat = 620 - 76 - 40
        field.textContainer?.widthTracksTextView = true
        scroll.setFrameSize(NSSize(width: w, height: max(20, scroll.frame.height)))
        field.setFrameSize(NSSize(width: w, height: field.frame.height))
        var h: CGFloat = 20
        if let m = field.layoutManager, let c = field.textContainer { m.ensureLayout(for: c); h = max(20, ceil(m.usedRect(for: c).height)) }
        h = min(h, 160)
        let f = panel.frame, tall = h + 24 + 18 + Case.foot
        if abs(f.height - tall) > 0.5 { panel.setFrame(NSRect(x: f.minX, y: f.maxY - tall, width: 620, height: tall), display: true); panel.invalidateShadow() }
        scroll.frame = NSRect(x: face.card.minX + 26, y: face.card.minY + 12, width: w, height: h)
        face.needsDisplay = true
    }
}
