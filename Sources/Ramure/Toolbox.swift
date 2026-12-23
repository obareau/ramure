import AppKit

/// Boîte à styles : pots d'encre, formes, casse de lettres et tampons. Un clic habille toutes les idées choisies.
final class Toolbox: NSView {
    enum Target: Int, CaseIterable {
        case ink, fill, edge, cloud
        var label: String { ["TEXTE", "FOND", "CÂBLE", "NUAGE"][rawValue] }
    }
    private struct Cell {
        var rect: CGRect, help: String, on: Bool, draw: (CGRect, Bool) -> Void, act: () -> Void
        var menu: (() -> Void)?
    }

    static let width: CGFloat = 236
    let editor: Editor
    /// Vrai : la boîte habille tout le niveau de l'idée choisie, pas elle seule.
    var whole = false { didSet { if whole, target == .cloud { target = .ink }; if whole != oldValue { rebuild() } } }
    private var depth: Int { (editor.map.root.path(to: editor.selection)?.count ?? 1) - 1 }
    private var target = Target.ink { didSet { rebuild() } }
    private var cells: [Cell] = [], titles: [(String, CGFloat)] = []
    private var pressed: Int?
    /// Demande un nom à l'utilisateur.
    var ask: (String, String, String, @escaping (String) -> Void) -> Void = { _, _, _, _ in }

