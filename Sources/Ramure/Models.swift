import AppKit

/// Les modèles : des cartes d'où partir. Ceux de Ramure, et ceux qu'on range soi-même dans un dossier.
struct Model {
    var name: String, line: String, map: MindMap
    /// Le fichier d'un modèle à soi ; absent pour ceux de Ramure.
    var url: URL?

    /// Une carte neuve d'après ce modèle : rien ne la relie à lui, et rien n'y est encore fait.
    func start() -> MindMap { map.renewed() }
}

extension MindMap {
    /// La même carte avec des identifiants neufs et les « fait » effacés.
    func renewed() -> MindMap {
        let c = clip([root]).fresh()
        var m = self
        m.root = c.ideas[0]
        m.arrows = c.arrows
        m.images = c.images
        m.root.mutateAll { i, _ in i.done = false }
        return m
    }
}

enum Models {
    /// Changé seulement par les contrôles automatiques.
    static var folder = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser)
        .appendingPathComponent("Ramure/Modèles", isDirectory: true)

    /// Les modèles à soi, par ordre alphabétique. Un fichier illisible est passé sous silence, pas effacé.
    static var own: [Model] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return all.filter { $0.pathExtension.lowercased() == "ramure" }.compactMap { u in
            guard let d = try? Data(contentsOf: u), let m = try? JSONDecoder().decode(MindMap.self, from: d) else { return nil }
            let n = m.root.count
            return Model(name: u.deletingPathExtension().lastPathComponent, line: n == 1 ? "1 idée" : "\(n) idées", map: m, url: u)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Un nom de fichier sans piège, ou rien s'il n'en reste rien.
    static func clean(_ s: String) -> String? {
        var t = s.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        while t.hasPrefix(".") { t.removeFirst() }
        t = String(t.prefix(60)).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }
    static func url(_ name: String) -> URL { folder.appendingPathComponent(name + ".ramure") }

    static func save(_ map: MindMap, as name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(map).write(to: url(name), options: .atomic)
    }

    // MARK: ceux de Ramure

    private static func idea(_ t: String, _ kids: [Idea] = [], _ f: (inout Idea) -> Void = { _ in }) -> Idea { var i = Idea(t, kids); f(&i); return i }
    private static func gauge(_ n: String, _ v: String) -> (inout Idea) -> Void { { $0.attributes.append(Attribute(name: n, value: v)) } }

    /// Répartit les branches des deux côtés : les premières à droite.
    private static func card(_ t: String, right: [Idea], left: [Idea] = []) -> MindMap {
        var m = MindMap(root: Idea(t, right.map { var i = $0; i.side = 1; return i } + left.map { var i = $0; i.side = -1; return i }))
        m.twoSided = !left.isEmpty
        return m
    }
    /// Pose une accolade sur tous les enfants d'une branche.
    private static func brace(_ m: inout MindMap, _ branch: String, _ text: String) {
        guard let k = m.root.children.firstIndex(where: { $0.text == branch }) else { return }
        var s = Idea(text)
        s.gathers = m.root.children[k].children.map(\.id)
        m.root.children[k].children.append(s)
    }

    static let builtIn: [Model] = {
        var project = card("Nom du projet",
            right: [idea("Pourquoi", [idea("Le problème"), idea("Ce que ça change")]),
                    idea("Étapes", [idea("Première version", [], { $0.icons = ["full-1"] }), idea("Essais", [], { $0.icons = ["full-2"] }), idea("Sortie", [], { $0.icons = ["full-3"] })])],
            left: [idea("Moyens", [idea("Avec qui"), idea("Budget", [], gauge("Dépensé", "0/10"))]),
                   idea("Risques", [idea("Ce qui peut bloquer")]) { $0.look.edge = "#D64533" }])
        brace(&project, "Étapes", "fini quand…")

        let meeting = card("Réunion du…",
            right: [idea("Ordre du jour", [idea("Premier point"), idea("Deuxième point")]),
                    idea("Décisions", [idea("On a décidé que…", [], { $0.lamp = true })]) { $0.look.edge = "#5E8C4A" }],
            left: [idea("Présents", [idea("Qui"), idea("Excusés")]),
                   idea("À faire", [idea("Quoi, par qui"), idea("Pour quand")]) { $0.look.edge = "#F97316" }])

        var choice = card("Faut-il… ?",
            right: [idea("Pour", [idea("Ce qu'on y gagne"), idea("Ce que ça permet")]) { $0.look.edge = "#5E8C4A" }],
            left: [idea("Contre", [idea("Ce que ça coûte"), idea("Ce qu'on perd")]) { $0.look.edge = "#D64533" }])
        brace(&choice, "Pour", "si on le fait")
        brace(&choice, "Contre", "si on ne le fait pas")

        var story = card("Titre de l'histoire",
            right: [idea("Début", [idea("La situation"), idea("Ce qui la bouscule")]), idea("Milieu", [idea("L'obstacle"), idea("Le retournement")]), idea("Fin", [idea("Ce qui a changé")])],
            left: [idea("Personnages", [idea("Qui veut quoi"), idea("Qui l'en empêche")]), idea("Lieux", [idea("Où, quand")])])
        story.setLevel(2) { $0.italic = true }

        let show = card("Titre de l'émission",
            right: [idea("Ouverture", [], { $0.seconds = 60 }), idea("Premier sujet", [idea("Lancement", [], { $0.seconds = 30 }), idea("Entretien", [], { $0.seconds = 480 })]),
                    idea("Pause musicale", [], { $0.seconds = 210 }), idea("Second sujet", [idea("Lancement", [], { $0.seconds = 30 }), idea("Chronique", [], { $0.seconds = 300 })]), idea("Fin", [], { $0.seconds = 45 })])

        let game = card("Nom du scénario",
            right: [idea("Scène d'ouverture", [idea("Ce que voient les joueurs")]),
                    idea("Affrontement", [idea("Adversaire A") { gauge("Init", "+2")(&$0); gauge("*PV", "6/6")(&$0) }, idea("Adversaire B") { gauge("Init", "+1")(&$0); gauge("*PV", "4/4")(&$0) }])],
            left: [idea("Rencontre d6", [idea("1-3 : rien"), idea("4-5 : une trace"), idea("6 : quelqu'un")]), idea("La vérité", [idea("Ce qu'ils ignorent")]) { $0.secret = true }])

        return [
            Model(name: "Projet", line: "but, étapes, moyens, risques", map: project),
            Model(name: "Réunion", line: "ordre du jour, décisions, suites", map: meeting),
            Model(name: "Décision", line: "le pour, le contre, la conclusion", map: choice),
            Model(name: "Histoire", line: "trois temps, personnages, lieux", map: story),
            Model(name: "Émission", line: "un conducteur déjà minuté", map: show),
            Model(name: "Partie de jeu", line: "scènes, table de rencontre, secret", map: game),
        ]
    }()
}

