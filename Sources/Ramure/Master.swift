import AppKit

/// Un combat : qui joue, dans quel ordre, à quel tour.
struct Combat: Equatable {
    struct Fighter: Equatable { var id: UUID, score: Int, bonus = 0 }
    private(set) var order: [Fighter] = []
    private(set) var at = 0
    private(set) var round = 1
    var now: UUID? { order.indices.contains(at) ? order[at].id : nil }
    /// Celui qui joue d'abord, puis les suivants : la file telle qu'elle va passer.
    var queue: [Fighter] { order.isEmpty ? [] : Array(order[at...] + order[..<at]) }

    /// « *PV » : l'étoile réserve l'attribut au MJ, elle ne change pas son sens.
    static func name(_ a: Attribute) -> String { Library.fold(a.name.replacingOccurrences(of: "*", with: "")) }

    static func bonus(_ i: Idea) -> Int {
        i.attributes.first { ["init", "initiative"].contains(name($0)) }
            .flatMap { Int($0.value.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: " ", with: "")) } ?? 0
    }
    /// La jauge de vie : « PV », « HP », « Vie », sinon la première jauge.
    static func life(_ i: Idea) -> Int? {
        let g = i.attributes.indices.filter { Gauge(i.attributes[$0].value) != nil }
        return g.first { ["pv", "hp", "vie", "points de vie"].contains(name(i.attributes[$0])) } ?? g.first
    }
    static func isDown(_ i: Idea) -> Bool { life(i).flatMap { Gauge(i.attributes[$0].value) }?.now == 0 }

    /// Fait entrer des combattants : d20 + leur attribut « Init ». Celui dont c'est le tour le garde.
    mutating func enter<G: RandomNumberGenerator>(_ ideas: [Idea], _ g: inout G) {
        let new = ideas.filter { i in !order.contains { $0.id == i.id } }.map { i -> Fighter in
            let b = Self.bonus(i)
            return Fighter(id: i.id, score: Int.random(in: 1...20, using: &g) + b, bonus: b)
        }
        let fresh = order.isEmpty
        order += new
        sort()
        if fresh { at = 0 }
    }
    private mutating func sort() {
        let who = now
        // À égalité, le meilleur bonus passe devant ; sinon l'ordre d'arrivée.
        order = order.enumerated().sorted { ($0.element.score, $0.element.bonus, -$0.offset) > ($1.element.score, $1.element.bonus, -$1.offset) }.map(\.element)
        at = order.firstIndex { $0.id == who } ?? 0
    }
    mutating func set(_ id: UUID, _ score: Int) {
        guard let k = order.firstIndex(where: { $0.id == id }) else { return }
        order[k].score = score
        sort()
    }
    /// Au suivant encore debout. Faux s'il n'y a plus personne.
    mutating func next(up: (UUID) -> Bool) -> Bool {
        for _ in order.indices {
            at += 1
            if at == order.count { at = 0; round += 1 }
            if up(order[at].id) { return true }
        }
        return false
    }
    /// Oublie ceux que la carte n'a plus ; si c'était leur tour, il passe au suivant.
    mutating func keep(_ there: (UUID) -> Bool) {
        let who = queue.first { there($0.id) }?.id
        order.removeAll { !there($0.id) }
        at = order.firstIndex { $0.id == who } ?? 0
    }
}

/// Ce qui s'est passé pendant la partie.
struct Journal {
    private(set) var lines: [(time: Date, text: String)] = []
    mutating func add(_ s: String) { lines.append((Date(), s)) }
    mutating func clear() { lines = [] }
    static func hour(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d) }
    var text: String { lines.map { Self.hour($0.time) + "  " + $0.text }.joined(separator: "\n") }
}

/// Petite touche plate : un choix, un cran, ou un dé.
private final class Chip: NSControl {
    enum Face { case text(String), die(Int), coin }
    var face: Face { didSet { needsDisplay = true } }
    var lit = false { didSet { needsDisplay = true; setAccessibilityValue(lit ? 1 : 0) } }
    private let act: () -> Void
    private var down = false { didSet { needsDisplay = true } }

