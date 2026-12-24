import AppKit

/// Champ de saisie posé sur l'idée qu'on écrit.
final class Field: NSTextView {
    var onKey: (NSEvent) -> Bool = { _ in false }
    override func keyDown(with e: NSEvent) {
        // Pendant la composition d'un accent, Retour et Échap reviennent à la méthode de saisie.
        if hasMarkedText() || !onKey(e) { super.keyDown(with: e) }
    }
}

final class Canvas: NSView, NSMenuItemValidation, NSTextViewDelegate {
    let editor: Editor
    /// Vue des joueurs : rien n'est choisi ni survolé, et la carte peut remplir un grand écran.
    var display = false
    var night = false { didSet { needsDisplay = true; styleField() } }
    var zoomed: () -> Void = {}
    /// Écrire met fin à la recherche : une idée neuve ne doit pas naître estompée.
    var writing: () -> Void = {}
    var contextMenu: () -> NSMenu? = { nil }
    private(set) var layout = Layout()
    private var shown: [UUID: CGRect] = [:], fades: [UUID: CGFloat] = [:]
    private(set) var scale: CGFloat = 1
    /// Point de la carte au milieu de la vue.
    private var eye = CGPoint.zero
    private var goal: (eye: CGPoint, scale: CGFloat)?
    private var timer: Timer?, last = CACurrentMediaTime()
    private var needsFit = true
    private var hovered: UUID?
    var hits: Set<UUID>? { didSet { needsDisplay = true } }
    /// Quand il est là, seules ces idées et leurs parents restent à l'écran.
    var filter: Set<UUID>? { didSet { if filter != oldValue { reload(); fit() } } }
    /// Branche isolée : elle occupe toute la vue.
    private(set) var focus: UUID?
    var arrow: UUID? { didSet { if arrow != oldValue { needsDisplay = true } } }
    /// En attente du bout d'une flèche.
    private(set) var linking: UUID?
    var editArrow: (UUID) -> Void = { _ in }
    var arrowMenu: () -> NSMenu? = { nil }
    /// Dossier de la carte, et quoi faire d'un son introuvable.
    var home: () -> URL? = { nil }
    var lost: (UUID) -> Void = { _ in }
    /// Clic sur le voyant du canon.
    var openCard: (UUID) -> Void = { _ in }
    /// Mode patch : ce qu'on tire est un câble. `signal` vide : deviné d'après les prises.
    var patching = false { didSet { needsDisplay = true } }
    var signal: Signal? { didSet { needsDisplay = true } }
    /// Pose libre : glisser une idée la laisse où on la lâche, au lieu de la ranger.
    var loose = false
    private var grab = CGPoint.zero, floating = false
    private var plugging: (id: UUID, jack: Jack)?
    /// Court message en haut de la carte.
    private var notice: String? { didSet { needsDisplay = true } }
    private var noticeTimer: Timer?
    private var pointer = CGPoint.zero, lasso: CGRect?

    private var field: Field?, editingID: UUID?, isNew = false
    private let fieldUndo = UndoManager()

    private enum Press { case none, pan(CGPoint), node(UUID, CGPoint), drag(UUID), map, link(UUID, CGPoint), lasso(CGPoint), grip(UUID, CGFloat, Picture), jack(UUID, Jack, CGPoint) }
    private var press = Press.none
    private var dragPoint = CGPoint.zero, drop: Layout.Drop?, lifted: Set<UUID> = []

