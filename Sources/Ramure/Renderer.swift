import AppKit

/// Dessine la carte. Le même code sert à l'écran, au PDF et au PNG.
struct Renderer {
    // MARK: mesures

    struct Style {
        var size: CGFloat, bold: Bool, padX: CGFloat, padY: CGFloat, strip: CGFloat, maxText: CGFloat
        static func at(_ depth: Int) -> Style {
            switch depth {
            case 0: return Style(size: 17, bold: true, padX: 18, padY: 17, strip: 18, maxText: 300)
            case 1: return Style(size: 13, bold: true, padX: 13, padY: 10, strip: 12, maxText: 250)
            case 2: return Style(size: 12, bold: false, padX: 11, padY: 7, strip: 0, maxText: 270)
            default: return Style(size: 11.5, bold: false, padX: 8, padY: 4, strip: 0, maxText: 290)
            }
        }
    }

    /// Où tombe chaque morceau d'une idée, depuis le coin haut gauche de son cadre (sans la bande tramée).
    struct Parts { var size = CGSize.zero, picture = CGRect.zero, marks = CGPoint.zero, text = CGRect.zero, detail = CGRect.zero, table = CGRect.zero, trail = CGPoint.zero, wave = CGRect.zero, rows: [Row] = [], canon = CGRect.zero, jacks: [Plug] = [] }
    /// Une ligne d'attribut, et sa jauge si sa valeur en est une.
    struct Row { var index: Int, text: CGRect, gauge: CGRect? }
    /// Une prise : son œillet, et la place de son nom.
    struct Plug { var jack: Jack, hole: CGPoint, name: CGRect }
    private struct Key: Hashable {
        var text, detail: String, level: Int, icons: Int, lamp, note, link: Bool, look: Look, picture: Picture?, table: [Attribute], time: Double?, sound, canon: Bool
    }
    private static var cache: [Key: Parts] = [:]

    static func fontSize(_ i: Idea, _ depth: Int) -> CGFloat { CGFloat(i.look.size ?? Double(Style.at(depth).size)) }