    init(editor: Editor) {
        self.editor = editor
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 700))
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Boîte à styles")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    // MARK: effets

    private func all(_ name: String, _ f: @escaping (inout Idea) -> Void) {
        let ids = Set(editor.chosen)
        editor.perform(name) { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { f(&i) } } }
    }

    /// Change l'habit des idées choisies, ou celui de leur niveau.
    private func dress(_ name: String, _ f: @escaping (inout Look) -> Void) {
        guard whole else { all(name) { f(&$0.look) }; return }
        let d = depth
        editor.perform(name + " du niveau") { $0.setLevel(d, f) }
    }
    /// L'habit de l'idée choisie devient celui de tout son niveau.
    func spread() {
        let i = editor.current, l = editor.map.own(i), d = depth
        guard !l.isEmpty else { NSSound.beep(); return }
        editor.perform("Donner cet habit au niveau") { m in
            m.setLevel(d) { $0 = l.over($0) }
            m.root.mutate(i.id) { $0.look = Look(); $0.style = nil }
        }
    }
    /// Toutes les idées du niveau rentrent dans le rang.
    func align() {
        let d = min(depth, 3)
        editor.perform("Aligner sur le niveau") { m in m.root.mutateAll { i, k in if min(k, 3) == d { i.look = Look(); i.style = nil } } }
    }

    private func paint(_ css: String?) {
        switch target {
        case .ink: dress("Couleur du texte") { $0.ink = css }
        case .fill: dress("Couleur du fond") { $0.fill = css }
        case .edge: dress("Couleur du câble") { $0.edge = css }
        case .cloud: all("Nuage") { $0.cloud = css }
        }
    }

    private func current(_ l: Look, _ i: Idea) -> String? {
        switch target { case .ink: return l.ink; case .fill: return l.fill; case .edge: return l.edge; case .cloud: return i.cloud }
    }

    @objc private func picked(_ p: NSColorPanel) { paint(p.color.css) }

    func stopPicking() {
        guard NSColorPanel.sharedColorPanelExists else { return }
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.orderOut(nil)
    }

    func resize(by d: Double) {
        if whole {
            let base = Double(Renderer.Style.at(depth).size)
            dress("Taille du texte") { $0.size = min(48, max(8, ($0.size ?? base) + d)) }
            return
        }
        let ids = Set(editor.chosen)
        editor.perform("Taille du texte") { m in
            let styles = m
            m.root.mutateAll { i, depth in
                guard ids.contains(i.id) else { return }
                let now = styles.look(of: i, at: depth).size ?? Double(Renderer.Style.at(depth).size)
                i.look.size = min(48, max(8, now + d))
            }
        }
    }
    func toggleBold() {
        let on = !(shown.bold ?? Renderer.Style.at(depth).bold)
        dress("Gras") { $0.bold = on }
    }
    func toggleItalic() { let on = shown.italic != true; dress("Italique") { $0.italic = on } }
    /// L'habit que la boîte montre : celui de l'idée, ou celui de son niveau.
    private var shown: Look { whole ? editor.map.level(depth) : editor.map.look(of: editor.current, at: depth) }
    func clear() {
        if whole { dress("Effacer l'habit") { $0 = Look() }; return }
        all("Effacer la mise en forme") { $0.look = Look(); $0.style = nil; $0.cloud = nil }
    }

    func rainbow() {
        editor.perform("Une couleur par branche") { m in
            for k in m.root.children.indices { m.root.children[k].look.edge = Inks.branches[k % Inks.branches.count] }
        }
    }

    func newStyle() {
        let l = editor.map.look(of: editor.current, at: depth)
        guard !l.isEmpty else { NSSound.beep(); return }
        ask("Nommer ce style", "Il reprend l'habit de l'idée choisie. Un nom déjà pris met ce style à jour partout.", editor.current.style ?? "") { [weak self] n in
            guard let self, !n.isEmpty else { return }
            let ids = Set(self.editor.chosen)
            self.editor.perform("Créer un style") { m in
                if let k = m.styles.firstIndex(where: { $0.name == n }) { m.styles[k].look = l } else { m.styles.append(NamedStyle(name: n, look: l)) }
                m.root.mutateAll { i, _ in if ids.contains(i.id) { i.style = n; i.look = Look() } }
            }
        }
    }

    // MARK: disposition

    func rebuild() {
        cells = []; titles = []
        let i = editor.current, l = shown, m: CGFloat = 14, w = Self.width - m * 2
        var y: CGFloat = 14
        func title(_ t: String) { titles.append((t, y)); y += 20 }
        func add(_ r: CGRect, _ help: String, _ on: Bool, act: @escaping () -> Void, menu: (() -> Void)? = nil, draw: @escaping (CGRect, Bool) -> Void) {
            cells.append(Cell(rect: r, help: help, on: on, draw: draw, act: act, menu: menu))
        }
        func text(_ s: String, bold: Bool = true, size: CGFloat = 10) -> (CGRect, Bool) -> Void {
            { r, on in
                let a: [NSAttributedString.Key: Any] = [.font: Theme.mono(size, bold: bold), .foregroundColor: on ? NSColor(hex: 0x171512) : Theme.cream]
                let z = (s as NSString).size(withAttributes: a)
                (s as NSString).draw(at: CGPoint(x: r.midX - z.width / 2, y: r.midY - z.height / 2), withAttributes: a)
            }
        }

        let here = min(depth, 3), name = MindMap.levelNames[here]
        title("HABILLER")
        add(CGRect(x: m, y: y, width: w / 2 - 3, height: 26), "Habiller les idées choisies", !whole, act: { [weak self] in self?.whole = false }, draw: text(editor.chosen.count > 1 ? "\(editor.chosen.count) IDÉES" : "L'IDÉE", size: 9.5))
        add(CGRect(x: m + w / 2, y: y, width: w / 2 - 3, height: 26), "Habiller tout le niveau : \(name)", whole, act: { [weak self] in self?.whole = true }) { r, on in
            // Quatre marches ; celle du niveau visé est pleine.
            let col = on ? NSColor(hex: 0x171512) : Theme.cream
            for k in 0..<4 {
                let b = CGRect(x: r.minX + 8 + CGFloat(k) * 5, y: r.minY + 6 + CGFloat(k) * 4, width: 9, height: 2.5)
                (k == here ? col : col.withAlphaComponent(0.3)).setFill(); b.fill()
            }
            text(name.uppercased(), size: 9.5)(CGRect(x: r.minX + 30, y: r.minY, width: r.width - 32, height: r.height), on)
        }
        y += 32
        if whole {
            add(CGRect(x: m, y: y, width: w / 2 - 3, height: 22), "Donner au niveau l'habit de l'idée choisie", false, act: { [weak self] in self?.spread() }, draw: text("COMME L'IDÉE", size: 9))
            add(CGRect(x: m + w / 2, y: y, width: w / 2 - 3, height: 22), "Effacer les habits particuliers de ce niveau", false, act: { [weak self] in self?.align() }, draw: text("TOUT ALIGNER", size: 9))
            y += 28
        }
        y += 6

        title("ENCRE")
        let targets = Target.allCases.filter { !whole || $0 != .cloud }, tw = w / CGFloat(targets.count)
        for t in targets {
            add(CGRect(x: m + CGFloat(t.rawValue) * tw, y: y, width: tw - 3, height: 24), "Colorer : \(t.label.lowercased())", t == target, act: { [weak self] in self?.target = t }, draw: text(t.label, size: 9))
        }
        y += 32
        let now = current(l, i), pot = w / 6
        for (k, ink) in Inks.all.enumerated() {
            let r = CGRect(x: m + CGFloat(k % 6) * pot, y: y + CGFloat(k / 6) * 34, width: pot - 4, height: 30)
            add(r, ink.name, now == ink.css, act: { [weak self] in self?.paint(ink.css) }) { r, _ in Self.pot(r, NSColor(css: ink.css)!) }
        }
        let other = CGRect(x: m + 5 * pot, y: y + 34, width: pot - 4, height: 30)
        add(other, "Une autre couleur…", now != nil && !Inks.all.contains { $0.css == now }, act: { [weak self] in
            guard let self else { return }
            let p = NSColorPanel.shared
            p.isContinuous = false
            if let c = now.flatMap({ NSColor(css: $0) }) { p.color = c }
            p.setTarget(self); p.setAction(#selector(self.picked))
            p.orderFront(nil)
        }) { r, _ in
            if let c = now.flatMap({ NSColor(css: $0) }) { Self.pot(r, c) }
            text("…")(r, false)
        }
        y += 72
        add(CGRect(x: m, y: y, width: w / 2 - 3, height: 22), "Revenir à la couleur de la carte", false, act: { [weak self] in self?.paint(nil) }, draw: text("SANS", size: 9))
        add(CGRect(x: m + w / 2, y: y, width: w / 2 - 3, height: 22), "Donner une couleur de câble à chaque branche principale", false, act: { [weak self] in self?.rainbow() }, draw: text("PAR BRANCHE", size: 9))
        y += 34

        title("FORME")
        let shapes: [(Look.Shape?, String)] = [(nil, "Selon le niveau"), (.bare, "Texte nu"), (.card, "Carte"), (.rect, "Rectangle"), (.capsule, "Capsule"), (.hexagon, "Hexagone")]
        for (k, s) in shapes.enumerated() {
            add(CGRect(x: m + CGFloat(k) * pot, y: y, width: pot - 4, height: 28), s.1, l.shape == s.0, act: { [weak self] in self?.dress("Forme") { $0.shape = s.0 } }) { r, on in
                let col = on ? NSColor(hex: 0x171512) : Theme.cream
                col.setStroke(); col.setFill()
                let b = r.insetBy(dx: 7, dy: 8)
                guard let shape = s.0 else { text("A", size: 12)(r, on); return }
                if shape == .bare { NSRect(x: b.minX, y: b.maxY - 2, width: b.width, height: 1.5).fill(); return }
                var n = Placed(idea: Idea(), parent: nil, depth: 3, side: 1, frame: b, hidden: 0)
                n.idea.look.shape = shape
                let c = NSGraphicsContext.current!.cgContext
                c.setLineWidth(1.5)
                if shape == .hexagon {
                    c.addLines(between: [CGPoint(x: b.minX + 5, y: b.minY), CGPoint(x: b.maxX - 5, y: b.minY), CGPoint(x: b.maxX, y: b.midY), CGPoint(x: b.maxX - 5, y: b.maxY), CGPoint(x: b.minX + 5, y: b.maxY), CGPoint(x: b.minX, y: b.midY)])
                    c.closePath()
                } else { c.addPath(Renderer.outline(n, b)) }
                c.strokePath()
            }
        }
        y += 40

        title("LETTRE")
        let q = w / 5
        let letters: [(String, String, Bool, () -> Void)] = [
            ("A−", "Plus petit", false, { [weak self] in self?.resize(by: -1) }), ("A+", "Plus grand", false, { [weak self] in self?.resize(by: 1) }),
            ("B", "Gras (⌘B)", l.bold ?? Renderer.Style.at(depth).bold, { [weak self] in self?.toggleBold() }), ("I", "Italique", l.italic == true, { [weak self] in self?.toggleItalic() }),
            ("⌫", "Effacer toute la mise en forme", false, { [weak self] in self?.clear() }),
        ]
        for (k, t) in letters.enumerated() {
            add(CGRect(x: m + CGFloat(k) * q, y: y, width: q - 4, height: 26), t.1, t.2, act: t.3, draw: text(t.0, size: 12))
        }
        y += 38

        // Tampons et styles nommés n'habillent que des idées.
        if !whole {
        title("TAMPONS")
        for (k, s) in Stamps.all.enumerated() {
            let r = CGRect(x: m + CGFloat(k % 6) * pot, y: y + CGFloat(k / 6) * 31, width: pot - 4, height: 27), on = i.icons.contains(s.name)
            add(r, s.label, on, act: { [weak self] in
                // Un seul tampon de priorité et un seul d'avancement à la fois.
                let family: (String) -> Bool = { n in (s.name.hasPrefix("full-") && n.hasPrefix("full-")) || (s.name.hasSuffix("%") && n.hasSuffix("%")) || n == s.name }
                self?.all("Tampon") { $0.icons.removeAll(where: family); if !on { $0.icons.append(s.name) } }
            }) { r, on in
                // Choisi : un cadre orange autour d'un fond sombre, sinon les tampons orange s'y perdent.
                if on { NSColor(hex: 0x141311).setFill(); NSBezierPath(roundedRect: r.insetBy(dx: 2.5, dy: 2.5), xRadius: 2.5, yRadius: 2.5).fill() }
                Stamps.draw(s.name, in: r.insetBy(dx: 5, dy: 4), ink: Theme.cream)
            }
        }
        y += CGFloat((Stamps.all.count + 5) / 6) * 31 + 10

        title("STYLES")
        for s in editor.map.styles {
            add(CGRect(x: m, y: y, width: w - 3, height: 26), "\(s.name) — clic droit pour le retirer", i.style == s.name, act: { [weak self] in
                self?.all("Appliquer un style") { if $0.style == s.name { $0.style = nil } else { $0.style = s.name; $0.look = Look() } }
            }, menu: { [weak self] in
                // Les idées gardent leur allure : l'habit du style leur est donné en propre.
                self?.editor.perform("Retirer le style") { m in
                    m.root.mutateAll { i, _ in if i.style == s.name { i.look = i.look.over(s.look); i.style = nil } }
                    m.styles.removeAll { $0.name == s.name }
                }
            }) { r, on in
                let col = on ? NSColor(hex: 0x171512) : Theme.cream
                let chip = CGRect(x: r.minX + 7, y: r.midY - 6, width: 18, height: 12)
                (s.look.fill.flatMap { NSColor(css: $0) } ?? s.look.edge.flatMap { NSColor(css: $0) } ?? s.look.ink.flatMap { NSColor(css: $0) } ?? col.withAlphaComponent(0.3)).setFill()
                NSBezierPath(roundedRect: chip, xRadius: 3, yRadius: 3).fill()
                let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
                (s.name as NSString).draw(in: CGRect(x: r.minX + 33, y: r.midY - 7, width: r.width - 40, height: 15), withAttributes: [.font: Theme.mono(11, bold: s.look.bold == true), .foregroundColor: col, .paragraphStyle: p])
            }
            y += 29
        }
        add(CGRect(x: m, y: y, width: w - 3, height: 26), "Garder l'habit de l'idée choisie comme style", false, act: { [weak self] in self?.newStyle() }, draw: text("+ NOUVEAU STYLE", size: 9.5))
        y += 40
        }

        if frame.height != y { setFrameSize(NSSize(width: Self.width, height: y)) }
        removeAllToolTips()
        for c in cells { addToolTip(c.rect, owner: c.help as NSString, userData: nil) }
        needsDisplay = true
    }

    /// Un godet d'encre, avec son reflet.
    private static func pot(_ r: CGRect, _ c: NSColor) {
        let d = min(r.width, r.height) - 8, o = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
        NSColor(hex: 0x080808).setFill(); NSBezierPath(ovalIn: o.insetBy(dx: -2, dy: -2)).fill()
        c.setFill(); NSBezierPath(ovalIn: o).fill()
        NSColor(white: 1, alpha: 0.35).setFill(); NSBezierPath(ovalIn: CGRect(x: o.minX + d * 0.22, y: o.minY + d * 0.15, width: d * 0.3, height: d * 0.2)).fill()
    }

    override func draw(_ dirty: NSRect) {
        Theme.panel.setFill(); dirty.fill()
        for (t, y) in titles {
            (t as NSString).draw(at: NSPoint(x: 14, y: y), withAttributes: [.font: Theme.mono(9, bold: true), .foregroundColor: Theme.accent, .kern: 5])
        }
        for (k, c) in cells.enumerated() where c.rect.intersects(dirty) {
            let p = NSBezierPath(roundedRect: c.rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            (c.on ? Theme.accent : NSColor(hex: pressed == k ? 0x141311 : 0x292724)).setFill(); p.fill()
            NSColor(white: 1, alpha: c.on ? 0.3 : 0.08).setStroke(); p.stroke()
            c.draw(c.rect, c.on)
        }
    }

    private func hit(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return cells.firstIndex { $0.rect.contains(p) } }
    override func mouseDown(with e: NSEvent) { pressed = hit(e); needsDisplay = true }
    override func mouseUp(with e: NSEvent) {
        let k = pressed
        pressed = nil; needsDisplay = true
        if let k, k == hit(e), cells.indices.contains(k) { cells[k].act() }
    }
    override func rightMouseDown(with e: NSEvent) { if let k = hit(e) { cells[k].menu?() } }

    private final class Item: NSAccessibilityElement {
        var press: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { DispatchQueue.main.async(execute: press); return true }
    }
    override func accessibilityChildren() -> [Any]? {
        cells.map { c in
            let e = Item()
            e.setAccessibilityRole(.button)
            e.setAccessibilityParent(self)
            e.setAccessibilityLabel(c.help)
            e.setAccessibilitySelected(c.on)
            e.setAccessibilityFrame(window?.convertToScreen(convert(c.rect, to: nil)) ?? .zero)
            e.press = c.act
            return e
        }
    }
}
