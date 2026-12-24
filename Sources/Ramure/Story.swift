import AppKit

/// Raconter une carte : les arrêts, dans l'ordre où on la lit, et ce que la vue montre entre deux.
struct Story {
    /// Un arrêt sur une idée ; sans idée, la carte entière.
    struct Stop: Equatable { let id: UUID?; let branch: Int }

    let map: MindMap, stops: [Stop]
    private let base: Renderer, whole: CGRect, up: [UUID: [UUID]]

    /// Rien de voilé n'y entre, et une branche repliée ne raconte que son titre.
    init(_ source: MindMap, night: Bool) {
        var m = source.forPlayers
        m.root.folded = false
        m.root.mutateAll { i, _ in if i.folded { i.children = []; i.folded = false } }
        map = m
        var r = Renderer.forExport(m, night: night)
        r.telling = true
        base = r; whole = r.area
        var up: [UUID: [UUID]] = [:], stops: [Stop] = [], branch = 0
        for n in r.layout.nodes {
            up[n.id] = n.parent.map { [$0] + (up[$0] ?? []) } ?? []
            if n.depth == 1 { branch += 1 }
            stops.append(Stop(id: n.id, branch: branch))
        }
        if stops.count > 1 { stops.append(Stop(id: nil, branch: branch + 1)) }
        self.up = up; self.stops = stops
    }

    var last: Int { stops.count - 1 }
    /// Le début de la branche suivante, ou la carte entière.
    func nextBranch(_ k: Int) -> Int { stops.indices.first { $0 > k && stops[$0].branch > stops[k].branch } ?? last }
    /// Le début de cette branche, ou de la précédente si on y est déjà.
    func previousBranch(_ k: Int) -> Int {
        let start = stops.firstIndex { $0.branch == stops[k].branch } ?? 0
        return start < k || k == 0 ? start : stops.firstIndex { $0.branch == stops[k - 1].branch } ?? 0
    }
    func text(_ k: Int) -> String { stops[k].id.flatMap { map.root.find($0)?.text } ?? "La carte entière" }

    // MARK: la vue

    struct View: Equatable { var eye: CGPoint, scale: CGFloat }

    /// Où se placer pour un arrêt : l'idée en grand au milieu, ou toute la carte.
    func view(_ k: Int, in size: CGSize) -> View {
        guard let id = stops[k].id, let f = base.layout[id]?.frame else {
            return View(eye: CGPoint(x: whole.midX, y: whole.midY), scale: min(3, size.width / whole.width, size.height / whole.height))
        }
        let near = 2.6 * min(size.width / 1000, size.height / 650)
        return View(eye: CGPoint(x: f.midX, y: f.midY), scale: min(near, size.width * 0.62 / f.width, size.height * 0.6 / f.height))
    }

    /// Entre deux vues, `t` de 0 à 1. Un long trajet prend de la hauteur au milieu, pour qu'on voie où l'on va.
    static func between(_ a: View, _ b: View, _ t: CGFloat, in size: CGSize) -> View {
        if t <= 0 { return a }
        if t >= 1 { return b }
        let e = t * t * t * (t * (t * 6 - 15) + 10)
        let far = hypot((b.eye.x - a.eye.x) / size.width, (b.eye.y - a.eye.y) / size.height) * min(a.scale, b.scale)
        let dip = 1 / (1 + max(0, far - 0.6) * 0.9 * sin(.pi * e))
        return View(eye: CGPoint(x: a.eye.x + (b.eye.x - a.eye.x) * e, y: a.eye.y + (b.eye.y - a.eye.y) * e), scale: a.scale * pow(b.scale / a.scale, e) * dip)
    }

    /// Ce qu'on raconte est en pleine lumière, ce qui y touche se devine, le reste s'efface.
    func light(_ k: Int) -> [UUID: CGFloat] {
        guard let id = stops[k].id else { return [:] }
        let path = Set(up[id] ?? [])
        var out: [UUID: CGFloat] = [:]
        for n in base.layout.nodes where n.id != id { out[n.id] = path.contains(n.id) || n.parent == id ? 0.5 : 0.14 }
        return out
    }

    func draw(_ c: CGContext, _ v: View, in size: CGSize, from: Int, to: Int, _ t: CGFloat) {
        var r = base
        let a = light(from), b = light(to), t = min(1, max(0, t))
        func mix(_ id: UUID) -> CGFloat { let x = a[id] ?? 1, y = b[id] ?? 1; return x + (y - x) * t }
        for n in r.layout.nodes { r.fades[n.id] = mix(n.id) }
        for w in r.arrows { r.arrowFades[w.id] = max(0.14, min(mix(w.from), mix(w.to))) }
        r.selected = stops[t < 0.5 ? from : to].id
        r.scale = v.scale
        let area = CGRect(x: v.eye.x - size.width / 2 / v.scale, y: v.eye.y - size.height / 2 / v.scale, width: size.width / v.scale, height: size.height / v.scale)
        r.clip = area
        c.saveGState()
        c.translateBy(x: size.width / 2, y: size.height / 2)
        c.scaleBy(x: v.scale, y: v.scale)
        c.translateBy(x: -v.eye.x, y: -v.eye.y)
        Renderer.paper(c, area, r.palette, scale: v.scale)
        r.draw(c)
        c.restoreGState()
    }
}

