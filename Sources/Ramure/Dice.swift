import AppKit

/// « 2d6+3 », « d20 », « d% ».
struct Dice: Equatable {
    var count: Int, sides: Int, mod: Int
    var low: Int { count + mod }
    var high: Int { count * sides + mod }
    var text: String { (count > 1 ? "\(count)" : "") + "d\(sides)" + (mod == 0 ? "" : mod > 0 ? "+\(mod)" : "−\(-mod)") }

    private static let form = try! NSRegularExpression(pattern: "(?<![\\p{L}\\d])(\\d{0,2})d(\\d{1,4}|%)(?:\\s*([+\\-−])\\s*(\\d{1,3}))?(?![\\p{L}\\d])", options: .caseInsensitive)

    /// Le premier dé écrit dans un texte.
    static func find(_ s: String) -> Dice? {
        let n = s as NSString
        guard let m = form.firstMatch(in: s, range: NSRange(location: 0, length: n.length)) else { return nil }
        func g(_ k: Int) -> String { m.range(at: k).location == NSNotFound ? "" : n.substring(with: m.range(at: k)) }
        let c = g(1).isEmpty ? 1 : Int(g(1)) ?? 0, f = g(2) == "%" ? 100 : Int(g(2)) ?? 0, a = Int(g(4)) ?? 0
        guard c > 0, (2...1000).contains(f) else { return nil }
        return Dice(count: c, sides: f, mod: g(3).isEmpty ? 0 : g(3) == "+" ? a : -a)
    }

    func roll<G: RandomNumberGenerator>(_ g: inout G) -> [Int] { (0..<count).map { _ in Int.random(in: 1...sides, using: &g) } }
}

/// Un lancer, et l'idée qu'il désigne s'il y en a une.
struct Throw {
    var dice: Dice, faces: [Int], target: UUID? = nil
    /// Avantage (1) : on garde le meilleur dé. Désavantage (−1) : le moins bon.
    var edge = 0
    /// Une pièce : 1 pile, 2 face.
    var coin = false
    var total: Int { edge > 0 ? (faces.max() ?? 0) + dice.mod : edge < 0 ? (faces.min() ?? 0) + dice.mod : faces.reduce(dice.mod, +) }
    static func side(_ n: Int) -> String { n == 1 ? "Pile" : "Face" }
    var title: String { coin ? "Pile ou face" : dice.text + (edge > 0 ? " avantage" : edge < 0 ? " désavantage" : "") }
    func line(_ name: String) -> String { (coin ? Self.side(total) : "\(title) → \(total)") + (name.isEmpty ? "" : coin ? " → \(name)" : "  \(name)") }
    /// Le détail, quand le total ne suffit pas à le retrouver.
    var detail: String { faces.count == 1 && dice.mod == 0 ? "" : faces.map(String.init).joined(separator: edge == 0 ? " + " : " ou ") + (dice.mod == 0 ? "" : dice.mod > 0 ? " + \(dice.mod)" : " − \(-dice.mod)") }

    private static let range = try! NSRegularExpression(pattern: "^\\s*(\\d{1,3})(?:\\s*(?:-|–|—|à)\\s*(\\d{1,3}))?(?=\\D|$)")

    /// Table aléatoire : « 1-3 : gobelins », « 4 : ogre »… Seulement si les nombres se suivent sans trou.
    static func ranges(_ kids: [Idea]) -> [ClosedRange<Int>]? {
        guard kids.count > 1 else { return nil }
        var out: [ClosedRange<Int>] = []
        for k in kids {
            let n = k.text as NSString
            guard let m = range.firstMatch(in: k.text, range: NSRange(location: 0, length: n.length)) else { return nil }
            // Sur une table en d100, « 00 » se lit 100.
            func v(_ r: NSRange) -> Int { let s = n.substring(with: r); return s == "00" ? 100 : Int(s) ?? 0 }
            let a = v(m.range(at: 1)), b = m.range(at: 2).location == NSNotFound ? a : v(m.range(at: 2))
            guard a <= b, out.last.map({ a == $0.upperBound + 1 }) ?? true else { return nil }
            out.append(a...b)
        }
        return out
    }

    /// Un lancer libre, sans idée derrière.
    static func free<G: RandomNumberGenerator>(_ d: Dice, edge: Int, _ g: inout G) -> Throw {
        guard edge != 0 else { return Throw(dice: d, faces: d.roll(&g)) }
        let two = Dice(count: 2, sides: d.sides, mod: d.mod)
        return Throw(dice: Dice(count: 1, sides: d.sides, mod: d.mod), faces: two.roll(&g), edge: edge)
    }