    init(_ f: Face, _ name: String, _ help: String, _ act: @escaping () -> Void) {
        face = f; self.act = act
        super.init(frame: .zero)
        toolTip = help
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(name); setAccessibilityHelp(help)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { DispatchQueue.main.async(execute: act); return true }
    override func mouseDown(with e: NSEvent) { down = true }
    override func mouseDragged(with e: NSEvent) { down = bounds.contains(convert(e.locationInWindow, from: nil)) }
    override func mouseUp(with e: NSEvent) { if down { down = false; act() } }

    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        func center(_ s: String, _ size: CGFloat, _ col: NSColor, _ y: CGFloat) {
            let a: [NSAttributedString.Key: Any] = [.font: Theme.mono(size, bold: true), .foregroundColor: col], z = (s as NSString).size(withAttributes: a)
            (s as NSString).draw(at: NSPoint(x: bounds.midX - z.width / 2, y: y - z.height / 2), withAttributes: a)
        }
        if case .text(let s) = face {
            let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            (lit ? Theme.accent : NSColor(hex: down ? 0x1D1B19 : 0x2B2926)).setFill(); p.fill()
            NSColor(white: 1, alpha: 0.12).setStroke(); p.stroke()
            center(s, s.count < 3 ? 13 : 9, lit ? NSColor(hex: 0x171512) : Theme.cream, bounds.midY)
            return
        }
        let mid = CGPoint(x: bounds.midX, y: 23 + (down ? 2 : 0)), name: String, p: CGPath
        switch face {
        case .die(let n): p = Tray.shape(n, 19); name = n == 100 ? "d%" : "d\(n)"
        default: p = CGPath(ellipseIn: CGRect(x: -17, y: -17, width: 34, height: 34), transform: nil); name = "PILE/FACE"
        }
        c.saveGState()
        c.translateBy(x: mid.x, y: mid.y)
        c.setShadow(offset: CGSize(width: 0, height: down ? -1 : -3), blur: down ? 2 : 5, color: NSColor(white: 0, alpha: 0.7).cgColor)
        c.addPath(p); c.setFillColor(Theme.cream.cgColor); c.fillPath()
        c.setShadow(offset: .zero, blur: 0)
        c.addPath(p); c.clip()
        Renderer.weave(c, name, CGRect(x: -20, y: 7, width: 40, height: 14), Theme.accent, cell: 2)
        c.restoreGState()
        if case .die(let n) = face { center(n == 100 ? "%" : "\(n)", 12, NSColor(hex: 0x171512), mid.y + (n == 4 ? 3 : 0)) } else { center("½", 13, NSColor(hex: 0x171512), mid.y - 2) }
        center(name, 8.5, Theme.cream.withAlphaComponent(0.75), 51)
    }
}

/// L'écran du MJ, posé sous la carte : les dés, le combat, ce que voient les joueurs, le journal.
final class Deck: NSView {
    static let height: CGFloat = 172
    /// Un lancer libre : le dé, et l'avantage (+1), le désavantage (−1) ou rien.
    var cast: (Dice, Int) -> Void = { _, _ in }
    var coin: () -> Void = {}
    var pick: (UUID) -> Void = { _ in }
    var score: (UUID) -> Void = { _ in }
    var life: (UUID) -> Void = { _ in }

    let drawKey, openKey, bigKey, curtainKey, screenKey, fightKey, nextKey, endKey, keepKey: KeyCap
    private var dice: [Chip] = [], edges: [Chip] = [], steps: [Chip] = []
    private let line = Strip(), log = Lines()
    private(set) var count = 1, mod = 0, edge = 0