/// L'écran du récit. Clavier, souris ou télécommande.
final class StoryView: NSView {
    static let glide = 0.85, help = 5.0
    let story: Story
    var leave: () -> Void = {}
    private(set) var at = 0
    private var from = 0, start: Story.View?, clock = 1.0, helped = 0.0, timer: Timer?, last = 0.0

    init(_ s: Story) {
        story = s
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        setAccessibilityLabel("Récit de la carte"); setAccessibilityValue(s.text(0))
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { timer?.invalidate() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { if window == nil { timer?.invalidate(); timer = nil } else { run() } }

    /// Où en est la vue à cet instant.
    var now: Story.View {
        let to = story.view(at, in: bounds.size)
        return start.map { Story.between($0, to, CGFloat(clock), in: bounds.size) } ?? to
    }

    func go(_ k: Int) {
        guard story.stops.indices.contains(k), k != at else { return }
        // Un appui en plein trajet repart d'où l'on est.
        start = now; from = at; at = k; clock = 0
        helped = max(helped, Self.help - 0.6)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { clock = 1 }
        setAccessibilityValue(story.text(k))
        NSAccessibility.post(element: self, notification: .valueChanged)
        NSCursor.setHiddenUntilMouseMoves(true)
        needsDisplay = true
        run()
    }

    /// Avance le trajet et l'aide. Faux quand plus rien ne bouge.
    @discardableResult
    func step(_ dt: Double) -> Bool {
        clock = min(1, clock + dt / Self.glide); helped += dt
        needsDisplay = true
        return clock < 1 || helped < Self.help
    }
    private func run() {
        guard timer == nil, window != nil else { return }
        last = CACurrentMediaTime()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let now = CACurrentMediaTime()
            if !self.step(min(0.1, now - self.last)) { t.invalidate(); self.timer = nil }
            self.last = now
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func mouseDown(with e: NSEvent) { go(at + 1) }
    override func rightMouseDown(with e: NSEvent) { go(at - 1) }
    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { super.keyDown(with: e); return }
        switch e.keyCode {
        case 124, 49, 36, 76, 121: go(at + 1)
        case 123, 51, 116: go(at - 1)
        case 125: go(story.nextBranch(at))
        case 126: go(story.previousBranch(at))
        case 115: go(0)
        case 119: go(story.last)
        case 53: leave()
        default: break
        }
    }
    override func cancelOperation(_ sender: Any?) { leave() }

    override func draw(_ d: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext, bounds.width > 1 else { return }
        story.draw(c, now, in: bounds.size, from: from, to: at, CGFloat(clock))
        // Un filet dit où l'on en est.
        if story.last > 0 {
            let part = (CGFloat(from) + CGFloat(at - from) * CGFloat(clock)) / CGFloat(story.last)
            c.setFillColor(Theme.accent.cgColor)
            c.fill(CGRect(x: 0, y: bounds.height - 4, width: bounds.width * part, height: 4))
        }
        let a = min(1, max(0, (Self.help - helped) / 0.6))
        guard a > 0 else { return }
        let s = "→  idée suivante     ↓  branche suivante     Échap  quitter" as NSString
        let at: [NSAttributedString.Key: Any] = [.font: Theme.mono(14, bold: true), .foregroundColor: Theme.cream.withAlphaComponent(a)], z = s.size(withAttributes: at)
        let box = CGRect(x: bounds.midX - z.width / 2 - 18, y: bounds.height - 74, width: z.width + 36, height: 40)
        c.addPath(CGPath(roundedRect: box, cornerWidth: 8, cornerHeight: 8, transform: nil))
        c.setFillColor(Theme.panel.withAlphaComponent(0.94 * a).cgColor); c.fillPath()
        s.draw(at: CGPoint(x: box.minX + 18, y: box.midY - z.height / 2), withAttributes: at)
    }
}

/// Le récit en plein écran, par-dessus tout, sans toucher à la fenêtre de la carte.
final class Teller: NSObject, NSWindowDelegate {
    private final class Stage: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }
    let view: StoryView
    var closed: () -> Void = {}
    private let stage: Stage, options = NSApp.presentationOptions
    private var activity: NSObjectProtocol?

    init(_ story: Story, on screen: NSScreen) {
        view = StoryView(story)
        stage = Stage(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        super.init()
        stage.title = "Récit"
        stage.isReleasedWhenClosed = false
        stage.collectionBehavior = [.fullScreenAuxiliary]
        stage.backgroundColor = .black
        stage.animationBehavior = .none
        stage.delegate = self
        stage.contentView = view
        view.leave = { [weak self] in self?.close() }
    }

    func open() {
        // Déjà en plein écran, l'app a caché la barre des menus elle-même.
        if !options.contains(.fullScreen) { NSApp.presentationOptions = [.hideDock, .hideMenuBar] }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Récit d'une carte")
        stage.makeKeyAndOrderFront(nil)
        stage.makeFirstResponder(view)
        NSCursor.setHiddenUntilMouseMoves(true)
    }
    func close() {
        guard let activity else { return }
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
        if !options.contains(.fullScreen) { NSApp.presentationOptions = options }
        stage.orderOut(nil)
        closed()
    }
    /// Une autre fenêtre de Ramure a pris la main : on ne la laisse pas dans le noir, sans barre des menus.
    func windowDidResignKey(_ n: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, NSApp.isActive, let k = NSApp.keyWindow, k !== self.stage, !(k is NSPanel) else { return }
            self.close()
        }
    }
}