/// L'étagère : chaque modèle est une petite carte, qui pousse quand on passe dessus.
final class Shelf: NSWindowController, NSWindowDelegate {
    static let column = NSSize(width: 411, height: 194), gap: CGFloat = 18, columns = 2
    private let rack = Rack(), scroll = NSScrollView()
    private let open: (MindMap) -> Void

    /// Une carte posée sur l'étagère. Cliquer l'ouvre.
    final class Slot: NSView {
        let model: Model
        var act: () -> Void = {}, over: () -> Void = {}
        var on = false { didSet { if on != oldValue { on ? grow() : rest() } } }
        private let still: Renderer, area: CGRect, sprout: Sprout, night: Bool
        private var picture: NSImage?, timer: Timer?, clock = 0.0, down = false

        init(_ m: Model, night: Bool) {
            model = m; self.night = night
            still = Renderer.forExport(m.map, night: night); area = still.area; sprout = Sprout(still, m.map.arrows)
            super.init(frame: NSRect(origin: .zero, size: Shelf.column))
            setAccessibilityElement(true); setAccessibilityRole(.button)
            setAccessibilityLabel(m.name); setAccessibilityHelp("Ouvrir une nouvelle carte d'après ce modèle : \(m.line)")
            toolTip = m.url == nil ? nil : "Clic droit pour le retirer"
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        required init?(coder: NSCoder) { fatalError() }
        deinit { timer?.invalidate() }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func accessibilityPerformPress() -> Bool { act(); return true }
        override func mouseEntered(with e: NSEvent) { over() }
        override func mouseDown(with e: NSEvent) { over(); down = true; needsDisplay = true }
        override func mouseUp(with e: NSEvent) {
            guard down else { return }
            down = false; needsDisplay = true
            if bounds.contains(convert(e.locationInWindow, from: nil)) { act() }
        }
        override func viewDidMoveToWindow() { if window == nil { timer?.invalidate(); timer = nil } }

        private func grow() {
            needsDisplay = true
            // Une très grande carte reste immobile : la redessiner à chaque image ramerait.
            guard timer == nil, model.map.root.count <= 150, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            clock = 0
            let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] t in
                guard let self else { t.invalidate(); return }
                self.clock += 1 / 18
                if self.clock >= self.sprout.end { self.rest() } else { self.needsDisplay = true }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        private func rest() { timer?.invalidate(); timer = nil; needsDisplay = true }

        private func paint(_ r: Renderer, _ box: CGRect, _ c: CGContext) {
            var r = r
            r.scale = max(0.36, min(box.width / area.width, box.height / area.height))
            c.saveGState(); r.fit(c, in: box); c.restoreGState()
        }

        override func draw(_ d: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            let pal: Palette = night ? .night : .day, b = bounds.insetBy(dx: 3, dy: 3).offsetBy(dx: 0, dy: down ? 1 : 0)
            let body = NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8), foot: CGFloat = 46
            NSColor(hex: 0x23211E).setFill(); body.fill()
            c.saveGState()
            body.addClip()
            let sheet = CGRect(x: b.minX, y: b.minY, width: b.width, height: b.height - foot)
            Renderer.paper(c, sheet, pal, scale: 0.6)
            c.clip(to: sheet)
            let box = sheet.insetBy(dx: -10, dy: -6) // la marge de l'export est de trop ici
            if timer != nil { paint(sprout.at(clock), box, c) }
            else {
                if picture == nil {
                    // Deux points par point : net sur un écran Retina.
                    let size = box.size, i = NSImage(size: size)
                    if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                       let g = NSGraphicsContext(bitmapImageRep: rep)?.cgContext {
                        g.scaleBy(x: 2, y: 2); g.translateBy(x: 0, y: size.height); g.scaleBy(x: 1, y: -1)
                        NSGraphicsContext.saveGraphicsState()
                        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
                        paint(still, CGRect(origin: .zero, size: size), g)
                        NSGraphicsContext.restoreGraphicsState()
                        rep.size = size
                        i.addRepresentation(rep)
                    }
                    picture = i
                }
                picture?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            c.restoreGState()
            // L'étiquette, avec la trame que donne son nom.
            c.saveGState()
            body.addClip()
            Renderer.weave(c, model.name, CGRect(x: b.minX, y: b.maxY - foot, width: 12, height: foot), Theme.accent)
            c.restoreGState()
            let cut = NSMutableParagraphStyle()
            cut.lineBreakMode = .byTruncatingTail
            (model.name as NSString).draw(in: CGRect(x: b.minX + 22, y: b.maxY - foot + 7, width: b.width - 32, height: 18), withAttributes: [.font: Theme.mono(12.5, bold: true), .foregroundColor: on ? Theme.accent : Theme.cream, .paragraphStyle: cut])
            (model.line as NSString).draw(in: CGRect(x: b.minX + 22, y: b.maxY - foot + 25, width: b.width - 32, height: 14), withAttributes: [.font: Theme.mono(9.5), .foregroundColor: Theme.cream.withAlphaComponent(0.6), .paragraphStyle: cut])
            (on ? Theme.accent : NSColor(hex: 0x4A453E)).setStroke(); body.lineWidth = on ? 2.5 : 1; body.stroke()
        }
    }