    /// Pile ou face. Pile désigne la première idée, face la seconde.
    static func flip<G: RandomNumberGenerator>(_ two: [Idea], _ g: inout G) -> Throw {
        let n = Int.random(in: 1...2, using: &g)
        return Throw(dice: Dice(count: 1, sides: 2, mod: 0), faces: [n], target: two.count == 2 ? two[n - 1].id : nil, coin: true)
    }

    /// Tire une idée parmi les enfants ; sans enfant, lance le dé écrit dans l'idée, sinon un d20.
    /// Une idée marquée « fait » est déjà sortie : elle ne revient pas. Nul si tout est sorti.
    static func from<G: RandomNumberGenerator>(_ i: Idea, _ g: inout G) -> Throw? {
        // Le résumé d'une accolade conclut un choix, il n'en est pas un.
        var i = i
        i.children.removeAll { !$0.gathers.isEmpty }
        let written = Dice.find(i.text) ?? Dice.find(i.detail)
        guard !i.children.isEmpty else {
            let d = written ?? Dice(count: 1, sides: 20, mod: 0)
            return Throw(dice: d, faces: d.roll(&g), target: nil)
        }
        let free = i.children.filter { !$0.done }
        guard !free.isEmpty else { return nil }
        if let r = ranges(i.children), let low = r.first?.lowerBound, let high = r.last?.upperBound {
            let d = written.flatMap { $0.low == low && $0.high == high ? $0 : nil } ?? (low == 1 && high > 1 ? Dice(count: 1, sides: high, mod: 0) : nil)
            if let d {
                for _ in 0..<5000 {
                    let t = Throw(dice: d, faces: d.roll(&g), target: nil)
                    if let k = r.firstIndex(where: { $0.contains(t.total) }), !i.children[k].done { return Throw(dice: d, faces: t.faces, target: i.children[k].id) }
                }
            }
        }
        return among(free, &g)
    }

    /// Chances égales, ou selon l'attribut « poids ». Entre deux idées à égalité, une pièce suffit.
    static func among<G: RandomNumberGenerator>(_ free: [Idea], _ g: inout G) -> Throw? {
        let w = free.map { k in k.attributes.first { $0.name.lowercased() == "poids" }.flatMap { Int($0.value) }.map { min(100, max(0, $0)) } ?? 1 }
        if w == [1, 1] { return flip(free, &g) }
        let sum = w.reduce(0, +)
        guard sum > 0 else { return nil }
        let n = Int.random(in: 1...sum, using: &g)
        var left = n, k = 0
        while left > w[k] { left -= w[k]; k += 1 }
        return Throw(dice: Dice(count: 1, sides: sum, mod: 0), faces: [n], target: free[k].id)
    }
}

/// Jauge écrite dans un attribut : « PV : 12/20 ».
struct Gauge: Equatable, Hashable {
    var now: Int, top: Int
    init?(_ s: String) {
        let p = s.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard p.count == 2, p.allSatisfy({ !$0.isEmpty && $0.count < 5 && $0.allSatisfy { ("0"..."9").contains($0) } }), let a = Int(p[0]), let b = Int(p[1]), b > 0, a <= b else { return nil }
        now = a; top = b
    }
    func moved(_ d: Int) -> String { "\(min(top, max(0, now + d)))/\(top)" }
    /// « -5 » retire, « +3 » ajoute, « 8 » fixe.
    func told(_ s: String) -> String? {
        let t = s.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: " ", with: "")
        guard let n = Int(t), abs(n) < 100_000 else { return nil }
        return moved(t.hasPrefix("-") || t.hasPrefix("+") ? n : n - now)
    }
}

/// La piste de dés : un dé qui roule dans un coin, puis son résultat et les derniers lancers. Le MJ seul la voit.
final class Tray: NSView {
    private var now: (t: Throw, name: String)?, past: [String] = []
    private var timer: Timer?, hide: Timer?, spin = 0.0, face = 1
    private var note = ""
    static let size = NSSize(width: 320, height: 150)

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        toolTip = "Cliquer pour ranger le dé"
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func mouseDown(with e: NSEvent) { put(away: true) }