    init(_ w: MapWindow) {
        drawKey = KeyCap("dice.fill", "TIRER", "Tirer au sort parmi les enfants de l'idée, ou lancer le dé qui y est écrit (⌘R)", w, #selector(MapWindow.rollDice))
        openKey = KeyCap("person.2.fill", "DÉS VUS", "Montrer aussi les lancers aux joueurs", w, #selector(MapWindow.toggleOpenDice))
        screenKey = KeyCap("rectangle.on.rectangle", "JOUEURS", "Ouvrir ou fermer la vue des joueurs (⌥⌘J)", w, #selector(MapWindow.togglePlayers))
        bigKey = KeyCap("arrow.up.left.and.arrow.down.right", "EN GRAND", "Montrer cette idée en grand aux joueurs (⇧⌘M)", w, #selector(MapWindow.showBig))
        curtainKey = KeyCap("rectangle.fill", "RIDEAU", "Cacher tout l'écran des joueurs, ou le rouvrir (⇧⌘B)", w, #selector(MapWindow.toggleCurtain))
        fightKey = KeyCap("person.3.fill", "COMBAT", "Faire entrer en combat les idées choisies, ou les enfants de l'idée : d20 + attribut Init", w, #selector(MapWindow.enterCombat))
        nextKey = KeyCap("arrow.right", "SUIVANT", "Au tour du suivant encore debout (⇧⌘T)", w, #selector(MapWindow.nextTurn))
        endKey = KeyCap("flag.fill", "FIN", "Finir le combat", w, #selector(MapWindow.endCombat))
        keepKey = KeyCap("tray.and.arrow.down.fill", "RANGER", "Ranger le journal dans la carte, voilé, et en commencer un neuf", w, #selector(MapWindow.keepJournal))
        super.init(frame: .zero)
        for n in [4, 6, 8, 10, 12, 20, 100] {
            dice.append(Chip(.die(n), "Lancer d\(n)", "Lancer d\(n), avec le nombre, le bonus et l'avantage réglés dessous") { [weak self] in
                guard let self else { return }
                self.cast(Dice(count: self.edge == 0 ? self.count : 1, sides: n, mod: self.mod), self.edge)
            })
        }
        dice.append(Chip(.coin, "Pile ou face", "Pile ou face ; départage deux idées choisies, ou deux enfants (⇧⌘R)") { [weak self] in self?.coin() })
        steps = [
            Chip(.text("−"), "Un dé de moins", "Un dé de moins") { [weak self] in self?.change { $0.count = max(1, $0.count - 1) } },
            Chip(.text("+"), "Un dé de plus", "Un dé de plus") { [weak self] in self?.change { $0.count = min(20, $0.count + 1); $0.edge = 0 } },
            Chip(.text("−"), "Bonus moins un", "Baisser le bonus") { [weak self] in self?.change { $0.mod = max(-99, $0.mod - 1) } },
            Chip(.text("+"), "Bonus plus un", "Monter le bonus") { [weak self] in self?.change { $0.mod = min(99, $0.mod + 1) } },
        ]
        edges = [(-1, "DÉSAV.", "Désavantage : deux dés, on garde le plus bas"), (1, "AVANT.", "Avantage : deux dés, on garde le plus haut")].map { e in
            Chip(.text(e.1), e.2, e.2) { [weak self] in self?.change { $0.edge = $0.edge == e.0 ? 0 : e.0; if $0.edge != 0 { $0.count = 1 } } }
        }
        line.pick = { [weak self] in self?.pick($0) }; line.score = { [weak self] in self?.score($0) }; line.life = { [weak self] in self?.life($0) }
        (dice as [NSView] + steps + edges + keys + [line, log]).forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    private var keys: [KeyCap] { [drawKey, openKey, screenKey, bigKey, curtainKey, fightKey, nextKey, endKey, keepKey] }

    private func change(_ f: (Deck) -> Void) {
        f(self)
        edges[0].lit = edge < 0; edges[1].lit = edge > 0
        needsDisplay = true
    }

    func update(_ fight: Combat?, _ map: MindMap, _ j: Journal) {
        line.fight = fight; line.map = map; line.needsDisplay = true
        nextKey.isEnabled = fight != nil; endKey.isEnabled = fight != nil; keepKey.isEnabled = !j.lines.isEmpty
        log.lines = j.lines.suffix(6).reversed().map { Journal.hour($0.time) + " " + $0.text }
        needsDisplay = true
        line.setAccessibilityLabel(fight.map { f in "Combat, tour \(f.round) : " + f.queue.compactMap { map.root.find($0.id)?.text }.joined(separator: ", ") } ?? "Aucun combat")
    }

    private static let left: CGFloat = 404
    private var right: CGFloat { bounds.width - 226 }
    override func layout() {
        super.layout()
        for (k, d) in dice.enumerated() { d.frame = NSRect(x: 14 + CGFloat(k) * 46, y: 24, width: k == 7 ? 58 : 44, height: 58) }
        for (k, x) in [14, 72, 104, 170].enumerated() { steps[k].frame = NSRect(x: CGFloat(x), y: 90, width: 24, height: 24) }
        edges[0].frame = NSRect(x: 214, y: 90, width: 70, height: 24); edges[1].frame = NSRect(x: 288, y: 90, width: 70, height: 24)
        func row(_ k: [KeyCap], _ x0: CGFloat) { var x = x0; for i in k { let s = i.intrinsicContentSize; i.frame = NSRect(x: x, y: 122, width: s.width, height: s.height); x += s.width + 5 } }
        row([drawKey, openKey, screenKey, bigKey, curtainKey], 14)
        row([fightKey, nextKey, endKey], Self.left)
        row([keepKey], right + 10)
        line.frame = NSRect(x: Self.left, y: 24, width: max(0, right - Self.left - 14), height: 92)
        log.frame = NSRect(x: right + 10, y: 24, width: 204, height: 92)
    }

    override func draw(_ r: NSRect) {
        NSGradient(starting: NSColor(hex: 0x22201D), ending: NSColor(hex: 0x131210))!.draw(in: bounds, angle: 90)
        Theme.accent.withAlphaComponent(0.55).setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSColor(white: 1, alpha: 0.08).setFill()
        for x in [Self.left - 12, right] { NSRect(x: x, y: 12, width: 1, height: bounds.height - 24).fill() }
        func title(_ s: String, _ x: CGFloat) { (s as NSString).draw(at: NSPoint(x: x, y: 8), withAttributes: [.font: Theme.mono(9, bold: true), .foregroundColor: Theme.accent, .kern: 3]) }
        title("DÉS", 14); title(line.fight.map { "COMBAT · TOUR \($0.round)" } ?? "COMBAT", Self.left); title("JOURNAL", right + 10)
        func value(_ s: String, _ x: CGFloat, _ w: CGFloat) {
            let a: [NSAttributedString.Key: Any] = [.font: Theme.mono(11, bold: true), .foregroundColor: Theme.cream], z = (s as NSString).size(withAttributes: a)
            (s as NSString).draw(at: NSPoint(x: x + (w - z.width) / 2, y: 102 - z.height / 2), withAttributes: a)
        }
        value("×\(edge == 0 ? count : 2)", 38, 34); value(mod < 0 ? "−\(-mod)" : "+\(mod)", 128, 42)
    }

    /// Le journal, le plus récent en haut.
    private final class Lines: NSView {
        var lines: [String] = [] { didSet { needsDisplay = true; setAccessibilityLabel(lines.isEmpty ? "Journal vide" : lines.joined(separator: "\n")); toolTip = lines.joined(separator: "\n") } }
        override var isFlipped: Bool { true }
        override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(true); setAccessibilityRole(.staticText) }
        required init?(coder: NSCoder) { fatalError() }
        override func draw(_ r: NSRect) {
            let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
            for (k, l) in (lines.isEmpty ? ["Rien pour l'instant."] : lines).enumerated() {
                (l as NSString).draw(in: NSRect(x: 0, y: CGFloat(k) * 15, width: bounds.width, height: 15), withAttributes: [.font: Theme.mono(10), .foregroundColor: Theme.cream.withAlphaComponent(k == 0 && !lines.isEmpty ? 1 : 0.55), .paragraphStyle: cut])
            }
        }
    }

    /// La file du combat : une fiche par combattant, celui qui joue en premier.
    private final class Strip: NSView {
        var fight: Combat?, map = MindMap(root: Idea(""))
        var pick: (UUID) -> Void = { _ in }, score: (UUID) -> Void = { _ in }, life: (UUID) -> Void = { _ in }
        static let wide: CGFloat = 116
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override init(frame: NSRect) {
            super.init(frame: frame)
            setAccessibilityElement(true); setAccessibilityRole(.staticText)
            toolTip = "Cliquer un combattant va à son idée ; son initiative ou ses points se changent d'un clic"
        }
        required init?(coder: NSCoder) { fatalError() }
        private var cards: [(f: Combat.Fighter, idea: Idea, box: NSRect)] {
            (fight?.queue ?? []).compactMap { f in map.root.find(f.id).map { (f, $0) } }.enumerated()
                .map { k, x in (x.0, x.1, NSRect(x: CGFloat(k) * (Self.wide + 6), y: 0, width: Self.wide, height: 88)) }.filter { $0.box.maxX <= bounds.width }
        }
        override func mouseDown(with e: NSEvent) {
            let p = convert(e.locationInWindow, from: nil)
            guard let k = cards.first(where: { $0.box.contains(p) }) else { return }
            if p.y < 30, p.x < k.box.minX + 40 { score(k.f.id) } else if p.y > 58, Combat.life(k.idea) != nil { life(k.f.id) } else { pick(k.f.id) }
        }
        override func draw(_ r: NSRect) {
            let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
            func put(_ s: String, _ b: NSRect, _ size: CGFloat, _ c: NSColor, bold: Bool = true) { (s as NSString).draw(in: b, withAttributes: [.font: Theme.mono(size, bold: bold), .foregroundColor: c, .paragraphStyle: cut]) }
            guard let fight else {
                (("Choisis des idées, ou celle qui contient les combattants,\npuis COMBAT. « Init : +3 » donne un bonus, « PV : 12/12 »\nune jauge.") as NSString).draw(in: bounds, withAttributes: [.font: Theme.mono(10.5), .foregroundColor: Theme.cream.withAlphaComponent(0.6)])
                return
            }
            let list = cards
            for (k, x) in list.enumerated() {
                let on = k == 0, down = Combat.isDown(x.idea), ink = on ? NSColor(hex: 0x171512) : Theme.cream.withAlphaComponent(down ? 0.4 : 1), b = x.box
                let p = NSBezierPath(roundedRect: b.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
                (on ? Theme.accent : NSColor(hex: 0x2B2926)).setFill(); p.fill()
                NSColor(white: 1, alpha: 0.14).setStroke(); p.stroke()
                put("\(x.f.score)", NSRect(x: b.minX + 9, y: 8, width: 36, height: 22), 16, ink)
                if on || down { put(down ? "À TERRE" : "JOUE", NSRect(x: b.minX + 52, y: 12, width: b.width - 58, height: 14), 9, ink) }
                put(x.idea.text.components(separatedBy: .newlines).joined(separator: " "), NSRect(x: b.minX + 9, y: 36, width: b.width - 16, height: 16), 11, ink)
                if let l = Combat.life(x.idea), let g = Gauge(x.idea.attributes[l].value) {
                    put("\(x.idea.attributes[l].name) \(g.now)/\(g.top)", NSRect(x: b.minX + 9, y: 58, width: b.width - 16, height: 14), 9.5, ink)
                    let bar = NSRect(x: b.minX + 9, y: 74, width: b.width - 18, height: 5)
                    ink.withAlphaComponent(0.25).setFill(); bar.fill()
                    ink.setFill(); NSRect(x: bar.minX, y: bar.minY, width: bar.width * CGFloat(g.now) / CGFloat(g.top), height: 5).fill()
                }
            }
            let more = fight.order.count - list.count
            if more > 0, let l = list.last, l.box.maxX + 24 <= bounds.width { put("+\(more)", NSRect(x: l.box.maxX + 6, y: 36, width: 40, height: 16), 11, Theme.cream) }
        }
    }
}