    /// Les rangées, et le clavier : flèches, Retour, Échap.
    final class Rack: NSView {
        private(set) var slots: [Slot] = [], at = 0
        private var heads: [(String, CGFloat)] = []
        var open: (Model) -> Void = { _ in }, close: () -> Void = {}, remove: (Model) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        func fill(_ groups: [(String, [Model])], night: Bool) {
            slots.forEach { $0.removeFromSuperview() }
            slots = []; heads = []
            let w = Shelf.column.width + Shelf.gap, h = Shelf.column.height + Shelf.gap
            var y: CGFloat = 18
            for (t, models) in groups {
                heads.append((t, y)); y += 26
                for (k, m) in models.enumerated() {
                    let s = Slot(m, night: night), n = slots.count
                    s.setFrameOrigin(NSPoint(x: Shelf.gap + CGFloat(k % Shelf.columns) * w, y: y + CGFloat(k / Shelf.columns) * h))
                    s.act = { [weak self] in self?.open(m) }
                    s.over = { [weak self] in self?.choose(n) }
                    if m.url != nil {
                        let menu = NSMenu(), i = menu.addItem(withTitle: "Mettre « \(m.name) » à la corbeille", action: #selector(drop(_:)), keyEquivalent: "")
                        i.target = self; i.tag = n
                        s.menu = menu
                    }
                    addSubview(s); slots.append(s)
                }
                y += CGFloat((models.count + Shelf.columns - 1) / Shelf.columns) * h + 6
            }
            if groups.last?.1.isEmpty == true { y += 44 }
            setFrameSize(NSSize(width: Shelf.gap + CGFloat(Shelf.columns) * w, height: y))
            at = min(at, max(0, slots.count - 1))
            needsDisplay = true
        }
        @objc private func drop(_ i: NSMenuItem) { if slots.indices.contains(i.tag) { remove(slots[i.tag].model) } }

        func choose(_ n: Int) {
            guard slots.indices.contains(n) else { return }
            at = n
            for (k, s) in slots.enumerated() { s.on = k == n }
            scrollToVisible(slots[n].frame.insetBy(dx: 0, dy: -10))
        }
        /// La carte la plus proche dans cette direction.
        func move(_ dx: CGFloat, _ dy: CGFloat) {
            guard slots.indices.contains(at) else { return }
            if !slots[at].on { choose(at); return }
            let a = slots[at].frame
            let near = slots.indices.filter { k in let f = slots[k].frame; return k != at && (dx != 0 ? abs(f.midY - a.midY) < 1 && (f.midX - a.midX) * dx > 1 : (f.midY - a.midY) * dy > 1) }
            func cost(_ k: Int) -> CGFloat { let f = slots[k].frame; return abs(f.midX - a.midX) + abs(f.midY - a.midY) * 4 }
            if let k = near.min(by: { cost($0) < cost($1) }) { choose(k) }
        }
        override func keyDown(with e: NSEvent) {
            switch e.keyCode {
            case 123: move(-1, 0)
            case 124: move(1, 0)
            case 125: move(0, 1)
            case 126: move(0, -1)
            case 36, 76: if slots.indices.contains(at) { open(slots[at].model) }
            case 53: close()
            default: super.keyDown(with: e)
            }
        }
        override func draw(_ r: NSRect) {
            for (t, y) in heads { (t as NSString).draw(at: NSPoint(x: Shelf.gap + 3, y: y), withAttributes: [.font: Theme.mono(9.5, bold: true), .foregroundColor: Theme.accent, .kern: 3]) }
            if slots.allSatisfy({ $0.model.url == nil }), let y = heads.last?.1 {
                ("Ouvre une carte qui te sert souvent, puis Fichier → Enregistrer comme modèle…" as NSString)
                    .draw(at: NSPoint(x: Shelf.gap + 3, y: y + 26), withAttributes: [.font: Theme.mono(11), .foregroundColor: Theme.cream.withAlphaComponent(0.6)])
            }
        }
    }

