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

    private struct SizeKey: Hashable { var text: String, level: Int, marks: Int }
    private static var sizes: [SizeKey: CGSize] = [:]

    static func attributes(_ depth: Int, color: NSColor, done: Bool = false, scale: CGFloat = 1) -> [NSAttributedString.Key: Any] {
        let s = Style.at(depth), p = NSMutableParagraphStyle()
        p.lineSpacing = 2 * scale
        var a: [NSAttributedString.Key: Any] = [.font: Theme.mono(s.size * scale, bold: s.bold), .foregroundColor: color, .paragraphStyle: p]
        if done { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return a
    }

    /// Place prise par le voyant (à gauche du texte) et par les signes note et lien (à droite).
    static func marks(_ i: Idea) -> (lead: CGFloat, trail: CGFloat) {
        (i.lamp ? 17 : 0, (i.note.isEmpty ? 0 : 18) + (i.link.isEmpty ? 0 : 18))
    }

    static func size(_ i: Idea, _ depth: Int) -> CGSize {
        let m = marks(i), key = SizeKey(text: i.text, level: min(depth, 3), marks: Int(m.lead + m.trail * 10))
        if let s = sizes[key] { return s }
        if sizes.count > 20000 { sizes.removeAll() }
        let st = Style.at(depth)
        let t = (i.text.isEmpty ? "Idée" : i.text) as NSString
        var b = t.boundingRect(with: CGSize(width: st.maxText, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading],
                               attributes: attributes(depth, color: .black)).size
        if i.text.hasSuffix("\n") { b.height += st.size * 1.3 }
        let ends = st.strip * (depth == 0 ? 2 : 1)
        let s = CGSize(width: ceil(max(b.width, 14)) + 1 + st.padX * 2 + ends + m.lead + m.trail, height: ceil(b.height) + st.padY * 2)
        sizes[key] = s
        return s
    }

    static func textRect(_ n: Placed, _ f: CGRect) -> CGRect {
        let st = Style.at(n.depth), m = marks(n.idea)
        var r = f.insetBy(dx: st.padX, dy: st.padY)
        let left = (n.depth == 0 || n.side > 0 ? st.strip : 0) + m.lead
        let right = (n.depth == 0 || n.side < 0 ? st.strip : 0) + m.trail
        r.origin.x += left
        r.size.width -= left + right
        return r
    }

    static func linkRect(_ n: Placed, _ f: CGRect) -> CGRect {
        let t = textRect(n, f)
        return CGRect(x: t.maxX + 4, y: f.midY - 8, width: 16, height: 16)
    }
    static func noteRect(_ n: Placed, _ f: CGRect) -> CGRect {
        linkRect(n, f).offsetBy(dx: n.idea.link.isEmpty ? 0 : 18, dy: 0)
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
    var parents: Set<UUID> = []
    var selected: UUID?
    var hovered: UUID?
    var editing: UUID?
    var hits: Set<UUID>?
    var lifted: Set<UUID> = []
    var scale: CGFloat = 1
    var clip: CGRect?

    init(layout: Layout) {
        self.layout = layout
        parents = Set(layout.nodes.compactMap(\.parent))
    }

    func frame(_ n: Placed) -> CGRect { frames[n.id] ?? n.frame }

    func draw(_ c: CGContext) {
        var lit: Set<UUID> = []
        var walk = selected
        while let w = walk, let n = layout[w] { lit.insert(w); walk = n.parent }

        // Les câbles d'abord, le chemin allumé par-dessus les autres.
        for pass in [false, true] {
            for n in layout.nodes where lit.contains(n.id) == pass {
                guard let pid = n.parent, let p = layout[pid] else { continue }
                var root = p
                root.side = n.side
                let a = root.out(frame(p)), b = n.into(frame(n))
                if let clip, !CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                    .insetBy(dx: -30, dy: -30).intersects(clip) { continue }
                c.saveGState()
                c.setAlpha(alpha(n))
                Self.cable(c, from: a, to: b, width: n.depth == 1 ? 5 : n.depth == 2 ? 3.2 : 1.8,
                           color: pass ? Theme.accent : palette.cable, shine: pass ? NSColor(hex: 0xFFC79A) : palette.shine, scale: scale)
                c.restoreGState()
            }
        }
        for n in layout.nodes {
            let f = frame(n)
            if let clip, !f.insetBy(dx: -40, dy: -20).intersects(clip) { continue }
            c.saveGState()
            c.setAlpha(alpha(n))
            node(c, n, f, lit: lit.contains(n.id))
            c.restoreGState()
        }
    }

    private func alpha(_ n: Placed) -> CGFloat {
        var a = fades[n.id] ?? 1
        if lifted.contains(n.id) { a *= 0.25 }
        if let hits, !hits.contains(n.id) { a *= 0.22 }
        return a
    }

    /// Un câble souple : il part et arrive à l'horizontale ; les gros pendent un peu selon leur longueur.
    static func cable(_ c: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, color: NSColor, shine: NSColor, scale: CGFloat) {
        let dx = (b.x - a.x) * 0.55, sag = width > 2 ? min(16, hypot(b.x - a.x, b.y - a.y) * 0.05) : 0
        func path(_ off: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: a.x, y: a.y + off))
            p.addCurve(to: CGPoint(x: b.x, y: b.y + off), control1: CGPoint(x: a.x + dx, y: a.y + sag + off),
                       control2: CGPoint(x: b.x - dx, y: b.y + sag + off))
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

    private func node(_ c: CGContext, _ n: Placed, _ f: CGRect, lit: Bool) {
        let isSel = n.id == selected, i = n.idea
        let radius: CGFloat = n.depth == 0 ? 9 : n.depth == 1 ? 6 : 4
        let shape = CGPath(roundedRect: f, cornerWidth: min(radius, f.height / 2), cornerHeight: min(radius, f.height / 2), transform: nil)
        func fill(_ p: CGPath, _ col: NSColor) { c.addPath(p); c.setFillColor(col.cgColor); c.fillPath() }

        // Prise jack, là où le câble arrive.
        if n.depth > 0, n.depth < 3 {
            let j = n.into(f), w: CGFloat = n.depth == 1 ? 11 : 7, h: CGFloat = n.depth == 1 ? 10 : 7
            fill(CGPath(rect: CGRect(x: n.side > 0 ? j.x - w : j.x, y: j.y - h / 2, width: w, height: h), transform: nil),
                 lit ? Theme.accent : palette.cable)
        }

        if n.depth < 3 {
            c.saveGState()
            if scale > 0.35 {
                c.setShadow(offset: CGSize(width: 0, height: -(n.depth == 2 ? 1.5 : 4) * scale), blur: (n.depth == 2 ? 3 : 9) * scale,
                            color: NSColor(white: 0, alpha: n.depth == 2 ? 0.16 : 0.32).cgColor)
            }
            fill(shape, n.depth == 2 ? palette.card : palette.box)
            c.restoreGState()
            if n.depth == 2 { c.addPath(shape); c.setLineWidth(1); c.setStrokeColor(palette.edge.cgColor); c.strokePath() }
        } else if isSel || n.id == editing {
            fill(shape, palette.card)
        }

        let st = Style.at(n.depth)
        if st.strip > 0, scale > 0.3 {
            c.saveGState()
            c.addPath(shape); c.clip()
            if n.depth == 0 || n.side > 0 { weave(c, i.text, CGRect(x: f.minX, y: f.minY, width: st.strip, height: f.height)) }
            if n.depth == 0 || n.side < 0 { weave(c, i.text, CGRect(x: f.maxX - st.strip, y: f.minY, width: st.strip, height: f.height)) }
            c.restoreGState()
        }

        let ink = (n.depth < 2 ? palette.boxInk : palette.ink).withAlphaComponent(i.done ? 0.5 : 1), t = Self.textRect(n, f)
        if n.id != editing {
            if st.size * scale < 3.5 {
                // De très loin, une ligne tient lieu de texte.
                fill(CGPath(rect: CGRect(x: t.minX, y: t.midY - 2, width: t.width, height: 4), transform: nil), ink.withAlphaComponent(0.45))
            } else {
                var a = Self.attributes(n.depth, color: i.text.isEmpty ? ink.withAlphaComponent(0.4) : ink, done: i.done)
                if i.text.isEmpty { a[.strikethroughStyle] = nil }
                ((i.text.isEmpty ? "Idée" : i.text) as NSString)
                    .draw(with: CGRect(x: t.minX, y: t.minY, width: t.width + 2, height: t.height + 4),
                          options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: a)
            }
        }
        if i.lamp {
            let r = CGRect(x: t.minX - 16, y: f.midY - 4.5, width: 9, height: 9)
            c.saveGState()
            c.setShadow(offset: .zero, blur: 9 * scale, color: Theme.accent.cgColor)
            fill(CGPath(ellipseIn: r, transform: nil), Theme.accent)
            c.restoreGState()
            fill(CGPath(ellipseIn: CGRect(x: r.minX + 2, y: r.minY + 1.5, width: 3, height: 3), transform: nil), NSColor(white: 1, alpha: 0.7))
        }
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
        if isSel {
            let r = f.insetBy(dx: -3.5, dy: -3.5)
            c.addPath(CGPath(roundedRect: r, cornerWidth: radius + 3, cornerHeight: radius + 3, transform: nil))
            c.setLineWidth(max(2, 1.5 / scale)); c.setStrokeColor(Theme.accent.cgColor); c.strokePath()
        }
        // Pastille.
        let hot = isSel || n.id == hovered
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
    private func weave(_ c: CGContext, _ text: String, _ r: CGRect) {
        let cell: CGFloat = 2, cols = Int(r.width / cell), rows = Int(ceil(r.height / cell)), m = Motif(text)
        var dots: [CGRect] = []
        for y in 0..<rows { for x in 0..<cols where m.dot(x, y, of: cols, rows) {
            dots.append(CGRect(x: r.minX + CGFloat(x) * cell, y: r.minY + CGFloat(y) * cell, width: cell, height: cell))
        } }
        c.setFillColor(Theme.accent.cgColor)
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
        return r
    }

    private func page(_ c: CGContext, _ area: CGRect) {
        // Contexte brut, y vers le haut : on le retourne pour dessiner comme à l'écran.
        c.translateBy(x: -area.minX, y: area.maxY)
        c.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        Self.paper(c, area, palette, scale: 1)
        draw(c)
        NSGraphicsContext.restoreGraphicsState()
    }

    private var area: CGRect { layout.bounds.insetBy(dx: -60, dy: -60).integral }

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
