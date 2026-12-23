import AppKit

/// Le conducteur : la carte se déroule idée par idée, en grand, avec le temps qui passe.
final class Conductor: NSView {
    private let editor: Editor
    /// Dossier de la carte, pour retrouver un son rangé à côté.
    var home: () -> URL? = { nil }
    var leave: () -> Void = {}
    /// Gestes du MJ, faits par la fenêtre : d lancer, v voiler, m montrer aux joueurs.
    var game: (Character) -> Void = { _ in }
    var lost: (UUID) -> Void = { _ in }
    private var top: UUID?
    private(set) var plan: Rundown
    private(set) var at = 0
    private var clock = Stopwatch(), entered = 0.0
    private var timer: Timer?, activity: NSObjectProtocol?, watch: [NSObjectProtocol] = []

    private let screen = Screen(frame: .zero), list = Running(), listScroll = NSScrollView(), stage = Stage()
    private let note = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100)), noteScroll = NSScrollView()
    private var diceKey, goKey, backKey, nextKey, playKey, zeroKey, fullKey, quitKey: KeyCap!
    private var keys: [KeyCap] { [goKey, backKey, nextKey, playKey, zeroKey, diceKey, fullKey, quitKey] }

    init(editor: Editor) {
        self.editor = editor
        plan = Rundown(editor.map.root, twoSided: editor.map.twoSided)
        super.init(frame: .zero)
        goKey = KeyCap("stopwatch", "CHRONO", "Lancer ou arrêter le chronomètre (Espace)", self, #selector(startStop))
        backKey = KeyCap("chevron.left", "AVANT", "Idée précédente (←)", self, #selector(back))
        nextKey = KeyCap("chevron.right", "SUITE", "Idée suivante (→)", self, #selector(forward))
        playKey = KeyCap("speaker.wave.2.fill", "ÉCOUTER", "Lancer ou arrêter le son (Retour)", self, #selector(play))
        zeroKey = KeyCap("arrow.counterclockwise", "À ZÉRO", "Remettre le chronomètre à zéro et revenir au début (R)", self, #selector(zero))
        diceKey = KeyCap("dice.fill", "DÉ", "Tirer au sort parmi les enfants, ou lancer le dé écrit (D)", self, #selector(roll))
        fullKey = KeyCap("arrow.up.left.and.arrow.down.right", "PLEIN ÉCRAN", "Plein écran (F)", self, #selector(full))
        quitKey = KeyCap("xmark", "CARTE", "Revenir à la carte ; le chronomètre et le son continuent (Échap)", self, #selector(quit))
        listScroll.documentView = list
        listScroll.hasVerticalScroller = true; listScroll.autohidesScrollers = true
        listScroll.backgroundColor = Theme.panel
        list.pick = { [weak self] in self?.go($0) }
        note.isEditable = false; note.isSelectable = false; note.drawsBackground = false
        note.isVerticallyResizable = true; note.autoresizingMask = .width
        note.textContainerInset = NSSize(width: 0, height: 4)
        note.textContainer?.widthTracksTextView = true
        note.textContainer?.lineFragmentPadding = 0
        note.maxSize = NSSize(width: 1e5, height: 1e7)
        noteScroll.documentView = note
        noteScroll.drawsBackground = false
        noteScroll.hasVerticalScroller = true; noteScroll.autohidesScrollers = true; noteScroll.scrollerStyle = .overlay
        stage.owner = self
        stage.addSubview(noteScroll)
        ([screen, listScroll, stage] + keys).forEach(addSubview)
        for n in [Player.changed, Waves.ready] {
            watch.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.tick() })
        }
        show()
    }
    required init?(coder: NSCoder) { fatalError() }

    func close() {
        timer?.invalidate(); timer = nil
        watch.forEach(NotificationCenter.default.removeObserver); watch = []
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self) }

    var step: Rundown.Step { plan.steps[min(at, plan.steps.count - 1)] }
    var next: Rundown.Step? { plan.steps.indices.contains(at + 1) ? plan.steps[at + 1] : nil }
    /// L'émission court toujours, même carte affichée.
    var busy: Bool { clock.running }
    var spent: Double { max(0, clock.read() - entered) }

    // MARK: conduite

    /// Ouvre sur l'idée choisie, sauf si l'émission a déjà commencé : on la reprend où elle en était.
    func open(branch: UUID?, from id: UUID) {
        let fresh = !clock.running && clock.read() == 0
        if fresh { top = branch }
        reload()
        if fresh, let k = plan.steps.firstIndex(where: { $0.idea.id == id }) { at = k }
        show()
    }

    /// La carte a changé : on garde l'idée en cours.
    func reload() {
        let id = step.idea.id, m = editor.map
        let root = top.flatMap { m.root.find($0) }
        plan = Rundown(root ?? m.root, twoSided: root == nil && m.twoSided)
        at = plan.steps.firstIndex { $0.idea.id == id } ?? min(at, plan.steps.count - 1)
        show()
    }

    func go(_ k: Int) {
        guard plan.steps.indices.contains(k), k != at else { return }
        at = k
        entered = clock.read()
        show()
    }
    @objc func forward() { go(at + 1) }
    @objc func back() { go(at - 1) }

    @objc func startStop() {
        clock.toggle()
        if clock.running {
            timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer!, forMode: .common)
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Conducteur à l'antenne")
        } else {
            timer?.invalidate(); timer = nil
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
        }
        tick()
    }

    @objc func zero() {
        if clock.running { startStop() }
        clock = Stopwatch(); entered = 0; at = 0
        show()
    }

    /// Le son de l'idée ; s'il n'y en a pas, arrête celui qui joue encore.
    @objc func play() { listen(at: nil) }
    fileprivate func listen(at f: Double?) {
        let i = step.idea
        if i.sound == nil { if Player.shared.idea == nil { NSSound.beep() } else { Player.shared.stop() } }
        else if !Player.shared.toggle(i, home: home(), at: f) { lost(i.id) }
        tick()
    }
    @objc private func roll() { game("d") }
    func go(to id: UUID) { if let k = plan.steps.firstIndex(where: { $0.idea.id == id }) { go(k) } }
    @objc private func full() { window?.toggleFullScreen(nil) }
    @objc private func quit() { leave() }

    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { super.keyDown(with: e); return }
        switch e.keyCode {
        case 124, 125, 121: forward()
        case 123, 126, 116: back()
        case 49: if !e.isARepeat { startStop() }
        case 36, 76: if !e.isARepeat { play() }
        case 115: go(0)
        case 119: go(plan.steps.count - 1)
        case 53: leave()
        default:
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "r": if !e.isARepeat { zero() }
            case let k? where ["d", "p", "v", "m", "n"].contains(k): if !e.isARepeat { game(Character(k)) }
            case "f": if !e.isARepeat { full() }
            default: break
            }
        }
    }

    // MARK: affichage

    private func tick() {
        let e = clock.read(), late = plan.late(at, e), timed = plan.total > 0
        let end = DateFormatter()
        end.dateFormat = "HH:mm"
        screen.cells = [("ÉCOULÉ", Clock.text(e)), ("RESTE", timed ? Clock.text(plan.total - e) : "–"),
                        abs(late) < 5 ? ("RYTHME", timed ? "OK" : "–") : (late > 0 ? "RETARD" : "AVANCE", Clock.text(abs(late))),
                        ("FIN PRÉVUE", timed ? end.string(from: Date().addingTimeInterval(plan.left(at, e))) : "–")]
        goKey.lit = clock.running
        playKey.lit = Player.shared.playing
        playKey.isEnabled = step.idea.sound != nil || Player.shared.idea != nil
        stage.needsDisplay = true
    }

    private func show() {
        backKey.isEnabled = at > 0; nextKey.isEnabled = next != nil
        list.steps = plan.steps; list.at = at
        let t = step.idea.note
        if note.string != t { note.string = t; note.scroll(.zero) }
        stage.setAccessibilityLabel(step.idea.text)
        stage.setAccessibilityValue([step.idea.detail, t].filter { !$0.isEmpty }.joined(separator: "\n"))
        needsLayout = true
        tick()
        layoutSubtreeIfNeeded()
        list.reveal()
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 16
        for (n, k) in keys.enumerated() {
            let s = k.intrinsicContentSize
            if n == 1 || n == 3 || n == 5 || n == 6 { x += 10 }
            k.frame = NSRect(x: x, y: 8, width: s.width, height: s.height)
            x += s.width + 4
        }
        screen.frame = NSRect(x: max(x + 10, bounds.width - 16 - 400), y: 8, width: min(400, bounds.width - 26 - x), height: 42)
        let side = min(320, bounds.width * 0.28)
        listScroll.frame = NSRect(x: 0, y: 60, width: side, height: bounds.height - 60)
        list.frame = NSRect(x: 0, y: 0, width: side, height: max(listScroll.contentSize.height, CGFloat(plan.steps.count) * Running.row + 16))
        stage.frame = NSRect(x: side, y: 60, width: bounds.width - side, height: bounds.height - 60)
        let p = stage.plates
        noteScroll.frame = p.note
        noteScroll.isHidden = step.idea.note.isEmpty || p.note.height < 24
        let s = NSMutableParagraphStyle()
        s.lineSpacing = 6 * stage.zoom
        note.frame.size.width = noteScroll.contentSize.width
        note.minSize = NSSize(width: 0, height: noteScroll.contentSize.height)
        note.textStorage?.setAttributes([.font: Theme.mono((18 * stage.zoom).rounded()), .foregroundColor: Theme.cream, .paragraphStyle: s], range: NSRange(location: 0, length: (note.string as NSString).length))
        note.sizeToFit()
    }

    override func draw(_ r: NSRect) {
        Theme.panel.setFill(); bounds.fill()
        Theme.accent.withAlphaComponent(0.6).setFill(); NSRect(x: 0, y: 59, width: bounds.width, height: 1).fill()
    }

    // MARK: l'ordre de passage

    private final class Running: NSView {
        static let row: CGFloat = 30
        var steps: [Rundown.Step] = [] { didSet { needsDisplay = true } }
        var at = 0 { didSet { needsDisplay = true } }
        var pick: (Int) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

        private func rect(_ k: Int) -> NSRect { NSRect(x: 8, y: 8 + CGFloat(k) * Self.row, width: bounds.width - 16, height: Self.row - 3) }
        func reveal() { scrollToVisible(rect(at).insetBy(dx: 0, dy: -Self.row * 3)) }

        override func draw(_ dirty: NSRect) {
            Theme.panel.setFill(); dirty.fill()
            let timed = steps.contains { $0.budget > 0 }
            for (k, s) in steps.enumerated() where rect(k).intersects(dirty) {
                let r = rect(k), on = k == at, ink = on ? NSColor(hex: 0x171512) : Theme.cream.withAlphaComponent(k < at ? 0.38 : 0.92)
                if on { Theme.accent.setFill(); NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill() }
                let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
                let small: [NSAttributedString.Key: Any] = [.font: Theme.mono(9.5), .foregroundColor: ink.withAlphaComponent(on ? 0.8 : ink.alphaComponent * 0.65)]
                var x = r.minX + 6
                if timed { (Clock.text(s.start) as NSString).draw(at: NSPoint(x: x, y: r.minY + 8), withAttributes: small); x += 48 }
                x += CGFloat(min(s.depth, 5)) * 9
                let time = s.budget > 0 ? Clock.text(s.budget) : "", w = (time as NSString).size(withAttributes: small).width
                (time as NSString).draw(at: NSPoint(x: r.maxX - w - 6, y: r.minY + 8), withAttributes: small)
                let t = (s.veiled ? "▨ " : "") + (s.idea.sound == nil ? "" : "♪ ") + name(s.idea)
                (t as NSString).draw(in: NSRect(x: x, y: r.minY + 6, width: max(0, r.maxX - w - 14 - x), height: 16),
                                     withAttributes: [.font: Theme.mono(11, bold: s.depth < 2), .foregroundColor: ink, .paragraphStyle: p])
            }
        }
        override func mouseUp(with e: NSEvent) {
            let p = convert(e.locationInWindow, from: nil)
            if let k = steps.indices.first(where: { rect($0).contains(p) }) { pick(k) }
        }

        private final class Row: NSAccessibilityElement {
            var press: () -> Void = {}
            override func accessibilityPerformPress() -> Bool { DispatchQueue.main.async(execute: press); return true }
        }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .list }
        override func accessibilityLabel() -> String? { "Ordre de passage" }
        override func accessibilityChildren() -> [Any]? {
            steps.indices.map { k in
                let e = Row()
                e.setAccessibilityRole(.button); e.setAccessibilityParent(self)
                e.setAccessibilityLabel(name(steps[k].idea)); e.setAccessibilitySelected(k == at)
                e.setAccessibilityFrame(window?.convertToScreen(convert(rect(k), to: nil)) ?? .zero)
                e.press = { [weak self] in self?.pick(k) }
                return e
            }
        }
    }

    fileprivate static func title(_ i: Idea) -> String { i.text.isEmpty ? (i.picture == nil ? "Idée" : "Image") : i.text }

    // MARK: la scène

    fileprivate final class Stage: NSView {
        unowned var owner: Conductor!
        override var isFlipped: Bool { true }
        override init(frame: NSRect) {
            super.init(frame: frame)
            setAccessibilityElement(true); setAccessibilityRole(.staticText)
        }
        required init?(coder: NSCoder) { fatalError() }

        var zoom: CGFloat { min(2.2, max(0.75, min(bounds.width / 900, bounds.height / 700))) }
        struct Plates { var path = NSRect.zero, title = NSRect.zero, size: CGFloat = 0, detail = NSRect.zero, wave = NSRect.zero, picture = NSRect.zero, note = NSRect.zero, foot = NSRect.zero }

        private func height(_ s: String, _ a: [NSAttributedString.Key: Any], _ w: CGFloat) -> CGFloat {
            ceil((s as NSString).boundingRect(with: NSSize(width: w, height: 1e5), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: a).height)
        }
        private func small(_ i: Idea) -> String { ([i.detail] + i.attributes.map { "\($0.name) : \($0.value)" }).filter { !$0.isEmpty }.joined(separator: "\n") }
        private func smallType() -> [NSAttributedString.Key: Any] { [.font: Theme.mono((16 * zoom).rounded()), .foregroundColor: Theme.cream.withAlphaComponent(0.7)] }

        var plates: Plates {
            var p = Plates()
            let z = zoom, i = owner.step.idea, left = 60 * z, gap = 18 * z
            p.foot = NSRect(x: left, y: bounds.height - 92 * z, width: max(50, bounds.width - left - 36 * z), height: 76 * z)
            var w = p.foot.width, y = 34 * z
            let floor = p.foot.minY - gap
            if let pic = i.picture, pic.width > 0 {
                // Sans texte, l'image prend toute la scène ; sinon la moitié droite.
                let alone = i.text.isEmpty && i.note.isEmpty
                let room = alone ? NSRect(x: left, y: y + 26 * z, width: w, height: floor - y - 26 * z) : NSRect(x: left + w * 0.58, y: y + 26 * z, width: w * 0.42, height: floor - y - 26 * z)
                let k = max(0, min(room.width / pic.width, room.height / pic.height))
                p.picture = NSRect(x: alone ? room.midX - pic.width * k / 2 : room.maxX - pic.width * k, y: alone ? room.midY - pic.height * k / 2 : room.minY, width: pic.width * k, height: pic.height * k)
                if !alone { w = w * 0.58 - gap }
            }
            p.path = NSRect(x: left, y: y, width: p.foot.width, height: 20 * z); y += 26 * z
            if !(i.text.isEmpty && i.picture != nil) {
                // Le plus grand corps qui tienne, sans couper un mot.
                let limit = (floor - y) * (i.note.isEmpty ? 0.62 : 0.36), t = Conductor.title(i)
                let word = t.split(whereSeparator: \.isWhitespace).map(\.count).max() ?? 1
                p.size = min(54 * z, max(16, w / (CGFloat(word) * 0.61)))
                while p.size > 16, height(t, [.font: Theme.mono(p.size, bold: true)], w) > limit { p.size -= 2 }
                p.title = NSRect(x: left, y: y, width: w, height: min(height(t, [.font: Theme.mono(p.size, bold: true)], w), max(0, floor - y))); y = p.title.maxY + gap * 0.7
            }
            let s = small(i)
            if !s.isEmpty { p.detail = NSRect(x: left, y: y, width: w, height: min(height(s, smallType(), w), max(0, floor - y))); y = p.detail.maxY + gap }
            if i.sound != nil { p.wave = NSRect(x: left, y: y, width: w, height: 56 * z); y = p.wave.maxY + 26 * z }
            p.note = NSRect(x: left, y: y, width: w, height: max(0, floor - y))
            return p
        }

        override func draw(_ r: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            let p = plates, z = zoom, s = owner.step, i = s.idea
            Renderer.paper(c, bounds, .night, scale: 1)
            // La trame de la section, comme sur son boîtier.
            Renderer.weave(c, s.path.count > 1 ? s.path[1] : i.text, NSRect(x: 0, y: 0, width: 24 * z, height: bounds.height), i.look.edge.flatMap { NSColor(css: $0) } ?? Theme.accent, cell: (4 * z).rounded())

            let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingHead
            ((s.veiled ? "▨ VOILÉ  " : "") + s.path.joined(separator: " › ") as NSString).draw(in: p.path, withAttributes: [.font: Theme.mono(12 * z, bold: true), .foregroundColor: Theme.accent, .paragraphStyle: cut])
            if let pic = i.picture, let img = Pictures.image(pic.id, owner.editor.map.images) {
                img.draw(in: p.picture, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            }
            let o: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
            if p.size > 0 { (Conductor.title(i) as NSString).draw(with: p.title, options: o, attributes: [.font: Theme.mono(p.size, bold: true), .foregroundColor: Theme.cream]) }
            (small(i) as NSString).draw(with: p.detail, options: o, attributes: smallType())
            let tiny: [NSAttributedString.Key: Any] = [.font: Theme.mono(11 * z), .foregroundColor: Theme.cream.withAlphaComponent(0.6)]
            if let sound = i.sound {
                let on = Player.shared.idea == i.id, there = Sounds.find(sound, home: owner.home()) != nil
                Player.draw(c, p.wave, wave: Waves.get(sound, home: owner.home()), on: on && Player.shared.playing, progress: on ? Player.shared.progress : 0, ink: Theme.cream)
                let t = !there ? "\(sound.name) — fichier introuvable" : on ? "\(sound.name)   \(Clock.text(Player.shared.position)) / \(Clock.text(sound.seconds))" : "\(sound.name)   \(Clock.text(sound.seconds))"
                (t as NSString).draw(at: NSPoint(x: Player.track(p.wave).minX, y: p.wave.maxY + 4 * z), withAttributes: tiny)
            }

            // Pied : le temps de cette idée, puis la suite.
            let f = p.foot, allot = s.end - s.start, spent = owner.spent, over = allot > 0 && spent > allot
            let red = NSColor(hex: 0xE5533D)
            let bar = NSRect(x: f.minX, y: f.minY, width: f.width, height: 8 * z)
            NSColor(hex: 0x2A2622).setFill(); bar.fill()
            if allot > 0 {
                (over ? red : Theme.accent).setFill()
                NSRect(x: bar.minX, y: bar.minY, width: bar.width * min(1, spent / allot), height: bar.height).fill()
            }
            let y = bar.maxY + 10 * z
            let own = "CETTE IDÉE  " + Clock.text(spent) + (allot > 0 ? " / " + Clock.text(allot) : "")
            (own as NSString).draw(at: NSPoint(x: f.minX, y: y), withAttributes: [.font: Theme.mono(14 * z, bold: true), .foregroundColor: over ? red : Theme.accent])
            // Un son lancé plus tôt continue : on le rappelle.
            if let id = Player.shared.idea, id != i.id {
                let t = "♪ \(Player.shared.name)  −\(Clock.text(max(0, Player.shared.length - Player.shared.position)))" as NSString, w = t.size(withAttributes: tiny).width
                t.draw(at: NSPoint(x: max(f.midX, f.maxX - w), y: y + 2 * z), withAttributes: tiny)
            }
            let tail = NSMutableParagraphStyle(); tail.lineBreakMode = .byTruncatingTail
            let n = owner.next.map { "ENSUITE  " + name($0.idea) + ($0.budget > 0 ? "  (\(Clock.text($0.budget)))" : "") } ?? "FIN DE LA CARTE"
            (n as NSString).draw(in: NSRect(x: f.minX, y: y + 24 * z, width: f.width, height: 22 * z), withAttributes: [.font: Theme.mono(14 * z), .foregroundColor: Theme.cream.withAlphaComponent(0.75), .paragraphStyle: tail])
        }

        override func mouseDown(with e: NSEvent) {
            window?.makeFirstResponder(owner)
            let p = convert(e.locationInWindow, from: nil), w = plates.wave
            guard owner.step.idea.sound != nil, w.contains(p) else { return }
            let t = Player.track(w)
            owner.listen(at: p.x < t.minX ? nil : Double((p.x - t.minX) / t.width))
        }
    }
}

/// Une idée sur une seule ligne.
private func name(_ i: Idea) -> String { Conductor.title(i).components(separatedBy: .newlines).joined(separator: " ") }