    static func attributes(_ i: Idea, _ depth: Int, color: NSColor, scale: CGFloat = 1, small: Bool = false) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 2 * scale
        let size = small ? max(8, fontSize(i, depth) * 0.82) : fontSize(i, depth)
        let bold = !small && (i.look.bold ?? Style.at(depth).bold), italic = !small && i.look.italic == true
        let name = bold ? (italic ? "Menlo-BoldItalic" : "Menlo-Bold") : (italic ? "Menlo-Italic" : "Menlo-Regular")
        var a: [NSAttributedString.Key: Any] = [.font: NSFont(name: name, size: size * scale) ?? Theme.mono(size * scale, bold: bold), .foregroundColor: color, .paragraphStyle: p]
        if i.done, !small { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    private static func line(_ t: Attribute) -> String { t.name.isEmpty ? t.value : "\(t.name) : \(t.value)" }
    private static func placeholder(_ i: Idea) -> String { i.text.isEmpty && i.picture == nil ? "Idée" : i.text }

    /// La bande tramée n'habille que les boîtiers du centre et des branches principales.
    static func strip(_ i: Idea, _ depth: Int) -> CGFloat { i.look.shape == nil ? Style.at(depth).strip : 0 }

    static func parts(_ i: Idea, _ depth: Int) -> Parts {
        let key = Key(text: i.text, detail: i.detail, level: min(depth, 3), icons: i.icons.count, lamp: i.lamp, note: !i.note.isEmpty,
                      link: !i.link.isEmpty, look: Look(shape: i.look.shape, bold: i.look.bold, italic: i.look.italic, size: i.look.size), picture: i.picture, table: i.attributes, time: i.time, sound: i.sound != nil, canon: i.canon != nil)
        if let p = cache[key] { return p }
        if cache.count > 20000 { cache.removeAll() }
        let st = Style.at(depth)
        func measure(_ s: String, small: Bool) -> CGSize {
            guard !s.isEmpty else { return .zero }
            let r = (s as NSString).boundingRect(with: CGSize(width: st.maxText, height: 100000), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                 attributes: attributes(i, depth, color: .black, small: small)).size
            return CGSize(width: ceil(r.width) + 1, height: ceil(r.height))
        }
        var t = measure(placeholder(i), small: false)
        t.width = max(t.width, 14)
        t.height = max(t.height, i.picture == nil ? 14 : 2)
        if i.text.hasSuffix("\n") { t.height += fontSize(i, depth) * 1.3 }
        let d = measure(i.detail, small: true)
        var a = CGSize.zero, rows: [Row] = []
        for (k, t) in i.attributes.enumerated() where Patch.side(t) == nil {
            let s = measure(line(t), small: true), g = Gauge(t.value) == nil ? nil : CGRect(x: s.width + 8, y: a.height + s.height / 2 - 4.5, width: 64, height: 9)
            rows.append(Row(index: k, text: CGRect(x: 0, y: a.height, width: s.width, height: s.height), gauge: g))
            a = CGSize(width: max(a.width, s.width + (g == nil ? 0 : 72)), height: a.height + s.height + 2)
        }
        // Les prises : entrées à gauche, sorties à droite, comme sur une façade.
        let jacks = Patch.jacks(i), names = jacks.map { measure($0.name, small: true) }, pitch = max(16, (names.map(\.height).max() ?? 0) + 4)
        func wide(_ out: Bool) -> CGFloat { zip(jacks, names).filter { $0.0.out == out }.map { $0.1.width + 20 }.max() ?? 0 }
        let bay = CGSize(width: wide(false) + wide(true) + (wide(false) > 0 && wide(true) > 0 ? 16 : 0), height: pitch * CGFloat(max(jacks.filter(\.out).count, jacks.filter { !$0.out }.count)))
        let round: CGFloat = i.look.shape == .capsule || i.look.shape == .hexagon ? 9 : 0
        let boxed = i.look.shape != nil && i.look.shape != .bare || i.look.fill != nil
        let padX = max(st.padX, boxed ? 10 : 0) + round, padY = max(st.padY, boxed ? 6 : 0)
        let lead: CGFloat = (i.lamp ? 17 : 0) + CGFloat(i.icons.count) * 18
        let trail: CGFloat = (i.note.isEmpty ? 0 : 18) + (i.link.isEmpty ? 0 : 18) + (i.time.map { chipWidth($0) + 5 } ?? 0) + (i.canon == nil ? 0 : 19)
        let row = max(t.height, lead + trail > 0 ? 16 : 0), pw = CGFloat(i.picture?.width ?? 0), ph = CGFloat(i.picture?.height ?? 0)
        let inner = max(lead + t.width + trail, d.width, a.width, bay.width, pw, i.sound == nil ? 0 : 150)
        var p = Parts(), y = padY
        if i.picture != nil { p.picture = CGRect(x: padX + (inner - pw) / 2, y: y, width: pw, height: ph); y += ph + 5 }
        p.marks = CGPoint(x: padX, y: y + row / 2)
        p.text = CGRect(x: padX + lead, y: y + (row - t.height) / 2, width: t.width, height: t.height)
        p.trail = CGPoint(x: padX + lead + t.width + 4, y: y + row / 2)
        p.canon = CGRect(x: p.trail.x + trail - 17, y: y + row / 2 - 7, width: 14, height: 14)
        y += row
        if i.sound != nil { p.wave = CGRect(x: padX, y: y + 5, width: inner, height: 20); y += 25 }
        if d.height > 0 { p.detail = CGRect(x: padX, y: y + 3, width: d.width, height: d.height); y += d.height + 3 }
        if a.height > 0 { p.table = CGRect(x: padX, y: y + 6, width: a.width, height: a.height); p.rows = rows; y += a.height + 6 }
        if !jacks.isEmpty {
            y += 7
            var n = [false: 0, true: 0]
            for (j, s) in zip(jacks, names) {
                let mid = y + (CGFloat(n[j.out]!) + 0.5) * pitch, x = j.out ? padX + inner - 6 : padX + 6
                n[j.out]! += 1
                p.jacks.append(Plug(jack: j, hole: CGPoint(x: x, y: mid), name: CGRect(x: j.out ? x - 11 - s.width : x + 11, y: mid - s.height / 2, width: s.width, height: s.height)))
            }
            y += bay.height
        }
        p.size = CGSize(width: inner + padX * 2 + strip(i, depth) * (depth == 0 ? 2 : 1), height: y + padY)
        cache[key] = p
        return p
    }

    static func size(_ i: Idea, _ depth: Int) -> CGSize { parts(i, depth).size }

    private static func shift(_ n: Placed, _ f: CGRect) -> CGPoint {
        CGPoint(x: f.minX + (n.depth == 0 || n.side > 0 ? strip(n.idea, n.depth) : 0), y: f.minY)
    }
    static func textRect(_ n: Placed, _ f: CGRect) -> CGRect { let o = shift(n, f); return parts(n.idea, n.depth).text.offsetBy(dx: o.x, dy: o.y) }
    static func pictureRect(_ n: Placed, _ f: CGRect) -> CGRect { let o = shift(n, f); return parts(n.idea, n.depth).picture.offsetBy(dx: o.x, dy: o.y) }
    /// Poignée pour agrandir l'image, au coin bas droit.
    static func gripRect(_ n: Placed, _ f: CGRect) -> CGRect { let r = pictureRect(n, f); return CGRect(x: r.maxX - 9, y: r.maxY - 9, width: 14, height: 14) }
    static func linkRect(_ n: Placed, _ f: CGRect) -> CGRect {
        let o = shift(n, f), t = parts(n.idea, n.depth).trail
        return CGRect(x: o.x + t.x, y: o.y + t.y - 8, width: 16, height: 16)
    }
    static func noteRect(_ n: Placed, _ f: CGRect) -> CGRect {
        linkRect(n, f).offsetBy(dx: n.idea.link.isEmpty ? 0 : 18, dy: 0)
    }

    static func waveRect(_ n: Placed, _ f: CGRect) -> CGRect { let o = shift(n, f); return parts(n.idea, n.depth).wave.offsetBy(dx: o.x, dy: o.y) }
    /// L'attribut dont la jauge est sous `m`, et le sens du clic : moitié gauche −1, moitié droite +1.
    static func gauge(at m: CGPoint, _ n: Placed, _ f: CGRect) -> (index: Int, step: Int)? {
        let p = parts(n.idea, n.depth), o = shift(n, f)
        for (k, r) in p.rows.enumerated() {
            guard let g = r.gauge?.offsetBy(dx: o.x + p.table.minX, dy: o.y + p.table.minY), g.insetBy(dx: -2, dy: -3).contains(m) else { continue }
            return (p.rows[k].index, m.x < g.midX ? -1 : 1)
        }
        return nil
    }
    static func canonRect(_ n: Placed, _ f: CGRect) -> CGRect { let o = shift(n, f); return parts(n.idea, n.depth).canon.offsetBy(dx: o.x, dy: o.y) }
    static func hole(_ j: Jack, _ n: Placed, _ f: CGRect) -> CGPoint? {
        let o = shift(n, f)
        return parts(n.idea, n.depth).jacks.first { $0.jack == j }.map { CGPoint(x: $0.hole.x + o.x, y: $0.hole.y + o.y) }
    }
    /// La prise sous `m`, œillet ou nom.
    static func jack(at m: CGPoint, _ n: Placed, _ f: CGRect) -> Jack? {
        let o = shift(n, f), q = CGPoint(x: m.x - o.x, y: m.y - o.y)
        return parts(n.idea, n.depth).jacks.first { $0.name.union(CGRect(x: $0.hole.x - 8, y: $0.hole.y - 8, width: 16, height: 16)).contains(q) }?.jack
    }
    private static let chipType: [NSAttributedString.Key: Any] = [.font: Theme.mono(9.5, bold: true)]
    private static func chipWidth(_ s: Double) -> CGFloat { ceil((Clock.text(s) as NSString).size(withAttributes: chipType).width) + 9 }

    /// Le fond derrière le texte, s'il y en a un.
    static func ground(_ n: Placed, _ pal: Palette) -> NSColor? {
        if let c = n.idea.look.fill.flatMap({ NSColor(css: $0) }) { return c }
        switch n.idea.look.shape {
        case nil: return n.depth < 2 ? pal.box : n.depth == 2 ? pal.card : nil
        case .bare: return nil
        default: return pal.card
        }
    }

    /// La couleur demandée si elle se lit sur ce fond, sinon noir ou crème.
    static func ink(_ n: Placed, _ pal: Palette) -> NSColor {
        let g = ground(n, pal) ?? pal.paper
        if let c = n.idea.look.ink.flatMap({ NSColor(css: $0) }), c.contrast(g) > 1.7 { return c }
        return g.luminance > 0.3 ? NSColor(hex: 0x171512) : NSColor(hex: 0xF3EEE3)
    }

    /// Pastille au bout d'une idée : + pour ajouter, − ou un nombre pour replier et déplier.
    static func knobRect(_ n: Placed, _ f: CGRect) -> CGRect {
        let o = n.out(f), w: CGFloat = n.hidden > 0 ? CGFloat(String(n.hidden).count) * 7 + 13 : 18
        return CGRect(x: n.side > 0 ? o.x + 5 : o.x - 5 - w, y: o.y - 9, width: w, height: 18)
    }

    // MARK: dessin

    var layout: Layout
    var palette = Palette.day
    var frames: [UUID: CGRect] = [:]
    var fades: [UUID: CGFloat] = [:]
    var arrowFades: [UUID: CGFloat] = [:]
    var parents: Set<UUID> = []
    var images: [String: Data] = [:]
    var arrows: [Arrow] = []
    /// Dossier de la carte, où chercher un son déplacé avec elle.
    var home: URL?
    var playing: UUID?
    var paused = false
    var progress: CGFloat = 0
    var arrow: UUID?
    var chosen: Set<UUID> = []
    var selected: UUID?
    var hovered: UUID?
    var editing: UUID?
    var hits: Set<UUID>?
    var lifted: Set<UUID> = []
    var scale: CGFloat = 1
    var clip: CGRect?
    /// Mode patch : l'arbre s'efface derrière les câbles.
    var patching = false
    /// Pendant un récit : ni poignée ni pastille.
    var telling = false

    init(layout: Layout) {
        self.layout = layout
        parents = Set(layout.nodes.compactMap(\.parent))
    }

    func frame(_ n: Placed) -> CGRect { frames[n.id] ?? n.frame }

    func draw(_ c: CGContext) {
        clouds(c)
        var lit: Set<UUID> = []
        var walk = selected
        while let w = walk, let n = layout[w] { lit.insert(w); walk = n.parent }

        let hooks = self.hooks()
        // Les câbles d'abord, le chemin allumé par-dessus les autres.
        for pass in [false, true] {
            for n in layout.nodes where lit.contains(n.id) == pass && fades[n.id] != 0 {
                guard let pid = n.parent, let p = layout[pid] else { continue }
                if let h = hooks[n.id] {
                    let b = n.into(frame(n))
                    if let clip, !h.rect.union(CGRect(x: b.x, y: b.y, width: 1, height: 1)).insetBy(dx: -30, dy: -30).intersects(clip) { continue }
                    c.saveGState()
                    c.setAlpha(alpha(n) * (patching ? 0.28 : 1))
                    let on = pass && !patching, w: CGFloat = n.depth == 1 ? 3.6 : 2.2
                    let col = on ? Theme.accent : cableColor(n), shine = on ? NSColor(hex: 0xFFC79A) : n.edge == nil ? palette.shine : NSColor(white: 1, alpha: 0.45)
                    Self.cable(c, from: h.tip, to: b, width: w, color: col, shine: shine, scale: scale)
                    Self.brace(c, h, width: w, color: col, shine: shine, scale: scale)
                    c.restoreGState()
                    continue
                }
                let (a, b, upright) = Self.ends(p, frame(p), n, frame(n))
                if let clip, !CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                    .insetBy(dx: -30, dy: -30).intersects(clip) { continue }
                c.saveGState()
                c.setAlpha(alpha(n) * (patching ? 0.28 : 1))
                Self.cable(c, from: a, to: b, width: n.depth == 1 ? 5 : n.depth == 2 ? 3.2 : 1.8,
                           color: pass && !patching ? Theme.accent : cableColor(n), shine: pass && !patching ? NSColor(hex: 0xFFC79A) : n.edge == nil ? palette.shine : NSColor(white: 1, alpha: 0.45), scale: scale, upright: upright)
                c.restoreGState()
            }
        }
        for n in layout.nodes where fades[n.id] != 0 {
            let f = frame(n)
            if let clip, !f.insetBy(dx: -40, dy: -20).intersects(clip) { continue }
            c.saveGState()
            c.setAlpha(alpha(n))
            node(c, n, f, lit: lit.contains(n.id))
            c.restoreGState()
        }
        for a in arrows { draw(a, c) }
    }

    /// D'où part et où arrive le câble. Une idée posée juste au-dessus ou au-dessous de son parent se branche par le haut ou le bas.
    static func ends(_ p: Placed, _ pf: CGRect, _ n: Placed, _ nf: CGRect) -> (CGPoint, CGPoint, Bool) {
        var q = p
        q.side = n.side
        let a = q.out(pf), b = n.into(nf)
        guard n.idea.spot != nil, (b.x - a.x) * n.side < 12, nf.minY > pf.maxY || nf.maxY < pf.minY else { return (a, b, false) }
        let below = nf.midY > pf.midY
        return (CGPoint(x: pf.midX, y: below ? pf.maxY : pf.minY), CGPoint(x: nf.midX, y: below ? nf.minY : nf.maxY), true)
    }

    // MARK: accolades

    /// L'accolade telle qu'elle est à l'écran : ce qu'elle réunit, son côté, et sa pointe tournée vers le résumé.
    struct Hook { var rect: CGRect, side: CGFloat, tip: CGPoint }

    func hooks() -> [UUID: Hook] {
        guard !layout.braces.isEmpty else { return [:] }
        // Les enfants suivent toujours leur parent : à rebours, chaque branche est complète avant de compter.
        var area: [UUID: CGRect] = [:]
        for n in layout.nodes.reversed() {
            var r = area[n.id].map { $0.union(frame(n)) } ?? frame(n)
            if n.idea.cloud != nil { r = r.insetBy(dx: -Layout.cloudPad, dy: 0) }
            area[n.id] = r
            // Un résumé ne pousse pas l'accolade de ses propres idées : il compte pour leur parent, pas pour elles.
            if let p = n.parent { area[p] = area[p].map { $0.union(r) } ?? r }
        }
        var out: [UUID: Hook] = [:]
        for (id, b) in layout.braces {
            guard let n = layout[id] else { continue }
            let r = b.inside.reduce(CGRect.null) { $0.union(area[$1] ?? .null) }
            guard !r.isNull else { continue }
            let play = min(12, r.height / 2), y = min(max(frame(n).midY, r.minY + play), r.maxY - play)
            out[id] = Hook(rect: r, side: b.side, tip: CGPoint(x: (b.side > 0 ? r.maxX : r.minX) + b.side * 22, y: y))
        }
        return out
    }

    static func brace(_ c: CGContext, _ h: Hook, width: CGFloat, color: NSColor, shine: NSColor, scale: CGFloat) {
        let edge = h.side > 0 ? h.rect.maxX : h.rect.minX, near = edge + h.side * 6, spine = edge + h.side * 14
        let top = h.rect.minY, low = h.rect.maxY, r = min(8, (h.tip.y - top) / 2, (low - h.tip.y) / 2)
        func stroke(_ off: CGFloat, _ w: CGFloat, _ col: NSColor) {
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y + off) }
            c.move(to: at(near, top)); c.addQuadCurve(to: at(spine, top + r), control: at(spine, top))
            c.addLine(to: at(spine, h.tip.y - r)); c.addQuadCurve(to: at(h.tip.x, h.tip.y), control: at(spine, h.tip.y))
            c.addQuadCurve(to: at(spine, h.tip.y + r), control: at(spine, h.tip.y))
            c.addLine(to: at(spine, low - r)); c.addQuadCurve(to: at(near, low), control: at(spine, low))
            c.setLineWidth(w); c.setStrokeColor(col.cgColor); c.strokePath()
        }
        c.saveGState()
        c.setLineCap(.round); c.setLineJoin(.round); c.setLineDash(phase: 0, lengths: [])
        if width > 2, scale > 0.35 { stroke(width * 0.7, width, NSColor(white: 0, alpha: 0.13)) }
        stroke(0, max(width, 0.8 / scale), color)
        if width > 2, scale > 0.35 { stroke(-width * 0.18, width * 0.2, shine) }
        c.restoreGState()
    }

    private func cableColor(_ n: Placed) -> NSColor { n.edge.flatMap { NSColor(css: $0) } ?? palette.cable }

    // MARK: nuages

    private func clouds(_ c: CGContext) {
        guard layout.nodes.contains(where: { $0.idea.cloud != nil }) else { return }
        // Les enfants suivent toujours leur parent : à rebours, chaque branche a fini de grandir avant de compter.
        var area: [UUID: CGRect] = [:]
        for n in layout.nodes.reversed() {
            var r = frame(n)
            if let k = area[n.id] { r = r.union(k) }
            if n.idea.cloud != nil { r = r.insetBy(dx: -Layout.cloudPad, dy: -Layout.cloudPad + 2) }
            area[n.id] = r
            if let p = n.parent { area[p] = area[p].map { $0.union(r) } ?? r }
        }
        for n in layout.nodes {
            guard let col = n.idea.cloud.flatMap({ NSColor(css: $0) }), let r = area[n.id] else { continue }
            c.saveGState()
            c.setAlpha(alpha(n))
            let p = CGPath(roundedRect: r, cornerWidth: min(16, r.height / 2), cornerHeight: min(16, r.height / 2), transform: nil)
            c.addPath(p); c.setFillColor(col.withAlphaComponent(0.16).cgColor); c.fillPath()
            c.addPath(p); c.setStrokeColor(col.withAlphaComponent(0.8).cgColor); c.setLineWidth(1.4); c.setLineDash(phase: 0, lengths: [2, 4]); c.setLineCap(.round); c.strokePath()
            c.restoreGState()
        }
    }

    // MARK: flèches

    struct Curve {
        var a, k, b: CGPoint
        func at(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * k.x + t * t * b.x, y: u * u * a.y + 2 * u * t * k.y + t * t * b.y)
        }
        func distance(_ p: CGPoint) -> CGFloat { (0...40).map { let q = at(CGFloat($0) / 40); return hypot(q.x - p.x, q.y - p.y) }.min()! }
    }

    /// Une courbe qui passe au large, du côté opposé au centre, pour ne pas suivre les câbles.
    static func curve(_ from: CGRect, _ to: CGRect) -> Curve {
        let p = CGPoint(x: from.midX, y: from.midY), q = CGPoint(x: to.midX, y: to.midY)
        let d = max(1, hypot(q.x - p.x, q.y - p.y)), mid = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
        var n = CGPoint(x: -(q.y - p.y) / d, y: (q.x - p.x) / d)
        if n.x * mid.x + n.y * mid.y < 0 { n = CGPoint(x: -n.x, y: -n.y) }
        let bulge = min(260, d * 0.3) + abs(n.x) * max(from.width, to.width) * 0.9
        let k = CGPoint(x: mid.x + n.x * bulge, y: mid.y + n.y * bulge)
        func edge(_ r: CGRect) -> CGPoint {
            let r = r.insetBy(dx: -5, dy: -5), dx = k.x - r.midX, dy = k.y - r.midY
            let t = min(abs(dx) < 0.01 ? .infinity : r.width / 2 / abs(dx), abs(dy) < 0.01 ? .infinity : r.height / 2 / abs(dy), 1)
            return CGPoint(x: r.midX + dx * t, y: r.midY + dy * t)
        }
        return Curve(a: edge(from), k: k, b: edge(to))
    }

    func curve(_ a: Arrow) -> Curve? {
        let f = layout.cover[a.from] ?? a.from, t = layout.cover[a.to] ?? a.to
        if a.kind != nil {
            // Un module peut se brancher sur lui-même ; deux bouts cachés dans la même branche repliée, non.
            guard f != t || (f == a.from && t == a.to), let p = layout[f], let q = layout[t] else { return nil }
            func end(_ n: Placed, _ id: UUID, _ name: String?, _ out: Bool) -> CGPoint {
                let r = frame(n)
                return (n.id == id ? name.flatMap { Self.hole(Jack(name: $0, out: out), n, r) } : nil) ?? CGPoint(x: r.midX, y: r.maxY)
            }
            return Self.hang(end(p, a.from, a.plug, true), end(q, a.to, a.socket, false))
        }
        guard f != t, let p = layout[f], let q = layout[t] else { return nil }
        return Self.curve(frame(p), frame(q))
    }

    /// Un câble de patch pend sous son poids.
    static func hang(_ a: CGPoint, _ b: CGPoint) -> Curve {
        let d = hypot(b.x - a.x, b.y - a.y)
        return Curve(a: a, k: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + min(190, 30 + d * 0.36)), b: b)
    }

    static func patch(_ v: Curve, _ c: CGContext, color: NSColor, on: Bool, scale: CGFloat) {
        func line(_ w: CGFloat, _ col: NSColor, _ off: CGFloat = 0) {
            c.move(to: CGPoint(x: v.a.x, y: v.a.y + off)); c.addQuadCurve(to: CGPoint(x: v.b.x, y: v.b.y + off), control: CGPoint(x: v.k.x, y: v.k.y + off))
            c.setLineWidth(w); c.setStrokeColor(col.cgColor); c.strokePath()
        }
        c.setLineCap(.round); c.setLineDash(phase: 0, lengths: [])
        if on { line(max(9, 5 / scale), Theme.accent.withAlphaComponent(0.55)) }
        if scale > 0.35 { line(4, NSColor(white: 0, alpha: 0.18), 4) }
        line(4.6, NSColor(hex: 0x171512))
        line(3.2, color)
        if scale > 0.35 { line(0.8, NSColor(white: 1, alpha: 0.5), -0.8) }
        for p in [v.a, v.b] {
            for (r, col) in [(5.6, NSColor(hex: 0x171512)), (4.2, color), (1.6, NSColor(hex: 0xF3EEE3))] as [(CGFloat, NSColor)] {
                c.setFillColor(col.cgColor); c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            }
        }
    }

    static func stroke(_ v: Curve, _ c: CGContext, color: NSColor, width: CGFloat, both: Bool, dashed: Bool) {
        c.setStrokeColor(color.cgColor); c.setFillColor(color.cgColor); c.setLineWidth(width); c.setLineCap(.round)
        c.setLineDash(phase: 0, lengths: dashed ? [6, 5] : [])
        c.move(to: v.a); c.addQuadCurve(to: v.b, control: v.k); c.strokePath()
        c.setLineDash(phase: 0, lengths: [])
        func head(_ tip: CGPoint, _ back: CGPoint) {
            let r = atan2(tip.y - back.y, tip.x - back.x), l: CGFloat = 9 + width
            c.move(to: tip)
            for s in [CGFloat(0.42), -0.42] { c.addLine(to: CGPoint(x: tip.x - l * cos(r + s), y: tip.y - l * sin(r + s))) }
            c.closePath(); c.fillPath()
        }
        head(v.b, v.at(0.92))
        if both { head(v.a, v.at(0.08)) }
    }

    private func draw(_ a: Arrow, _ c: CGContext) {
        guard let v = curve(a) else { return }
        let on = a.id == arrow, touches = selected == a.from || selected == a.to
        let own = a.color.flatMap { NSColor(css: $0) } ?? palette.ink
        c.saveGState()
        let dim = hits.map { !$0.contains(a.from) && !$0.contains(a.to) } ?? false
        c.setAlpha((dim ? 0.2 : patching && a.kind == nil ? 0.3 : 1) * (arrowFades[a.id] ?? 1))
        if let k = a.kind { Self.patch(v, c, color: a.color.flatMap { NSColor(css: $0) } ?? NSColor(css: k.css)!, on: on, scale: scale) }
        else { Self.stroke(v, c, color: on ? Theme.accent : own.withAlphaComponent(touches ? 1 : 0.65), width: on || touches ? 2.2 : 1.5, both: a.both, dashed: true) }
        // En mode patch, chaque câble dit ce qu'il porte : la couleur ne suffit pas.
        let label = [patching || on ? a.kind?.label ?? "" : "", a.label].filter { !$0.isEmpty }.joined(separator: " ")
        if !label.isEmpty, scale > 0.3 {
            let at: [NSAttributedString.Key: Any] = [.font: Theme.mono(10.5, bold: on), .foregroundColor: on ? Theme.accent : palette.ink]
            let m = v.at(0.5), s = (label as NSString).size(withAttributes: at), r = CGRect(x: m.x - s.width / 2 - 5, y: m.y - s.height / 2 - 2, width: s.width + 10, height: s.height + 4)
            c.addPath(CGPath(roundedRect: r, cornerWidth: 4, cornerHeight: 4, transform: nil)); c.setFillColor(palette.paper.cgColor); c.fillPath()
            (label as NSString).draw(at: CGPoint(x: r.minX + 5, y: r.minY + 2), withAttributes: at)
        }
        c.restoreGState()
    }

    private func alpha(_ n: Placed) -> CGFloat {
        var a = fades[n.id] ?? 1
        if lifted.contains(n.id) { a *= 0.25 }
        if let hits, !hits.contains(n.id) { a *= 0.22 }
        return a
    }

    /// Un câble souple : il part et arrive à l'horizontale ; les gros pendent un peu selon leur longueur.
    static func cable(_ c: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, color: NSColor, shine: NSColor, scale: CGFloat, upright: Bool = false) {
        let dy = upright ? (b.y - a.y) * 0.55 : 0
        let dx = upright ? 0 : (b.x - a.x) * 0.55, sag = width > 2 && !upright ? min(16, hypot(b.x - a.x, b.y - a.y) * 0.05) : 0
        func path(_ off: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: a.x, y: a.y + off))
            p.addCurve(to: CGPoint(x: b.x, y: b.y + off), control1: CGPoint(x: a.x + dx, y: a.y + dy + sag + off),
                       control2: CGPoint(x: b.x - dx, y: b.y - dy + sag + off))
            return p
        }
        c.setLineCap(.butt)
        func stroke(_ off: CGFloat, _ w: CGFloat, _ col: NSColor) {
            c.addPath(path(off)); c.setLineWidth(w); c.setStrokeColor(col.cgColor); c.strokePath()
        }
        if width > 2, scale > 0.35 { stroke(width * 0.7, width, NSColor(white: 0, alpha: 0.13)) }
        stroke(0, max(width, 0.8 / scale), color)
        if width > 2, scale > 0.35 { stroke(-width * 0.18, width * 0.2, shine) }
    }

    static func outline(_ n: Placed, _ f: CGRect) -> CGPath {
        switch n.idea.look.shape {
        case .capsule: return CGPath(roundedRect: f, cornerWidth: min(f.width, f.height) / 2, cornerHeight: min(f.width, f.height) / 2, transform: nil)
        case .rect: return CGPath(rect: f, transform: nil)
        case .hexagon:
            let e = min(12, f.width / 4), p = CGMutablePath()
            p.addLines(between: [CGPoint(x: f.minX + e, y: f.minY), CGPoint(x: f.maxX - e, y: f.minY), CGPoint(x: f.maxX, y: f.midY),
                                 CGPoint(x: f.maxX - e, y: f.maxY), CGPoint(x: f.minX + e, y: f.maxY), CGPoint(x: f.minX, y: f.midY)])
            p.closeSubpath()
            return p
        default:
            let r = min(n.depth == 0 ? 9 : n.depth == 1 ? 6 : 4, f.height / 2, f.width / 2)
            return CGPath(roundedRect: f, cornerWidth: r, cornerHeight: r, transform: nil)
        }
    }

    private func node(_ c: CGContext, _ n: Placed, _ f: CGRect, lit: Bool) {
        let i = n.idea, isSel = n.id == selected || chosen.contains(n.id), shape = Self.outline(n, f), ground = Self.ground(n, palette)
        func fill(_ p: CGPath, _ col: NSColor) { c.addPath(p); c.setFillColor(col.cgColor); c.fillPath() }

        // Prise jack, là où le câble arrive.
        if n.depth > 0, ground != nil, n.depth < 3 {
            let j = n.into(f), w: CGFloat = n.depth == 1 ? 11 : 7, h: CGFloat = n.depth == 1 ? 10 : 7
            var plug = CGRect(x: n.side > 0 ? j.x - w : j.x, y: j.y - h / 2, width: w, height: h)
            if n.idea.spot != nil, layout.braces[n.id] == nil, let p = n.parent.flatMap({ layout[$0] }) {
                let (_, b, upright) = Self.ends(p, frame(p), n, f)
                if upright { plug = CGRect(x: b.x - h / 2, y: b.y < f.midY ? b.y - w : b.y, width: h, height: w) }
            }
            fill(CGPath(rect: plug, transform: nil), lit ? Theme.accent : cableColor(n))
        }
        if let ground {
            let heavy = i.look.shape == nil && n.depth < 2
            c.saveGState()
            if scale > 0.35, heavy || i.look.shape != .rect {
                c.setShadow(offset: CGSize(width: 0, height: -(heavy ? 4 : 1.5) * scale), blur: (heavy ? 9 : 3) * scale, color: NSColor(white: 0, alpha: heavy ? 0.32 : 0.16).cgColor)
            }
            fill(shape, ground)
            c.restoreGState()
            if !heavy { c.addPath(shape); c.setLineWidth(1); c.setStrokeColor((n.edge.flatMap { NSColor(css: $0) } ?? palette.edge).cgColor); c.strokePath() }
        } else if isSel || n.id == editing { fill(shape, palette.card) }

        let strip = Self.strip(i, n.depth)
        if strip > 0, scale > 0.3 {
            c.saveGState()
            c.addPath(shape); c.clip()
            let color = n.edge.flatMap { NSColor(css: $0) } ?? Theme.accent
            if n.depth == 0 || n.side > 0 { Self.weave(c, i.text, CGRect(x: f.minX, y: f.minY, width: strip, height: f.height), color) }
            if n.depth == 0 || n.side < 0 { Self.weave(c, i.text, CGRect(x: f.maxX - strip, y: f.minY, width: strip, height: f.height), color) }
            c.restoreGState()
        }

        let full = Self.ink(n, palette), ink = full.withAlphaComponent(i.done ? 0.5 : 1), t = Self.textRect(n, f), o = Self.shift(n, f), parts = Self.parts(i, n.depth)
        if let p = i.picture {
            let r = Self.pictureRect(n, f)
            if let img = Pictures.image(p.id, images) {
                img.draw(in: r, from: .zero, operation: .sourceOver, fraction: i.done ? 0.5 : 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            } else { fill(CGPath(rect: r, transform: nil), ink.withAlphaComponent(0.15)) }
            if n.id == selected, !telling {
                let g = Self.gripRect(n, f)
                fill(CGPath(roundedRect: g, cornerWidth: 3, cornerHeight: 3, transform: nil), Theme.accent)
                c.setStrokeColor(NSColor.white.cgColor); c.setLineWidth(1.4)
                c.move(to: CGPoint(x: g.minX + 4, y: g.maxY - 4)); c.addLine(to: CGPoint(x: g.maxX - 4, y: g.minY + 4)); c.strokePath()
            }
        }
        func write(_ s: String, _ r: CGRect, small: Bool, _ col: NSColor) {
            guard !s.isEmpty else { return }
            if Self.fontSize(i, n.depth) * scale * (small ? 0.82 : 1) < 3.5 {
                // De très loin, une ligne tient lieu de texte.
                fill(CGPath(rect: CGRect(x: r.minX, y: r.midY - 2, width: r.width, height: 4), transform: nil), col.withAlphaComponent(0.45))
                return
            }
            (s as NSString).draw(with: CGRect(x: r.minX, y: r.minY, width: r.width + 2, height: r.height + 4), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                 attributes: Self.attributes(i, n.depth, color: col, small: small))
        }
        if n.id != editing { write(Self.placeholder(i), t, small: false, i.text.isEmpty ? ink.withAlphaComponent(0.4) : ink) }
        write(i.detail, parts.detail.offsetBy(dx: o.x, dy: o.y), small: true, full.withAlphaComponent(0.72))
        if !parts.rows.isEmpty {
            let r = parts.table.offsetBy(dx: o.x, dy: o.y)
            fill(CGPath(rect: CGRect(x: r.minX, y: r.minY - 3, width: r.width, height: 0.8), transform: nil), full.withAlphaComponent(0.35))
            for row in parts.rows {
                let t = i.attributes[row.index]
                write(Self.line(t), row.text.offsetBy(dx: r.minX, dy: r.minY), small: true, full.withAlphaComponent(0.72))
                guard let g = row.gauge?.offsetBy(dx: r.minX, dy: r.minY), let v = Gauge(t.value) else { continue }
                c.setLineWidth(0.8); c.setStrokeColor(full.withAlphaComponent(0.55).cgColor)
                // Peu de crans : un segment chacun, comme une horloge de menace. Beaucoup : une barre pleine.
                let n = v.top <= 12 ? v.top : 1, w = g.width / CGFloat(n)
                for k in 0..<n {
                    let cell = CGRect(x: g.minX + CGFloat(k) * w, y: g.minY, width: w - (n > 1 ? 1.5 : 0), height: g.height)
                    let part = n > 1 ? (k < v.now ? 1 : 0) : CGFloat(v.now) / CGFloat(v.top)
                    if part > 0 { fill(CGPath(rect: CGRect(x: cell.minX, y: cell.minY, width: cell.width * part, height: cell.height), transform: nil), Theme.accent) }
                    c.stroke(cell)
                }
            }
        }
        if !parts.jacks.isEmpty {
            for p in parts.jacks {
                write(p.jack.name, p.name.offsetBy(dx: o.x, dy: o.y), small: true, full.withAlphaComponent(0.8))
                let h = CGPoint(x: p.hole.x + o.x, y: p.hole.y + o.y)
                // Entrée : écrou clair. Sortie : écrou plein, cerclé, comme les sorties inversées d'une façade.
                func disc(_ r: CGFloat, _ col: NSColor) { fill(CGPath(ellipseIn: CGRect(x: h.x - r, y: h.y - r, width: r * 2, height: r * 2), transform: nil), col) }
                disc(6, p.jack.out ? full : full.withAlphaComponent(0.35))
                disc(4.4, NSColor(hex: 0x8D857A)); disc(2.6, NSColor(hex: 0x0E0E0D))
            }
        }
        if let s = Vault.state(i), scale > 0.3 { Vault.draw(s, c, Self.canonRect(n, f), ink: full) }
        var x = o.x + parts.marks.x
        let my = o.y + parts.marks.y
        if i.lamp {
            let r = CGRect(x: x + 1, y: my - 4.5, width: 9, height: 9)
            c.saveGState()
            c.setShadow(offset: .zero, blur: 9 * scale, color: Theme.accent.cgColor)
            fill(CGPath(ellipseIn: r, transform: nil), Theme.accent)
            c.restoreGState()
            fill(CGPath(ellipseIn: CGRect(x: r.minX + 2, y: r.minY + 1.5, width: 3, height: 3), transform: nil), NSColor(white: 1, alpha: 0.7))
            x += 17
        }
        if scale > 0.2 { for name in i.icons { Stamps.draw(name, in: CGRect(x: x, y: my - 7.5, width: 15, height: 15), ink: full); x += 18 } }
        if scale > 0.3 {
            c.setStrokeColor(ink.withAlphaComponent(0.65).cgColor)
            c.setLineWidth(1.3)
            if !i.link.isEmpty {
                let r = Self.linkRect(n, f).insetBy(dx: 4, dy: 4)
                c.move(to: CGPoint(x: r.minX, y: r.maxY)); c.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                c.move(to: CGPoint(x: r.minX + 2, y: r.minY)); c.addLine(to: CGPoint(x: r.maxX, y: r.minY)); c.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 2))
                c.strokePath()
            }
            if !i.note.isEmpty {
                let r = Self.noteRect(n, f).insetBy(dx: 2.5, dy: 4)
                for k in 0..<3 {
                    let y = r.minY + CGFloat(k) * r.height / 2
                    c.move(to: CGPoint(x: r.minX, y: y)); c.addLine(to: CGPoint(x: k == 2 ? r.midX : r.maxX, y: y))
                }
                c.strokePath()
            }
        }
        if let s = i.sound, scale > 0.2 {
            let on = playing == n.id
            Player.draw(c, Self.waveRect(n, f), wave: Waves.get(s, home: home), on: on && !paused, progress: on ? progress : 0, ink: full)
        }
        if let s = i.time, scale > 0.3 {
            let r = CGRect(x: Self.noteRect(n, f).minX + (i.note.isEmpty ? 0 : 18) + 2, y: my - 7, width: Self.chipWidth(s), height: 14)
            // Pleine quand on l'a fixée, en creux quand elle vient du son.
            let box = CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3, cornerHeight: 3, transform: nil)
            if i.seconds != nil { fill(box, full.withAlphaComponent(0.14)) }
            c.addPath(box); c.setLineWidth(0.8); c.setStrokeColor(full.withAlphaComponent(0.4).cgColor); c.strokePath()
            var a = Self.chipType
            a[.foregroundColor] = full.withAlphaComponent(0.85)
            (Clock.text(s) as NSString).draw(at: CGPoint(x: r.minX + 4.5, y: r.minY + 1.5), withAttributes: a)
        }
        if n.veiled {
            // Le voile : des hachures et un liseré coupé, sans gêner la lecture.
            c.saveGState()
            c.addPath(shape); c.clip()
            c.setStrokeColor(full.withAlphaComponent(0.2).cgColor); c.setLineWidth(1.6)
            var x = f.minX - f.height
            while x < f.maxX { c.move(to: CGPoint(x: x, y: f.maxY)); c.addLine(to: CGPoint(x: x + f.height, y: f.minY)); x += 7 }
            c.strokePath()
            c.restoreGState()
            c.addPath(Self.outline(n, f.insetBy(dx: -1, dy: -1)))
            c.setStrokeColor(full.withAlphaComponent(ground == nil || n.depth == 1 ? 0.45 : 0.7).cgColor); c.setLineWidth(1.4); c.setLineDash(phase: 0, lengths: [5, 4]); c.strokePath()
            c.setLineDash(phase: 0, lengths: [])
            if i.secret, scale > 0.3 { Stamps.eye(in: CGRect(x: f.midX - 8, y: f.minY - 9, width: 17, height: 13), ground: palette.paper) }
        }
        if isSel {
            c.addPath(Self.outline(n, f.insetBy(dx: -3.5, dy: -3.5)))
            c.setLineWidth(max(2, 1.5 / scale)); c.setStrokeColor(Theme.accent.cgColor); c.strokePath()
        }
        // Pastille.
        let hot = !telling && (n.id == selected || n.id == hovered)
        guard n.hidden > 0 || (hot && n.depth > 0 && editing == nil) else { return }
        let k = Self.knobRect(n, f)
        let kp = CGPath(roundedRect: k, cornerWidth: 9, cornerHeight: 9, transform: nil)
        fill(kp, n.hidden > 0 ? Theme.accent : palette.card)
        c.addPath(kp); c.setLineWidth(1.5); c.setStrokeColor(Theme.accent.cgColor); c.strokePath()
        let label = n.hidden > 0 ? "\(n.hidden)" : parents.contains(n.id) ? "−" : "+"
        let a: [NSAttributedString.Key: Any] = [.font: Theme.mono(n.hidden > 0 ? 10.5 : 13, bold: true),
                                                .foregroundColor: n.hidden > 0 ? NSColor(hex: 0x171512) : Theme.accent]
        let s = (label as NSString).size(withAttributes: a)
        (label as NSString).draw(at: CGPoint(x: k.midX - s.width / 2, y: k.midY - s.height / 2), withAttributes: a)
    }

    /// Trame Bayer tirée du titre : chaque branche a la sienne, toujours la même.
    static func weave(_ c: CGContext, _ text: String, _ r: CGRect, _ color: NSColor, cell: CGFloat = 2) {
        let cols = Int(r.width / cell), rows = Int(ceil(r.height / cell)), m = Motif(text)
        var dots: [CGRect] = []
        for y in 0..<rows { for x in 0..<cols where m.dot(x, y, of: cols, rows) {
            dots.append(CGRect(x: r.minX + CGFloat(x) * cell, y: r.minY + CGFloat(y) * cell, width: cell, height: cell))
        } }
        c.setFillColor(color.cgColor)
        c.fill(dots)
    }

    /// Papier pointé, dessiné en coordonnées de la carte.
    static func paper(_ c: CGContext, _ r: CGRect, _ palette: Palette, scale: CGFloat) {
        c.setFillColor(palette.paper.cgColor)
        c.fill(r)
        var step: CGFloat = 24
        while step * scale < 14 { step *= 2 }
        let d = 1.6 / max(scale, 0.6)
        var dots: [CGRect] = []
        var y = (r.minY / step).rounded(.up) * step
        while y < r.maxY {
            var x = (r.minX / step).rounded(.up) * step
            while x < r.maxX { dots.append(CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)); x += step }
            y += step
        }
        c.setFillColor(palette.dot.cgColor)
        c.fill(dots)
    }

    // MARK: export

    static func forExport(_ map: MindMap, night: Bool) -> Renderer {
        var r = Renderer(layout: Layout(map, size: size))
        r.palette = night ? .night : .day
        r.images = map.images
        r.arrows = map.arrows
        return r
    }

    /// Page d'impression : la carte entière, centrée dans `box`, contexte déjà retourné.
    func fit(_ c: CGContext, in box: CGRect) {
        let a = area, k = min(box.width / a.width, box.height / a.height)
        c.translateBy(x: box.midX - a.midX * k, y: box.midY - a.midY * k)
        c.scaleBy(x: k, y: k)
        draw(c)
    }

    func page(_ c: CGContext, _ area: CGRect) {
        // Contexte brut, y vers le haut : on le retourne pour dessiner comme à l'écran.
        c.translateBy(x: -area.minX, y: area.maxY)
        c.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        Self.paper(c, area, palette, scale: 1)
        draw(c)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Toute la carte, flèches et nuages compris, avec une marge.
    var area: CGRect {
        var r = layout.bounds.insetBy(dx: -Layout.cloudPad * 2, dy: -Layout.cloudPad * 2)
        for a in arrows { if let v = curve(a) { for k in 0...10 { r = r.union(CGRect(origin: v.at(CGFloat(k) / 10), size: .zero).insetBy(dx: -20, dy: -14)) } } }
        return r.insetBy(dx: -40, dy: -40).integral
    }

    func pdf() -> Data? {
        let out = NSMutableData()
        var box = CGRect(origin: .zero, size: area.size)
        guard let consumer = CGDataConsumer(data: out), let c = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        c.beginPDFPage(nil)
        page(c, area)
        c.endPDFPage()
        c.closePDF()
        return out as Data
    }

    func png() -> Data? {
        // Deux fois la taille, moins si la carte est immense.
        let k = min(2, 14000 / max(area.width, area.height))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(area.width * k), pixelsHigh: Int(area.height * k),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let c = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
        c.scaleBy(x: k, y: k)
        page(c, area)
        return rep.representation(using: .png, properties: [:])
    }
}