    init(editor: Editor) {
        self.editor = editor
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Carte")
        for n in [Player.changed, Waves.ready, Vault.ready] { NotificationCenter.default.addObserver(self, selector: #selector(heard), name: n, object: nil) }
        registerForDraggedTypes([.fileURL, .URL, .png, .tiff, .string])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    private var palette: Palette { night ? .night : .day }

    // MARK: repères

    func toView(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - eye.x) * scale + bounds.midX, y: (p.y - eye.y) * scale + bounds.midY) }
    func toView(_ r: CGRect) -> CGRect { CGRect(origin: toView(r.origin), size: CGSize(width: r.width * scale, height: r.height * scale)) }
    func toMap(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - bounds.midX) / scale + eye.x, y: (p.y - bounds.midY) / scale + eye.y) }
    private var visibleMap: CGRect {
        CGRect(origin: toMap(.zero), size: CGSize(width: bounds.width / scale, height: bounds.height / scale))
    }
    private func frame(_ n: Placed) -> CGRect { shown[n.id] ?? n.frame }

    // MARK: mise à jour

    func reload() {
        if let f = focus, editor.map.root.find(f) == nil || editor.map.root.find(f)?.find(editor.selection) == nil { focus = nil }
        layout = Layout(shownMap(), size: Renderer.size)
        if let a = arrow, !editor.map.arrows.contains(where: { $0.id == a }) { arrow = nil }
        for n in layout.nodes where shown[n.id] == nil {
            // Une idée neuve pousse depuis le bout de son parent ; un résumé, depuis son accolade.
            if layout.braces[n.id] != nil, !needsFit { shown[n.id] = n.frame.offsetBy(dx: -n.side * 20, dy: 0); fades[n.id] = 0; continue }
            if let pid = n.parent, let p = layout[pid], let pf = shown[pid], !needsFit {
                var q = p
                q.side = n.side
                let o = q.out(pf)
                shown[n.id] = CGRect(x: n.side > 0 ? o.x : o.x - n.frame.width, y: o.y - n.frame.height / 2, width: n.frame.width, height: n.frame.height)
                fades[n.id] = 0
            } else { shown[n.id] = n.frame }
        }
        for id in shown.keys where layout[id] == nil { shown[id] = nil; fades[id] = nil }
        if needsFit, bounds.width > 50 { needsFit = false; fit(animated: false) }
        animate()
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    private var twoSided: Bool { focus == nil && editor.map.twoSided }

    /// La part de la carte à montrer : tout, une branche isolée, ou ce que garde le filtre.
    func shownMap() -> MindMap {
        var m = editor.map
        if let f = focus, let sub = m.root.find(f) { m.root = sub; m.root.folded = false; m.twoSided = false }
        if let keep = filter { m.root = m.root.filtered(keep) ?? { var r = m.root; r.children = []; return r }() }
        return m
    }

    func isolate(_ id: UUID?) {
        editor.finishTyping()
        if let id, editor.map.root.find(id)?.find(editor.selection) == nil { editor.select(id) }
        focus = id == editor.map.root.id ? nil : id
        needsFit = true
        reload()
    }

    func selectionChanged() { follow(); needsDisplay = true; NSAccessibility.post(element: self, notification: .selectedChildrenChanged) }

    override func setFrameSize(_ s: NSSize) {
        let whole = visibleMap.contains(layout.bounds)
        super.setFrameSize(s)
        if needsFit, s.width > 50, !layout.nodes.isEmpty { needsFit = false; fit(animated: false) }
        // Si on voyait toute la carte, on la voit toujours.
        else if whole, field == nil, s.width > 50, !visibleMap.contains(layout.bounds) { fit(animated: false) }
        placeField()
        needsDisplay = true
    }

    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func animate() {
        needsDisplay = true
        if still { step(1000); return }
        guard timer == nil else { return }
        last = CACurrentMediaTime()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let now = CACurrentMediaTime()
            if !self.step(now - self.last) { t.invalidate(); self.timer = nil }
            self.last = now
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Avance d'un pas vers la disposition voulue. Faux quand tout est en place.
    @discardableResult
    func step(_ dt: Double) -> Bool {
        let k = CGFloat(1 - exp(-min(dt, 1000) * 15))
        var moving = false
        func near(_ a: CGFloat, _ b: CGFloat, _ e: CGFloat) -> CGFloat {
            if abs(a - b) < e { return b }
            moving = true
            return a + (b - a) * k
        }
        for n in layout.nodes {
            guard var f = shown[n.id] else { continue }
            f.origin.x = near(f.minX, n.frame.minX, 0.2)
            f.origin.y = near(f.minY, n.frame.minY, 0.2)
            // La taille suit tout de suite : le texte doit toujours tenir dedans.
            if n.side < 0, f.width != n.frame.width { f.origin.x += f.width - n.frame.width }
            f.size = n.frame.size
            shown[n.id] = f
            if let a = fades[n.id] { let v = near(a, 1, 0.02); fades[n.id] = v >= 1 ? nil : v }
        }
        if let g = goal {
            eye = CGPoint(x: near(eye.x, g.eye.x, 0.3), y: near(eye.y, g.eye.y, 0.3))
            scale = near(scale, g.scale, 0.002)
            zoomed()
            if eye == g.eye, scale == g.scale { goal = nil }
        }
        placeField()
        needsDisplay = true
        return moving
    }

    // MARK: point de vue

    private func look(_ p: CGPoint, _ s: CGFloat, animated: Bool = true) {
        if animated { goal = (p, s); animate() } else { goal = nil; eye = p; scale = s; zoomed(); placeField(); needsDisplay = true }
    }

    func fit(animated: Bool = true) {
        let b = layout.bounds.insetBy(dx: -50, dy: -45)
        let s = min(display ? 3 : 1.15, max(0.08, min(bounds.width / b.width, bounds.height / b.height)))
        look(CGPoint(x: b.midX, y: b.midY), s, animated: animated)
    }

    func zoom(by k: CGFloat, around p: CGPoint? = nil, animated: Bool = false) {
        let p = p ?? CGPoint(x: bounds.midX, y: bounds.midY), m = toMap(p), s = min(4, max(0.08, scale * k))
        look(CGPoint(x: m.x - (p.x - bounds.midX) / s, y: m.y - (p.y - bounds.midY) / s), s, animated: animated)
    }

    /// Garde l'idée choisie à l'écran, sans bouger si elle y est déjà.
    private func follow() {
        guard !display, let n = layout[editor.selection], bounds.width > 50 else { return }
        let s = goal?.scale ?? scale, e = goal?.eye ?? eye
        let half = CGSize(width: bounds.width / 2 / s - 50 / s, height: bounds.height / 2 / s - 40 / s)
        var t = e
        let f = n.frame
        if f.maxX > e.x + half.width { t.x = f.maxX - half.width }
        if f.minX < t.x - half.width { t.x = f.minX + half.width }
        if f.maxY > e.y + half.height { t.y = f.maxY - half.height }
        if f.minY < t.y - half.height { t.y = f.minY + half.height }
        if t != e { look(t, s) }
    }

    override func magnify(with e: NSEvent) { zoom(by: 1 + e.magnification, around: convert(e.locationInWindow, from: nil)) }
    override func smartMagnify(with e: NSEvent) { fit() }
    override func scrollWheel(with e: NSEvent) {
        if e.modifierFlags.contains(.command) {
            zoom(by: exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.08)), around: convert(e.locationInWindow, from: nil))
        } else {
            let k = (e.hasPreciseScrollingDeltas ? 1 : 12) / scale
            look(CGPoint(x: eye.x - e.scrollingDeltaX * k, y: eye.y - e.scrollingDeltaY * k), scale, animated: false)
        }
    }

    // MARK: dessin

    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        c.translateBy(x: bounds.midX, y: bounds.midY)
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: -eye.x, y: -eye.y)
        let area = visibleMap
        Renderer.paper(c, area, palette, scale: scale)
        var r = Renderer(layout: layout)
        r.palette = palette; r.frames = shown; r.fades = fades; r.selected = editor.selection
        r.hovered = hovered; r.editing = editingID; r.hits = hits; r.scale = scale; r.clip = area
        r.lifted = lifted
        r.home = home(); r.playing = Player.shared.idea; r.paused = !Player.shared.playing; r.progress = Player.shared.progress
        r.images = editor.map.images; r.arrows = editor.map.arrows; r.arrow = arrow
        r.chosen = Set(editor.chosen)
        r.patching = patching && !display
        if display { r.selected = nil; r.hovered = nil; r.chosen = [] }
        r.draw(c)
        if let id = linking, let n = layout[id] {
            let end = node(at: pointer).flatMap { $0.id == id ? nil : frame($0) } ?? CGRect(origin: pointer, size: .zero).insetBy(dx: 5, dy: 5)
            Renderer.stroke(Renderer.curve(frame(n), end), c, color: Theme.accent, width: 2.2, both: false, dashed: false)
        }
        if let p = plugging, let n = layout[p.id], let a = Renderer.hole(p.jack, n, frame(n)) {
            let t = target(pointer), b = t.flatMap { t in t.jack.flatMap { Renderer.hole($0, t.node, frame(t.node)) } } ?? pointer
            Renderer.patch(Renderer.hang(a, b), c, color: NSColor(css: (signal ?? Signal.guess(p.jack.name, t?.jack?.name)).css)!, on: false, scale: scale)
        }
        if let l = lasso {
            c.setFillColor(Theme.accent.withAlphaComponent(0.12).cgColor); c.fill(l)
            c.setStrokeColor(Theme.accent.cgColor); c.setLineWidth(1.5 / scale); c.stroke(l)
        }
        if case .drag(let id) = press { drawDrag(c, id) }
        c.restoreGState()
        drawOverview(c)
        drawPicker(c)
        drawPill(c)
    }

    /// Bandeau en haut : ce qui est en cours, et comment en sortir.
    private var pill: (text: String, box: CGRect)? {
        let t: String
        if let notice { t = notice }
        else if linking != nil { t = "Clique l'idée à relier — Échap abandonne" }
        else if let f = focus { t = "◂ Toute la carte   ·   " + (editor.map.root.find(f)?.text.components(separatedBy: .newlines)[0].prefix(40) ?? "") }
        else { return nil }
        let w = (t as NSString).size(withAttributes: [.font: Theme.mono(11, bold: true)]).width + 28
        return (t, CGRect(x: bounds.midX - w / 2, y: patching ? 58 : 12, width: w, height: 28))
    }

    private func say(_ s: String) {
        guard !s.isEmpty else { return }
        NSSound.beep()
        notice = s
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        noticeTimer?.invalidate()
        noticeTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in self?.notice = nil }
    }

    // MARK: patch

    /// Le râtelier : la couleur du prochain câble.
    private var picker: [(signal: Signal?, box: CGRect)] {
        guard patching, !display else { return [] }
        let w: CGFloat = 62, all: [Signal?] = [nil] + Signal.allCases, x = bounds.midX - w * CGFloat(all.count) / 2
        return all.enumerated().map { ($1, CGRect(x: x + CGFloat($0) * w, y: 10, width: w, height: 40)) }
    }

    private func drawPicker(_ c: CGContext) {
        let list = picker
        guard let f = list.first, let l = list.last else { return }
        let box = f.box.union(l.box).insetBy(dx: -8, dy: 0), p = CGPath(roundedRect: box, cornerWidth: 6, cornerHeight: 6, transform: nil)
        c.addPath(p); c.setFillColor(NSColor(hex: 0x141311, 0.95).cgColor); c.fillPath()
        c.addPath(p); c.setStrokeColor(NSColor(hex: 0x484848).cgColor); c.setLineWidth(1); c.strokePath()
        for (s, b) in list {
            let on = s == signal, h = CGPoint(x: b.midX, y: b.minY + 14)
            func disc(_ r: CGFloat, _ col: NSColor) { c.setFillColor(col.cgColor); c.fillEllipse(in: CGRect(x: h.x - r, y: h.y - r, width: r * 2, height: r * 2)) }
            if on { disc(10, Theme.cream) }
            if let s { disc(7.5, NSColor(css: s.css)!) }
            else {
                for (k, s) in Signal.allCases.enumerated() {
                    c.move(to: h); c.addArc(center: h, radius: 7.5, startAngle: CGFloat(k) * .pi / 2, endAngle: CGFloat(k + 1) * .pi / 2, clockwise: false)
                    c.closePath(); c.setFillColor(NSColor(css: s.css)!.cgColor); c.fillPath()
                }
            }
            disc(3, NSColor(hex: 0x0E0E0D))
            let t = (s?.label ?? "AUTO") as NSString, a: [NSAttributedString.Key: Any] = [.font: Theme.mono(9, bold: true), .foregroundColor: on ? Theme.cream : Theme.cream.withAlphaComponent(0.6)]
            t.draw(at: CGPoint(x: b.midX - t.size(withAttributes: a).width / 2, y: b.minY + 26), withAttributes: a)
        }
    }

    private func target(_ m: CGPoint) -> (node: Placed, jack: Jack?)? { node(at: m).map { ($0, Renderer.jack(at: m, $0, frame($0))) } }

    /// Branche un câble, ou dit pourquoi il ne se branche pas.
    @discardableResult
    func plug(_ a: UUID, _ ja: Jack?, _ b: UUID, _ jb: Jack?) -> Bool {
        switch Patch.cable(editor.map, a, ja, b, jb, signal) {
        case .success(let c):
            editor.perform("Brancher") { $0.arrows.append(c) }
            arrow = c.id
            return true
        case .failure(let no): say(no.text); return false
        }
    }

    private func drawPill(_ c: CGContext) {
        guard let (t, box) = pill else { return }
        c.addPath(CGPath(roundedRect: box, cornerWidth: 14, cornerHeight: 14, transform: nil)); c.setFillColor(Theme.accent.cgColor); c.fillPath()
        (t as NSString).draw(at: CGPoint(x: box.minX + 14, y: box.minY + 7), withAttributes: [.font: Theme.mono(11, bold: true), .foregroundColor: NSColor(hex: 0x171512)])
    }

    /// Où retombe une idée qu'on pose à la main : elle garde l'écart entre la souris et son bord.
    private func landing(_ id: UUID) -> (CGRect, Spot)? {
        guard let n = layout[id], let p = n.parent.flatMap({ layout[$0] }) else { return nil }
        let f = n.frame.offsetBy(dx: dragPoint.x - grab.x, dy: dragPoint.y - grab.y)
        return (f, Spot(f, from: p.frame))
    }

    private func drawFloating(_ c: CGContext) {
        var r = Renderer(layout: layout)
        r.frames = shown
        let hooks = r.hooks()
        for i in editor.map.tops(Set(editor.chosen)) {
            guard var n = layout[i.id], let p = n.parent.flatMap({ layout[$0] }), let (f, s) = landing(i.id) else { continue }
            n.side = s.left ? -1 : 1; n.idea.spot = s
            var (a, b, up) = Renderer.ends(p, frame(p), n, f)
            if let h = hooks[i.id] { (a, b, up) = (h.tip, n.into(f), false) }
            Renderer.cable(c, from: a, to: b, width: 4, color: Theme.accent, shine: NSColor(hex: 0xFFC79A), scale: scale, upright: up)
            c.addPath(CGPath(roundedRect: f, cornerWidth: 6, cornerHeight: 6, transform: nil))
            c.setFillColor(Theme.accent.cgColor); c.fillPath()
            (n.idea.text as NSString).draw(with: Renderer.textRect(n, f).insetBy(dx: -1, dy: -2), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                           attributes: Renderer.attributes(n.idea, n.depth, color: NSColor(hex: 0x171512)))
        }
    }

    private func drawDrag(_ c: CGContext, _ id: UUID) {
        if floating { drawFloating(c); return }
        guard let n = layout[id] else { return }
        var ghost = n
        ghost.depth = min(max(n.depth, 1), 2)
        let s = Renderer.size(n.idea, ghost.depth)
        if let drop { ghost.side = CGFloat(drop.side) }
        let f = CGRect(x: ghost.side > 0 ? dragPoint.x : dragPoint.x - s.width, y: dragPoint.y - s.height / 2, width: s.width, height: s.height)
        if let drop, var p = layout[drop.parent] {
            p.side = CGFloat(drop.side)
            Renderer.cable(c, from: p.out(frame(p)), to: ghost.into(f), width: 4, color: Theme.accent, shine: NSColor(hex: 0xFFC79A), scale: scale)
            c.addPath(CGPath(roundedRect: frame(p).insetBy(dx: -4, dy: -4), cornerWidth: 9, cornerHeight: 9, transform: nil))
            c.setLineWidth(2 / scale); c.setLineDash(phase: 0, lengths: [5, 4]); c.setStrokeColor(Theme.accent.cgColor); c.strokePath()
            c.setLineDash(phase: 0, lengths: [])
        }
        c.addPath(CGPath(roundedRect: f, cornerWidth: 6, cornerHeight: 6, transform: nil))
        c.setFillColor(Theme.accent.cgColor); c.fillPath()
        (n.idea.text as NSString).draw(with: Renderer.textRect(ghost, f).insetBy(dx: -1, dy: -2), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                       attributes: Renderer.attributes(ghost.idea, ghost.depth, color: NSColor(hex: 0x171512)))
        let many = editor.map.tops(Set(editor.chosen)).count
        if many > 1 {
            let b = CGRect(x: f.maxX - 12, y: f.minY - 10, width: 24, height: 20)
            c.addPath(CGPath(roundedRect: b, cornerWidth: 10, cornerHeight: 10, transform: nil)); c.setFillColor(NSColor(hex: 0x171512).cgColor); c.fillPath()
            let a: [NSAttributedString.Key: Any] = [.font: Theme.mono(11, bold: true), .foregroundColor: Theme.cream], z = ("\(many)" as NSString).size(withAttributes: a)
            ("\(many)" as NSString).draw(at: CGPoint(x: b.midX - z.width / 2, y: b.midY - z.height / 2), withAttributes: a)
        }
    }

    /// Plan réduit en bas à droite, seulement quand la carte déborde de la fenêtre.
    private var overview: (box: CGRect, area: CGRect, k: CGFloat)? {
        guard !display, editingID == nil, !layout.nodes.isEmpty, bounds.width > 420, bounds.height > 300,
              !visibleMap.insetBy(dx: -4, dy: -4).contains(layout.bounds) else { return nil }
        let a = layout.bounds.insetBy(dx: -30, dy: -30)
        let k = min(190 / a.width, 130 / a.height), s = CGSize(width: max(70, a.width * k), height: max(50, a.height * k))
        return (CGRect(x: bounds.maxX - s.width - 16, y: bounds.maxY - s.height - 16, width: s.width, height: s.height), a, k)
    }

    private func drawOverview(_ c: CGContext) {
        guard let (box, a, k) = overview else { return }
        func mini(_ r: CGRect) -> CGRect {
            CGRect(x: box.midX + (r.minX - a.midX) * k, y: box.midY + (r.minY - a.midY) * k, width: r.width * k, height: r.height * k)
        }
        let shape = CGPath(roundedRect: box, cornerWidth: 5, cornerHeight: 5, transform: nil)
        c.saveGState()
        c.addPath(shape); c.setFillColor(NSColor(hex: 0x141311, 0.94).cgColor); c.fillPath()
        c.addPath(shape); c.clip()
        let sel = editor.selection
        for n in layout.nodes {
            let m = mini(frame(n))
            c.setFillColor((n.id == sel ? Theme.accent : Theme.cream.withAlphaComponent(n.depth < 2 ? 0.95 : 0.5)).cgColor)
            c.fill(CGRect(x: m.minX, y: m.midY - max(m.height, 1.4) / 2, width: max(m.width, 2), height: max(m.height, 1.4)))
        }
        c.setStrokeColor(Theme.accent.cgColor); c.setLineWidth(1.5)
        c.stroke(mini(visibleMap).intersection(box.insetBy(dx: 1, dy: 1)))
        c.restoreGState()
        c.addPath(shape); c.setStrokeColor(NSColor(hex: 0x484848).cgColor); c.setLineWidth(1); c.strokePath()
    }

    private func lookFromOverview(_ p: CGPoint) {
        guard let (box, a, k) = overview else { return }
        look(CGPoint(x: a.midX + (p.x - box.midX) / k, y: a.midY + (p.y - box.midY) / k), scale, animated: false)
    }

    // MARK: souris

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    private func node(at m: CGPoint) -> Placed? { layout.nodes.last { frame($0).insetBy(dx: -2, dy: -2).contains(m) } }
    private func knob(at m: CGPoint) -> Placed? {
        layout.nodes.first {
            ($0.hidden > 0 || $0.id == hovered || $0.id == editor.selection) && $0.depth > 0
                && Renderer.knobRect($0, frame($0)).insetBy(dx: -3, dy: -3).contains(m)
        }
    }

    override func mouseMoved(with e: NSEvent) {
        let m = toMap(convert(e.locationInWindow, from: nil))
        // La pastille prolonge l'idée : la survoler ne la fait pas disparaître.
        let h = knob(at: m)?.id ?? node(at: m)?.id
        if linking != nil { pointer = m; needsDisplay = true }
        if h != hovered { hovered = h; needsDisplay = true }
    }
    override func mouseExited(with e: NSEvent) { hovered = nil; needsDisplay = true }

    override func mouseDown(with e: NSEvent) {
        let v = convert(e.locationInWindow, from: nil), m = toMap(v)
        commit()
        window?.makeFirstResponder(self)
        press = .none
        if let k = picker.first(where: { $0.box.contains(v) }) { signal = k.signal; return }
        if let p = pill, p.box.contains(v) { if notice != nil { notice = nil } else if linking != nil { linking = nil; needsDisplay = true } else { isolate(nil) }; return }
        if let from = linking {
            linking = nil
            if let to = node(at: m), to.id != from { link([from], to: to.id) }
            needsDisplay = true
            return
        }
        if let o = overview, o.box.contains(v) { press = .map; lookFromOverview(v); return }
        let mods = e.modifierFlags.intersection([.command, .shift, .option])
        if let n = layout[editor.selection], let p = n.idea.picture, mods.isEmpty, Renderer.gripRect(n, frame(n)).insetBy(dx: -3, dy: -3).contains(m) {
            press = .grip(n.id, m.x, p); return
        }
        if let n = knob(at: m), n.id != node(at: m)?.id {
            if n.hidden > 0 || layout.nodes.contains(where: { $0.parent == n.id }) { toggleFold(n.id) }
            else { editor.select(n.id); addChild() }
            return
        }
        guard let n = node(at: m) else {
            if let a = arrow(at: m) {
                arrow = a
                if e.clickCount == 2 { editArrow(a) }
                return
            }
            arrow = nil
            press = mods.contains(.shift) ? .lasso(m) : .pan(v)
            return
        }
        arrow = nil
        if mods.isEmpty || mods == .option, let j = Renderer.jack(at: m, n, frame(n)) { press = .jack(n.id, j, v); if e.clickCount < 2 { editor.select(n.id); return } }
        if mods == .option { press = .link(n.id, v); return }
        if mods == .command || mods == .shift { editor.toggle(n.id); return }
        // Cliquer dans un choix multiple le garde entier, au cas où on le glisse.
        if editor.others.contains(n.id), e.clickCount == 1 { editor.choose(editor.chosen.filter { $0 != n.id } + [n.id]) }
        else if n.id != editor.selection || e.clickCount == 2 { editor.select(n.id) }
        if e.clickCount == 2, Renderer.gauge(at: m, n, frame(n)) == nil { edit(); return }
        if e.clickCount == 1, n.idea.canon != nil, Renderer.canonRect(n, frame(n)).insetBy(dx: -2, dy: -2).contains(m) { openCard(n.id); return }
        if e.clickCount == 1, !n.idea.link.isEmpty, Renderer.linkRect(n, frame(n)).contains(m) { follow(link: n.idea.link); return }
        if let g = Renderer.gauge(at: m, n, frame(n)) {
            // Deux clics rapides sur une jauge comptent pour deux crans.
            editor.perform("Jauge") { $0.root.mutate(n.id) { i in if let v = Gauge(i.attributes[g.index].value) { i.attributes[g.index].value = v.moved(g.step) } } }
            return
        }
        if e.clickCount == 1, n.idea.sound != nil {
            let w = Renderer.waveRect(n, frame(n)), t = Player.track(w)
            if w.contains(m) { listen(n.id, at: m.x < t.minX ? nil : Double((m.x - t.minX) / t.width)); return }
        }
        press = .node(n.id, v)
    }

    @objc private func heard() { needsDisplay = true }

    /// Lance ou arrête le son d'une idée, éventuellement depuis un point de l'onde.
    func listen(_ id: UUID, at f: Double? = nil) {
        guard let i = editor.map.root.find(id), i.sound != nil else { if Player.shared.idea != nil { Player.shared.stop() } else { NSSound.beep() }; return }
        if !Player.shared.toggle(i, home: home(), at: f) { lost(id) }
    }

    private func arrow(at m: CGPoint) -> UUID? {
        var r = Renderer(layout: layout)
        r.frames = shown
        return editor.map.arrows.last { a in r.curve(a).map { $0.distance(m) < 8 / scale } ?? false }?.id
    }

    override func mouseDragged(with e: NSEvent) {
        let v = convert(e.locationInWindow, from: nil)
        switch press {
        case .map: lookFromOverview(v)
        case .pan(let from):
            NSCursor.closedHand.set()
            look(CGPoint(x: eye.x - (v.x - from.x) / scale, y: eye.y - (v.y - from.y) / scale), scale, animated: false)
            press = .pan(v)
        case .node(let id, let from):
            guard hypot(v.x - from.x, v.y - from.y) > 5, id != editor.map.root.id else { return }
            press = .drag(id)
            editor.map.tops(Set(editor.chosen)).forEach { $0.walk { lifted.insert($0.id) } }
            grab = toMap(from)
            fallthrough
        case .drag:
            dragPoint = toMap(v)
            drop = layout.drop(at: dragPoint, moving: lifted, twoSided: twoSided)
            // Lâchée sur une idée, elle s'y range toujours. Loin de tout, ou en pose libre, elle reste où elle est.
            let over = layout.nodes.contains { !lifted.contains($0.id) && $0.frame.contains(dragPoint) }
            floating = !over && (loose || e.modifierFlags.contains(.shift) || drop == nil)
            if floating { drop = nil }
            autoscroll(v)
            needsDisplay = true
        case .link(let id, let from):
            guard linking != nil || hypot(v.x - from.x, v.y - from.y) > 5 else { return }
            linking = id
            pointer = toMap(v)
            needsDisplay = true
        case .jack(let id, let j, let from):
            guard plugging != nil || hypot(v.x - from.x, v.y - from.y) > 4 else { return }
            plugging = (id, j)
            pointer = toMap(v)
            needsDisplay = true
        case .lasso(let a):
            let b = toMap(v)
            lasso = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            needsDisplay = true
        case .grip(let id, let x, let p):
            let w = min(1200, max(24, p.width + Double(toMap(v).x - x)))
            editor.type { $0.root.mutate(id) { $0.picture = Picture(id: p.id, width: w.rounded(), height: max(1, (p.height * w / p.width).rounded())) } }
        case .none: break
        }
    }

    private func autoscroll(_ v: CGPoint) {
        let edge: CGFloat = 28, push: CGFloat = 12 / scale
        var d = CGPoint.zero
        if v.x < edge { d.x = -push } else if v.x > bounds.maxX - edge { d.x = push }
        if v.y < edge { d.y = -push } else if v.y > bounds.maxY - edge { d.y = push }
        if d != .zero { look(CGPoint(x: eye.x + d.x, y: eye.y + d.y), scale, animated: false) }
    }

    override func mouseUp(with e: NSEvent) {
        NSCursor.arrow.set()
        switch press {
        case .drag:
            if floating {
                let spots = editor.map.tops(Set(editor.chosen)).compactMap { i in landing(i.id).map { (i.id, $0.1) } }
                if !spots.isEmpty {
                    editor.perform(spots.count > 1 ? "Poser les idées" : "Poser l'idée") { m in
                        for (id, s) in spots { m.root.mutate(id) { $0.spot = s; if $0.side != nil { $0.side = s.left ? -1 : 1 } } }
                    }
                }
            } else if let drop {
                let ids = editor.map.tops(Set(editor.chosen)).map(\.id)
                editor.perform(ids.count > 1 ? "Déplacer les branches" : "Déplacer la branche") { m in
                    // Sans repère, chacune va au bout ; avec, elles s'insèrent dans l'ordre juste avant lui.
                    m.move(ids, to: drop.parent, before: drop.before, side: drop.side)
                }
            }
        case .node(let id, _): if !editor.others.isEmpty { editor.select(id) }
        case .link(let id, _):
            if linking != nil {
                linking = nil
                if let to = node(at: toMap(convert(e.locationInWindow, from: nil))), to.id != id { link([id], to: to.id) }
            }
        case .jack(let id, let j, _):
            if plugging != nil {
                plugging = nil
                if let t = target(toMap(convert(e.locationInWindow, from: nil))), t.node.id != id || t.jack != j { plug(id, j, t.node.id, t.jack) }
            }
        case .lasso:
            if let l = lasso {
                let ids = layout.nodes.filter { frame($0).intersects(l) }.map(\.id)
                if !ids.isEmpty { editor.choose(ids) }
            }
        case .grip: editor.endTyping("Redimensionner l'image")
        default: break
        }
        press = .none; lifted = []; drop = nil; lasso = nil; floating = false
        needsDisplay = true
    }

    // MARK: flèches et liens

    func link(_ from: [UUID], to: UUID) {
        if patching { for f in from where f != to { plug(f, nil, to, nil) }; return }
        let new = from.filter { f in f != to && !editor.map.arrows.contains { $0.from == f && $0.to == to } }.map { Arrow(from: $0, to: to) }
        guard !new.isEmpty else { return }
        editor.perform("Relier") { $0.arrows += new }
        arrow = new.last?.id
    }

    /// Deux idées choisies ou plus : la première pointe vers les autres. Une seule : on clique l'arrivée.
    func startLink() {
        editor.finishTyping()
        let c = editor.chosen
        if c.count > 1 { for t in c.dropFirst() { link([c[0]], to: t) } }
        else { linking = linking == nil ? editor.selection : nil; pointer = layout[editor.selection].map { CGPoint(x: frame($0).maxX + 60, y: frame($0).midY - 40) } ?? .zero; needsDisplay = true }
    }

    func follow(link s: String) {
        guard s.hasPrefix("#") else { Self.open(s); return }
        guard let id = UUID(uuidString: String(s.dropFirst())), editor.map.root.find(id) != nil else { NSSound.beep(); return }
        go(to: id)
    }

    /// Va à une idée, en ouvrant ce qui la cache.
    func go(to id: UUID) {
        if focus != nil, layout[id] == nil { isolate(nil) }
        if layout[id] == nil { editor.perform("Déplier", select: id) { $0.reveal(id) } } else { editor.select(id) }
    }

    override func menu(for e: NSEvent) -> NSMenu? {
        commit()
        let m = toMap(convert(e.locationInWindow, from: nil))
        window?.makeFirstResponder(self)
        guard let n = node(at: m) else {
            guard let a = arrow(at: m) else { return nil }
            arrow = a
            return arrowMenu()
        }
        if !editor.chosen.contains(n.id) { editor.select(n.id) }
        return contextMenu()
    }

    /// Adresses web et courrier seulement ; un fichier est montré dans le Finder, jamais lancé.
    static func open(_ s: String) {
        guard let u = URL(string: s) ?? URL(string: "https://" + s) else { NSSound.beep(); return }
        switch u.scheme?.lowercased() {
        case "http", "https", "mailto": NSWorkspace.shared.open(u)
        case nil where s.contains(".") && !s.hasPrefix("/"): if let w = URL(string: "https://" + s) { NSWorkspace.shared.open(w) }
        case nil, "file":
            let f = URL(fileURLWithPath: u.path)
            if FileManager.default.fileExists(atPath: f.path) { NSWorkspace.shared.activateFileViewerSelecting([f]) } else { NSSound.beep() }
        default: NSSound.beep()
        }
    }

    // MARK: clavier

    override func keyDown(with e: NSEvent) {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        switch e.keyCode {
        case 48 where mods.isEmpty: addChild()
        case 36, 76:
            if mods == .command { edit() } else if mods == .shift { addSibling(after: false) } else if mods.isEmpty { addSibling(after: true) }
        case 49 where mods.isEmpty: toggleFold(editor.selection)
        case 49 where mods == .shift: listen(editor.selection)
        case 51, 117: if mods.isEmpty { delete(nil) }
        case 120: edit()
        case 53:
            if linking != nil { linking = nil; needsDisplay = true } else if hits != nil || filter != nil { writing() }
            else if !editor.others.isEmpty { editor.select(editor.selection) } else if focus != nil { isolate(nil) }
        case 115: if let r = layout.nodes.first { editor.select(r.id) }
        case 123 where mods.isEmpty: arrow(.left)
        case 124 where mods.isEmpty: arrow(.right)
        case 125 where mods.isEmpty: arrow(.down)
        case 126 where mods.isEmpty: arrow(.up)
        case 125 where mods == .shift: extend(.down)
        case 126 where mods == .shift: extend(.up)
        default:
            // Écrire remplace le texte de l'idée choisie.
            guard mods.isDisjoint(with: [.command, .control]), let u = e.charactersIgnoringModifiers?.unicodeScalars.first,
                  u.value >= 32, u.value != 127, !(0xF700...0xF8FF).contains(u.value) else { super.keyDown(with: e); return }
            edit()
            field?.selectAll(nil)
            field?.keyDown(with: e)
        }
    }

    private func extend(_ d: Layout.Direction) {
        guard let t = layout.neighbour(of: editor.selection, d) else { return }
        // Revenir sur ses pas retire la dernière.
        let c = editor.chosen
        editor.choose(c.count > 1 && c[c.count - 2] == t ? Array(c.dropLast()) : c.filter { $0 != t } + [t])
    }

    private func arrow(_ d: Layout.Direction) {
        let id = editor.selection
        if let n = layout[id], n.hidden > 0, d == (n.side > 0 ? .right : .left) { toggleFold(id); return }
        if let t = layout.neighbour(of: id, d) { editor.select(t) }
    }

    func toggleFold(_ id: UUID) {
        guard id != editor.map.root.id, let i = editor.map.root.find(id), !i.children.isEmpty else { return }
        editor.perform(i.folded ? "Déplier" : "Replier") { $0.root.mutate(id) { $0.folded.toggle() } }
    }

    // MARK: écrire

    func addChild() { add(in: editor.selection, at: nil, side: nil) }

    func addSibling(after: Bool) {
        editor.finishTyping()
        let id = editor.selection
        guard id != focus, let p = editor.map.parent(of: id), let i = p.children.firstIndex(where: { $0.id == id }) else { addChild(); return }
        add(in: p.id, at: after ? i + 1 : i, side: p.children[i].side, beside: id)
    }

    /// Réunit les idées choisies sous une accolade, et ouvre la saisie du résumé.
    func summarize() {
        editor.finishTyping()
        let ids = editor.chosen
        guard !ids.contains(where: { $0 == focus || $0 == editor.map.root.id }), let (p, members) = editor.map.gatherable(ids),
              let last = p.children.first(where: { $0.id == members.last }) else {
            say("Une accolade réunit des idées voisines, du même parent et du même côté"); return
        }
        add(in: p.id, at: nil, side: last.side, gathers: members)
    }

    private func add(in parent: UUID, at index: Int?, side: Int?, beside: UUID? = nil, gathers: [UUID] = []) {
        editor.finishTyping()
        writing()
        var idea = Idea()
        idea.gathers = gathers
        let new = idea
        editor.beginTyping()
        isNew = true
        editor.type(select: new.id) { m in
            m.insert(new, in: parent, at: index, side: side)
            // Une sœur écrite à la suite d'une idée réunie rejoint la même accolade.
            if let beside { m.root.mutate(parent) { p in for k in p.children.indices where p.children[k].gathers.contains(beside) { p.children[k].gathers.append(new.id) } } }
            m.tidyBraces()
        }
        startField(new.id)
    }

    func edit() {
        editor.finishTyping()
        writing()
        guard layout[editor.selection] != nil else { return }
        if !editor.others.isEmpty { editor.select(editor.selection) }
        editor.beginTyping()
        isNew = false
        startField(editor.selection)
    }

    private func startField(_ id: UUID) {
        guard let n = layout[id] else { return }
        editingID = id
        let f = Field(frame: .zero)
        f.delegate = self
        f.drawsBackground = false
        f.isRichText = false
        f.allowsUndo = true
        f.isAutomaticQuoteSubstitutionEnabled = false
        f.isAutomaticDashSubstitutionEnabled = false
        f.isContinuousSpellCheckingEnabled = false
        f.textContainerInset = .zero
        f.textContainer?.lineFragmentPadding = 0
        f.textContainer?.widthTracksTextView = true
        f.isVerticallyResizable = false
        f.string = n.idea.text
        f.setAccessibilityLabel("Texte de l'idée")
        f.onKey = { [weak self] in self?.fieldKey($0) ?? false }
        addSubview(f)
        field = f
        fieldUndo.removeAllActions()
        styleField()
        window?.makeFirstResponder(f)
        f.setSelectedRange(NSRange(location: (f.string as NSString).length, length: 0))
        follow()
        if (goal?.scale ?? scale) < 0.7 { look(CGPoint(x: n.frame.midX, y: n.frame.midY), 1) }
        needsDisplay = true
    }

    private var fieldScale: CGFloat = 0
    private func styleField() {
        guard let f = field, let id = editingID, let n = layout[id] else { return }
        var plain = n.idea
        plain.done = false
        let a = Renderer.attributes(plain, n.depth, color: Renderer.ink(n, palette), scale: scale)
        f.typingAttributes = a
        f.textStorage?.setAttributes(a, range: NSRange(location: 0, length: (f.string as NSString).length))
        f.insertionPointColor = Theme.accent
        f.selectedTextAttributes = [.backgroundColor: Theme.accent.withAlphaComponent(0.45)]
        fieldScale = scale
        placeField()
    }

    private func placeField() {
        guard let f = field, let id = editingID, let n = layout[id] else { return }
        if fieldScale != scale, !f.hasMarkedText() { fieldScale = scale; styleField(); return }
        let t = toView(Renderer.textRect(n, frame(n)))
        // Largeur maximale fixe : les retours à la ligne tombent comme dans le dessin.
        f.frame = CGRect(x: t.minX, y: t.minY, width: Renderer.Style.at(n.depth).maxText * scale + 1, height: t.height + 8)
    }

    private func fieldKey(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        switch e.keyCode {
        case 36, 76:
            guard mods.isDisjoint(with: [.shift, .option]) else { field?.insertNewlineIgnoringFieldEditor(nil); return true }
            commit(); return true
        case 48: if mods.isEmpty { commit(); addChild() } else { commit() }; return true
        case 53: cancel(); return true
        default: return false
        }
    }

    func textDidChange(_ n: Notification) { typed() }
    private func typed() {
        guard let f = field, let id = editingID, !f.hasMarkedText() else { return }
        let s = f.string
        editor.type { $0.root.mutate(id) { $0.text = s } }
        follow()
    }
    func undoManager(for view: NSTextView) -> UndoManager? { fieldUndo }
    func textDidEndEditing(_ n: Notification) { commit() }

    // AppKit n'annonce pas le texte qu'il annule : `typed` le reporte dans la carte.
    // Les frappes d'abord ; quand il n'y en a plus, la carte. Une idée neuve encore vide s'en va simplement.
    @objc func undo(_ sender: Any?) {
        if field != nil {
            if fieldUndo.canUndo { fieldUndo.undo(); typed(); return }
            if isNew, field?.string.isEmpty == true { cancel(); return }
            commit()
        }
        editor.undo?.undo()
    }
    @objc func redo(_ sender: Any?) {
        if field != nil {
            if fieldUndo.canRedo { fieldUndo.redo(); typed(); return }
            commit()
        }
        editor.undo?.redo()
    }
    func validateMenuItem(_ m: NSMenuItem) -> Bool {
        switch m.action {
        case #selector(undo(_:)):
            let typed = field != nil && (fieldUndo.canUndo || isNew)
            m.title = typed ? "Annuler la frappe" : editor.undo?.undoMenuItemTitle ?? "Annuler"
            return typed || editor.undo?.canUndo == true
        case #selector(redo(_:)):
            let typed = field != nil && fieldUndo.canRedo
            m.title = typed ? "Rétablir la frappe" : editor.undo?.redoMenuItemTitle ?? "Rétablir"
            return typed || editor.undo?.canRedo == true
        default: return true
        }
    }

    /// Range la saisie. Une idée neuve laissée vide disparaît sans laisser de trace.
    func commit() { close(keep: true) }
    func cancel() { close(keep: false) }

    private func close(keep: Bool) {
        guard let f = field, let id = editingID else { return }
        let s = f.string.trimmingCharacters(in: .whitespacesAndNewlines)
        field = nil; editingID = nil
        let fresh = isNew
        isNew = false
        if window?.firstResponder === f { window?.makeFirstResponder(self) }
        f.delegate = nil
        f.removeFromSuperview()
        if keep, !(fresh && s.isEmpty), editor.map.root.find(id)?.text != s { editor.type { $0.root.mutate(id) { $0.text = s } } }
        editor.endTyping(fresh ? "Ajouter une idée" : "Écrire", keep: keep && !(fresh && s.isEmpty))
        needsDisplay = true
    }

    // MARK: presse-papiers

    private static let type = NSPasteboard.PasteboardType("com.robotariis.ramure.idee")

    /// Les branches choisies ; le centre seul se copie en entier.
    private var picked: [Idea] {
        let t = editor.map.tops(Set(editor.chosen))
        return t.isEmpty ? [editor.current] : t
    }

    @objc func copy(_ sender: Any?) {
        let p = NSPasteboard.general, list = picked
        p.clearContents()
        if let d = try? JSONEncoder().encode(editor.map.clip(list)) { p.setData(d, forType: Self.type) }
        p.setString(list.map { Formats.plain($0) }.joined(separator: "\n"), forType: .string)
    }
    @objc func cut(_ sender: Any?) { copy(sender); delete(sender) }
    @objc func paste(_ sender: Any?) { if !take(.general, into: editor.selection) { NSSound.beep() } }
    @objc override func selectAll(_ sender: Any?) {
        editor.choose(layout.nodes.map(\.id).filter { $0 != editor.selection } + [editor.selection])
    }

    /// Range dans `into` ce que porte un presse-papiers : branches, fichiers, texte, image, adresse.
    @discardableResult
    func take(_ p: NSPasteboard, into: UUID) -> Bool {
        var clip = Clip(ideas: [])
        if let d = p.data(forType: Self.type), let c = try? JSONDecoder().decode(Clip.self, from: d) { clip = c.fresh() }
        else if let urls = p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { clip = Self.clip(files: urls); if attach(clip, to: into) { return true } }
        else if let s = p.string(forType: .string), !s.isEmpty {
            clip.ideas = Formats.outline(s)
            if clip.ideas.count == 1, clip.ideas[0].children.isEmpty, let u = URL(string: clip.ideas[0].text), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
                clip.ideas[0].link = clip.ideas[0].text
                if let h = u.host { clip.ideas[0].text = h + (u.path.count > 1 ? u.path : "") }
            }
        } else if let d = p.data(forType: .png) ?? p.data(forType: .tiff), let got = Pictures.prepare(d) {
            var i = Idea()
            i.picture = got.picture
            clip = Clip(ideas: [i], images: [got.picture.id: got.data])
        }
        guard let first = clip.ideas.first else { return false }
        // Une image seule habille l'idée choisie si elle n'en a pas encore.
        if clip.ideas.count == 1, first.children.isEmpty, first.link.isEmpty, let pic = first.picture, first.text.isEmpty, editor.map.root.find(into)?.picture == nil {
            editor.perform("Ajouter une image") { m in m.images.merge(clip.images) { a, _ in a }; m.root.mutate(into) { $0.picture = pic } }
        } else { editor.perform("Coller", select: first.id) { $0.paste(clip, in: into) } }
        return true
    }

    /// Une image devient image, un autre fichier devient un lien vers lui.
    static func clip(files: [URL]) -> Clip {
        var c = Clip(ideas: [])
        for u in files {
            var i = Idea()
            if let got = Pictures.load(u) { i.picture = got.picture; c.images[got.picture.id] = got.data }
            else if let s = Sounds.load(u) { i.text = u.deletingPathExtension().lastPathComponent; i.sound = s }
            else { i.text = u.lastPathComponent; i.link = u.absoluteString }
            c.ideas.append(i)
        }
        return c
    }

    func insert(files: [URL]) {
        let c = Self.clip(files: files), into = editor.selection
        guard let f = c.ideas.first, !attach(c, to: into) else { return }
        if c.ideas.count == 1, let pic = f.picture {
            editor.perform("Ajouter une image") { m in m.images.merge(c.images) { a, _ in a }; m.root.mutate(into) { $0.picture = pic } }
        } else { editor.perform("Ajouter des fichiers", select: f.id) { $0.paste(c, in: into) } }
    }

    /// Un son seul s'accroche à l'idée si elle n'en a pas encore.
    private func attach(_ c: Clip, to id: UUID) -> Bool {
        guard c.ideas.count == 1, let s = c.ideas[0].sound, let i = editor.map.root.find(id), i.sound == nil else { return false }
        editor.perform("Ajouter un son", select: id) { $0.root.mutate(id) { $0.sound = s; if $0.text.isEmpty { $0.text = c.ideas[0].text } } }
        return true
    }

    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation {
        let h = node(at: toMap(convert(s.draggingLocation, from: nil)))?.id
        if h != hovered { hovered = h; needsDisplay = true }
        return .copy
    }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        editor.finishTyping()
        return take(s.draggingPasteboard, into: node(at: toMap(convert(s.draggingLocation, from: nil)))?.id ?? editor.selection)
    }

    @objc func delete(_ sender: Any?) {
        if let a = arrow { editor.perform("Supprimer la flèche") { $0.arrows.removeAll { $0.id == a } }; return }
        let gone = editor.map.tops(Set(editor.chosen)).map(\.id).filter { $0 != focus }
        guard let last = gone.last, let p = editor.map.parent(of: last), let i = p.children.firstIndex(where: { $0.id == last }) else { NSSound.beep(); return }
        // Ensuite : la sœur du dessous, sinon celle du dessus, sinon le parent.
        let sisters = p.children.filter { p.id != editor.map.root.id || !editor.map.twoSided || $0.side == p.children[i].side }
        let k = sisters.firstIndex { $0.id == last } ?? 0
        let next = sisters[(k + 1)...].first?.id ?? sisters[..<k].last { !gone.contains($0.id) }?.id ?? p.id
        editor.perform("Supprimer", select: next) { m in gone.forEach { m.root.remove($0) } }
    }

    // MARK: accessibilité

    private final class Item: NSAccessibilityElement {
        var press: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { press(); return true }
    }

    override func accessibilityChildren() -> [Any]? {
        layout.nodes.map { n in
            let i = n.idea, e = Item()
            e.setAccessibilityRole(.button)
            e.setAccessibilityParent(self)
            e.setAccessibilityLabel(i.text + (i.done ? ", fait" : "") + (i.lamp ? ", voyant allumé" : "") + (Vault.state(i)?.off == true ? ", diverge du canon" : "") + (n.hidden > 0 ? ", \(n.hidden) idées repliées" : ""))
            e.setAccessibilitySelected(editor.chosen.contains(n.id))
            e.setAccessibilityFrame(window?.convertToScreen(convert(toView(n.frame), to: nil)) ?? .zero)
            e.press = { [weak self] in self?.editor.select(n.id) }
            return e
        } + (field.map { [$0] } ?? [])
    }
}