    private func put(away: Bool) { hide?.invalidate(); if away { isHidden = true } else { hide = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in self?.isHidden = true } } }

    func close() { timer?.invalidate(); hide?.invalidate() }

    func say(_ s: String) {
        guard timer == nil else { return }
        now = nil; note = s; isHidden = false; needsDisplay = true
        setAccessibilityLabel(s)
        put(away: false)
    }

    /// Fait rouler le dé puis appelle `done`. Un lancer à la fois.
    func roll(_ t: Throw, name: String, done: @escaping () -> Void = {}) {
        guard timer == nil else { return }
        if let n = now { past.insert(n.t.line(n.name), at: 0); past = Array(past.prefix(3)) }
        now = (t, name); note = ""; isHidden = false; hide?.invalidate()
        let land = { [weak self] in
            guard let self else { return }
            self.timer?.invalidate(); self.timer = nil
            self.spin = 0; self.face = t.total; self.needsDisplay = true
            let s = t.line(name)
            self.setAccessibilityLabel(s)
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
            self.put(away: false)
            done()
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { land(); return }
        let start = CACurrentMediaTime()
        timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let x = (CACurrentMediaTime() - start) / 0.75
            guard x < 1 else { land(); return }
            self.spin = (1 - x) * (1 - x) * 11
            self.face = Int.random(in: t.dice.low...max(t.dice.low, t.dice.high))
            self.needsDisplay = true
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    var rolling: Bool { timer != nil }

    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let b = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        NSColor(hex: 0x141311, 0.96).setFill(); b.fill()
        NSColor(hex: 0x484848).setStroke(); b.stroke()
        let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail
        func put(_ s: String, _ y: CGFloat, _ x: CGFloat, _ size: CGFloat, _ col: NSColor, bold: Bool = false, h: CGFloat? = nil) {
            (s as NSString).draw(in: NSRect(x: x, y: y, width: bounds.width - x - 12, height: h ?? size * 1.5), withAttributes: [.font: Theme.mono(size, bold: bold), .foregroundColor: col, .paragraphStyle: cut])
        }
        guard let (t, name) = now else { put(note, 64, 18, 12, Theme.cream, bold: true); return }
        let mid = CGPoint(x: 56, y: 54), rolling = timer != nil
        c.saveGState()
        c.translateBy(x: mid.x + CGFloat(sin(spin * 1.7)) * 8, y: mid.y - abs(CGFloat(sin(spin * 1.3))) * 10)
        // Une pièce tourne sur elle-même, un dé roule.
        if t.coin { c.scaleBy(x: 1, y: max(0.12, abs(CGFloat(cos(spin * 2.2))))) } else { c.rotate(by: CGFloat(spin)) }
        let p = t.coin ? CGPath(ellipseIn: CGRect(x: -38, y: -38, width: 76, height: 76), transform: nil) : Self.shape(t.dice.sides, 38)
        c.setShadow(offset: CGSize(width: 0, height: -4), blur: 9, color: NSColor(white: 0, alpha: 0.6).cgColor)
        c.addPath(p); c.setFillColor(Theme.accent.cgColor); c.fillPath()
        c.setShadow(offset: .zero, blur: 0)
        c.addPath(p); c.clip()
        Renderer.weave(c, t.coin ? Throw.side(face) : t.dice.text, CGRect(x: -38, y: 14, width: 76, height: 26), NSColor(hex: 0xC2540A))
        c.restoreGState()
        let s = (t.coin ? Throw.side(face).uppercased() : "\(face)") as NSString, a: [NSAttributedString.Key: Any] = [.font: Theme.mono(t.coin ? 15 : face > 999 ? 15 : face > 99 ? 18 : 24, bold: true), .foregroundColor: NSColor(hex: 0x171512)], z = s.size(withAttributes: a)
        // Pièce sur la tranche : rien à lire.
        if !t.coin || abs(cos(spin * 2.2)) > 0.6 { s.draw(at: NSPoint(x: mid.x - z.width / 2, y: mid.y - z.height / 2), withAttributes: a) }

        put(t.title + (rolling || t.detail.isEmpty ? "" : " = " + t.detail), 18, 108, 11, Theme.accent, bold: true)
        put(rolling ? "…" : name.isEmpty ? (t.coin ? Throw.side(t.total) : "\(t.total)") : name, 36, 108, name.isEmpty ? 24 : 14, Theme.cream, bold: true, h: 44)
        for (k, l) in past.enumerated() { put(l, 101 + CGFloat(k) * 14, 18, 9.5, Theme.cream.withAlphaComponent(0.55 - CGFloat(k) * 0.13)) }
    }

    /// Silhouette du dé selon son nombre de faces.
    static func shape(_ sides: Int, _ r: CGFloat) -> CGPath {
        let n: Int, turn: CGFloat
        switch sides {
        case ...4: (n, turn) = (3, -.pi / 2)
        case 6: (n, turn) = (4, .pi / 4)
        case 8, 10, 100: (n, turn) = (4, 0)
        case 12: (n, turn) = (5, -.pi / 2)
        default: (n, turn) = (6, -.pi / 2)
        }
        let p = CGMutablePath()
        p.addLines(between: (0..<n).map { let a = turn + CGFloat($0) * 2 * .pi / CGFloat(n); return CGPoint(x: cos(a) * r, y: sin(a) * r + (n == 3 ? 6 : 0)) })
        p.closeSubpath()
        return p
    }
}