    init(open: @escaping (MindMap) -> Void) {
        self.open = open
        let width = Self.gap + CGFloat(Self.columns) * (Self.column.width + Self.gap)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: min(730, (NSScreen.main?.visibleFrame.height ?? 800) - 60)), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: true)
        super.init(window: w)
        w.title = "Nouvelle carte d'après un modèle"
        w.appearance = NSAppearance(named: .darkAqua)
        w.titlebarAppearsTransparent = true
        w.backgroundColor = Theme.panel
        w.tabbingMode = .disallowed
        w.isReleasedWhenClosed = false
        w.contentMinSize = NSSize(width: width, height: 320); w.contentMaxSize = NSSize(width: width, height: 2000)
        w.delegate = self
        scroll.documentView = rack
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.backgroundColor = Theme.panel
        w.contentView = scroll
        w.initialFirstResponder = rack
        rack.open = { [weak self] m in self?.close(); open(m.start()) }
        rack.close = { [weak self] in self?.close() }
        rack.remove = { [weak self] m in
            guard let self, let u = m.url else { return }
            do { try FileManager.default.trashItem(at: u, resultingItemURL: nil) } catch { NSAlert(error: error).runModal() }
            self.fill()
        }
        w.center()
    }
    required init?(coder: NSCoder) { fatalError() }

    func fill() { rack.fill([("CEUX DE RAMURE", Models.builtIn), ("LES TIENS", Models.own)], night: UserDefaults.standard.bool(forKey: "nuit")) }
    func show() {
        if window?.isVisible != true { fill() }
        showWindow(nil)
        window?.makeFirstResponder(rack)
    }
    /// Un modèle a pu être ajouté depuis le Finder.
    func windowDidBecomeKey(_ n: Notification) { if Models.own.map(\.url) != rack.slots.compactMap({ $0.model.url }).map(Optional.some) { fill() } }
    func windowWillClose(_ n: Notification) { rack.slots.forEach { $0.on = false } }
}
