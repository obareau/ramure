import AppKit
import Carbon.HIToolbox

/// Vérifie modèle, disposition et formats sans ouvrir de fenêtre : `Ramure --selftest`.
enum SelfTest {
    static func export(_ from: String, _ to: String, night: Bool, all: Bool = false) -> Int32 {
        do {
            let i = URL(fileURLWithPath: from), o = URL(fileURLWithPath: to), d = try Data(contentsOf: i)
            let m = i.pathExtension == "ramure" ? try JSONDecoder().decode(MindMap.self, from: d)
                : try { let g = try Formats.read(d, ext: i.pathExtension, name: i.deletingPathExtension().lastPathComponent, folder: i.deletingLastPathComponent())
                    g.ignored.sorted { $0.key < $1.key }.forEach { print("non repris — \($0.key) : \($0.value)") }; return g.map }()
            // Une carte à secrets sort en version joueurs, sauf demande contraire.
            let n = m.secrets
            if n > 0 { print(all ? "version MJ : \(n) idées voilées comprises" : "version joueurs : \(n) idées voilées et les notes retirées (--mj pour tout garder)") }
            try MapWindow.write(n > 0 && !all ? m.forPlayers : m, ext: o.pathExtension, night: night, to: o)
            print("✓ \((n > 0 && !all ? m.forPlayers : m).root.count) idées → \(to)")
            return 0
        } catch { print("✗ \(error.localizedDescription)"); return 1 }
    }

    /// Image du README : la carte de découverte.
    static func tour(_ to: String) -> Int32 {
        do { try MapWindow.write(MindMap(root: Tour.map), ext: "png", night: false, to: URL(fileURLWithPath: to)); return 0 } catch { print(error); return 1 }
    }

    static func canon(_ folder: String, _ map: String) -> Int32 {
        let t = Date()
        guard let l = Library.scan(URL(fileURLWithPath: folder)), let d = try? Data(contentsOf: URL(fileURLWithPath: map)), let m = try? JSONDecoder().decode(MindMap.self, from: d) else { print("✗ illisible"); return 2 }
        print(String(format: "%d fiches lues en %.0f ms", l.cards.count, Date().timeIntervalSince(t) * 1000))
        var bad = 0
        m.root.walk { i in
            guard let s = l.state(i) else { return }
            if s.off { bad += 1 }
            let what: String
            switch s { case .ok, .unknown: what = "conforme"; case .draft(let t): what = "statut « \(t) »"; case .changed: what = "fiche modifiée"; case .missing: what = "fiche introuvable"; case .clash(let k): what = k.joined(separator: " ; ") }
            print((s.off ? "≠ " : "✓ ") + i.text.replacingOccurrences(of: "\n", with: " ") + " — " + what)
        }
        return bad == 0 ? 0 : 1
    }

    static func run() -> Int32 {
        var bad = 0
        func check(_ ok: Bool, _ what: String) { print((ok ? "✓ " : "✗ ") + what); if !ok { bad += 1 } }
        /// Contenu seul, sans identifiants ni côtés.
        func shape(_ i: Idea) -> String { "\(i.text)|\(i.note)|\(i.link)|\(i.done)|\(i.lamp)(" + i.children.map(shape).joined(separator: ",") + ")" }
        func overlaps(_ l: Layout) -> Int {
            var n = 0
            for i in l.nodes.indices { for j in l.nodes.indices where j > i && l.nodes[i].frame.intersects(l.nodes[j].frame) { n += 1 } }
            return n
        }

        var m = MindMap(root: Tour.map)
        let l = Layout(m, size: Renderer.size)
        check(l.nodes.count == m.root.count && overlaps(l) == 0, "disposition : tout est posé, rien ne se chevauche")
        check(Set(m.root.children.compactMap(\.side)) == [1, -1], "disposition : branches des deux côtés")
        var one = m; one.twoSided = false
        check(Layout(one, size: Renderer.size).nodes.allSatisfy { $0.side == 1 }, "disposition : tout à droite")

        // 400 opérations au hasard : l'arbre garde ses idées et ses identifiants uniques.
        var g = SystemRandomNumberGenerator(), ok = true
        for _ in 0..<400 {
            var ids: [UUID] = []
            m.root.walk { ids.append($0.id) }
            let before = m.root.count, a = ids.randomElement(using: &g)!, b = ids.randomElement(using: &g)!
            switch Int.random(in: 0..<5, using: &g) {
            case 0: m.move(a, to: b, side: -1)
            case 1: m.promote(a)
            case 2: m.demote(a)
            case 3: m.shift(a, by: Bool.random(using: &g) ? 1 : -1)
            default: m.root.mutate(a) { if $0.id != ids[0] { $0.folded.toggle() } }
            }
            var after = Set<UUID>()
            m.root.walk { after.insert($0.id) }
            let lay = Layout(m, size: Renderer.size)
            if m.root.count != before || after != Set(ids) || overlaps(lay) != 0
                || m.root.children.contains(where: { $0.side == nil }) { ok = false }
        }
        check(ok, "déplacements : 400 au hasard, aucune idée perdue, aucun chevauchement")
        let top = m.root.children[0]
        check(!m.move(top.id, to: top.id) && !m.move(m.root.id, to: top.id), "déplacements : jamais une branche dans elle-même")

        // Lâcher à la souris.
        let t = MindMap(root: Tour.map), tl = Layout(t, size: Renderer.size), w = t.root.children[0], f0 = tl[w.children[0].id]!.frame, f1 = tl[w.children[1].id]!.frame
        let d = tl.drop(at: CGPoint(x: f0.minX + 5, y: (f0.maxY + f1.minY) / 2), moving: [], twoSided: true)
        check(d == Layout.Drop(parent: w.id, before: w.children[1].id, side: 1), "glisser : entre deux sœurs, on s'insère entre les deux")
        check(tl.drop(at: CGPoint(x: 9000, y: 9000), moving: [], twoSided: true) == nil, "glisser : loin de tout, rien ne bouge")
        check(tl.neighbour(of: t.root.id, .left).flatMap { tl[$0]?.side } == -1 && tl.neighbour(of: w.id, .left) == t.root.id, "flèches : gauche et droite suivent la carte")

        // Annuler / rétablir, saisie comprise.
        let e = Editor(), u = UndoManager()
        u.groupsByEvent = false
        e.undo = u
        e.load(t)
        let start = e.map
        func step(_ f: () -> Void) { u.beginUndoGrouping(); f(); u.endUndoGrouping() }
        step { e.perform("s", select: t.root.id) { $0.root.remove(w.id) } }
        let cut = e.map
        step { e.type { $0.root.text = "a" }; e.type { $0.root.text = "ab" }; e.endTyping("t") }
        let typed = e.map
        u.undo(); let one1 = e.map == cut
        u.undo(); let two = e.map == start
        u.redo(); u.redo()
        check(one1 && two && e.map == typed && typed.root.text == "ab", "annuler : une saisie = une étape, et rétablir revient au même point")
        e.type { $0.root.text = "zzz" }; e.endTyping("t", keep: false)
        check(e.map == typed, "saisie abandonnée : la carte est intacte")

        // Formats.
        var rich = Tour.map
        rich.children[0].children[0].link = "https://exemple.fr/?a=1&b=2"
        rich.children[0].children[1].note = "« guillemets » <balise> & \"citation\"\nligne 2"
        let r = MindMap(root: rich)
        let mm = try? Formats.read(Data(Formats.freeplane(r).utf8), ext: "mm", name: "x").map.root
        check(mm.map(shape) == shape(r.root) && mm?.children.map(\.side) == r.root.children.map(\.side), "Freeplane : aller-retour sans perte")
        var noLamp = r.root
        noLamp.mutateAll { i, _ in i.lamp = false }
        check((try? Formats.read(Data(Formats.opml(noLamp).utf8), ext: "opml", name: "x").map.root).map(shape) == shape(noLamp), "OPML : aller-retour sans perte")
        var md = Tour.map
        md.mutateAll { i, _ in i.lamp = false; i.text = i.text.replacingOccurrences(of: "\n", with: " "); i.note = i.note.replacingOccurrences(of: "\n\n", with: "\n") }
        check((try? Formats.read(Data(Formats.markdown(md).utf8), ext: "md", name: "x").map.root).map(shape) == shape(md), "Markdown : aller-retour")
        let o = Formats.outline("a\n\tb\n\t\tc\n\td\ne")
        check(o.map(shape) == [Idea("a", [Idea("b", [Idea("c")]), Idea("d")]), Idea("e")].map(shape), "texte indenté : les niveaux deviennent des branches")
        let html = "<map><node TEXT=\"r\"><node><richcontent TYPE=\"NODE\"><html><body><p>un <b>mot</b> gras</p><p>deux</p></body></html></richcontent><arrowlink/></node></node></map>"
        let h = try? Formats.read(Data(html.utf8), ext: "mm", name: "x")
        check(h?.map.root.children.first?.text == "un mot gras\ndeux" && h?.ignored.values.reduce(0, +) == 1, "Freeplane : texte riche lu, flèche signalée")
        check((try? Formats.read(Data("<map><node".utf8), ext: "mm", name: "x")) == nil, "fichier abîmé : refusé, pas de carte à moitié lue")
        let json = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(r))
        check(json == r, ".ramure : aller-retour identique")
        let old = try? JSONDecoder().decode(MindMap.self, from: Data(#"{"root":{"text":"x","children":[{"text":"y"}]}}"#.utf8))
        check(old?.root.children.first?.side == 1, ".ramure : champs absents tolérés")

        extras(check)
        gestures(check)
        game(check)
        placing(check)
        bracing(check)
        leveling(check)
        growing(check)
        modeling(check)
        telling(check)
        flashing(check)
        master(check)
        lore(check)
        patch(check)
        undo(check)

        onAir(check)

        // Grande carte.
        let big = MindMap(root: Idea("grand", (0..<20).map { a in Idea("b\(a)", (0..<20).map { b in Idea("c\(a) \(b)", (0..<10).map { Idea("feuille \($0)") }) }) }))
        _ = Layout(big, size: Renderer.size)
        let s = Date(), bl = Layout(big, size: Renderer.size), ms = Date().timeIntervalSince(s) * 1000
        check(ms < 50, String(format: "%d idées disposées en %.1f ms", bl.nodes.count, ms))
        print(bad == 0 ? "tout est bon" : "\(bad) échec(s)")
        return bad == 0 ? 0 : 1
    }

    /// Couleurs, styles, images, flèches, choix multiple, filtre.
    private static func extras(_ check: (Bool, String) -> Void) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = rep.representation(using: .png, properties: [:])!, got = Pictures.prepare(png)!
        check(got.picture.width == 220 && got.picture.height == 147 && Pictures.prepare(Data("non".utf8)) == nil, "image : réduite à l'affichage, un faux fichier est refusé")

        var m = MindMap(root: Idea("centre", [Idea("a", [Idea("a1"), Idea("a2")]), Idea("b", [Idea("b1")]), Idea("c")]))
        let a = m.root.children[0].id, a1 = m.root.children[0].children[0].id, a2 = m.root.children[0].children[1].id, b = m.root.children[1].id, b1 = m.root.children[1].children[0].id
        m.images[got.picture.id] = got.data
        m.styles = [NamedStyle(name: "Alerte", look: Look(ink: "#D64533", bold: true))]
        m.root.mutate(a) {
            $0.look = Look(ink: "#3B6EA8", fill: "#F3EEE3", edge: "#5E8C4A", shape: .capsule, bold: true, italic: true, size: 23)
            $0.cloud = "#E9B93A"; $0.icons = ["idea", "full-1", "50%"]; $0.detail = "un détail"; $0.attributes = [Attribute(name: "coût", value: "12")]
        }
        m.root.mutate(a1) { $0.picture = got.picture; $0.link = "#" + b1.uuidString }
        m.root.mutate(b) { $0.style = "Alerte"; $0.look.bold = false }
        m.arrows = [Arrow(from: a1, to: b1, label: "va vers", color: "#7A5AA0"), Arrow(from: a2, to: b, both: true)]
        check(m.look(of: m.root.find(b)!, at: 1) == Look(ink: "#D64533", bold: false), "style : l'idée garde le dernier mot sur son style")

        let l = Layout(m, size: Renderer.size)
        check(l[a1]?.edge == "#5E8C4A" && l[b1]?.edge == nil, "câble : la couleur descend dans la branche, pas chez les voisines")
        check(Stamps.known.values.allSatisfy { $0.symbol.isEmpty || NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) != nil }, "tampons : tous dessinables")

        check(m.tops([a, a1, b1, m.root.id]).map(\.id) == [a, b1], "choix multiple : une branche déjà emportée ne compte pas deux fois")
        var moved = m
        for id in moved.tops([a1, a2]).map(\.id) { moved.move(id, to: b, before: b1) }
        check(moved.root.find(b)?.children.map(\.text) == ["a1", "a2", "b1"], "choix multiple : déplacées ensemble, dans l'ordre")

        var cut = m
        cut.root.remove(b); cut.prune()
        check(cut.arrows.isEmpty && cut.images.count == 1, "flèches : elles partent avec leur idée")
        cut.root.remove(a1); cut.prune()
        check(cut.images.isEmpty, "images : oubliées quand plus personne ne les montre")

        let c = m.clip([m.root.find(a)!, m.root.find(b)!]).fresh(), before = Set([a, a1, a2, b, b1])
        var ids = Set<UUID>()
        c.ideas.forEach { $0.walk { ids.insert($0.id) } }
        check(ids.isDisjoint(with: before) && c.arrows.count == 2 && c.arrows.allSatisfy { ids.contains($0.from) && ids.contains($0.to) } && c.images.count == 1
              && c.ideas[0].children[0].link == "#" + c.ideas[1].children[0].id.uuidString, "copier : flèches, liens et images suivent, identifiants neufs")

        m.root.mutate(b) { $0.folded = true }
        var r = Renderer(layout: Layout(m, size: Renderer.size))
        r.arrows = m.arrows
        check(r.layout.cover[b1] == b && r.curve(m.arrows[0]) != nil, "flèches : accrochées à la branche repliée qui cache leur bout")
        m.root.mutate(b) { $0.folded = false }

        // Aller-retour Freeplane complet, images dans un dossier voisin.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramure-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("é ssai.mm")
        try? MapWindow.write(m, ext: "mm", night: false, to: url)
        let back = (try? Data(contentsOf: url)).flatMap { try? Formats.read($0, ext: "mm", name: "x", folder: dir) }
        let n = back?.map, x = n?.root.children.first, y = n?.root.children.dropFirst().first
        check(x?.look == m.root.children[0].look && x?.cloud == "#E9B93A" && x?.icons == ["idea", "full-1", "50%"] && x?.detail == "un détail" && x?.attributes == m.root.children[0].attributes,
              "Freeplane : couleurs, forme, lettre, nuage, tampons, détail, attributs reviennent")
        check(x?.children.first?.picture == got.picture && n?.images.count == 1 && y?.look.ink == "#D64533", "Freeplane : image et couleur de style reviennent")
        check(n?.arrows.count == 2 && n?.arrows[0].label == "va vers" && n?.arrows[0].color == "#7A5AA0" && n?.arrows[0].to == y?.children.first?.id && n?.arrows[1].both == true
              && x?.children.first?.link == "#" + (y?.children.first?.id.uuidString ?? ""), "Freeplane : flèches et liens internes retrouvent leurs idées")
        check(back?.ignored.isEmpty == true, "Freeplane : rien de laissé de côté à l'aller-retour")

        let styled = """
        <map version="freeplane 1.11.1"><node TEXT="r" ID="ID_1"><hook NAME="MapStyle"><map_styles><stylenode LOCALIZED_TEXT="styles.root_node">
        <stylenode LOCALIZED_TEXT="styles.predefined"><stylenode LOCALIZED_TEXT="default" COLOR="#111111"/><stylenode LOCALIZED_TEXT="styles.important" COLOR="#ff0000"><icon BUILTIN="yes"/><font BOLD="true"/></stylenode></stylenode>
        <stylenode LOCALIZED_TEXT="styles.user-defined"><stylenode TEXT="Mien" BACKGROUND_COLOR="#00ff00" STYLE="oval"><edge COLOR="#0000ff"/></stylenode></stylenode>
        <stylenode LOCALIZED_TEXT="styles.AutomaticLayout"><stylenode LOCALIZED_TEXT="AutomaticLayout.level.root" COLOR="#123456"/></stylenode></stylenode></map_styles></hook>
        <node TEXT="n1" STYLE_REF="Mien" COLOR="#000000"/><node TEXT="n2" LOCALIZED_STYLE_REF="styles.important"/><node TEXT="=1+1"/><node TEXT="s"><hook NAME="SummaryNode"/></node></node></map>
        """
        let s = try? Formats.read(Data(styled.utf8), ext: "mm", name: "x")
        check(s?.map.styles == [NamedStyle(name: "Important", look: Look(ink: "#FF0000", bold: true)), NamedStyle(name: "Mien", look: Look(fill: "#00FF00", edge: "#0000FF", shape: .capsule))]
              && s?.map.root.children.map(\.style) == ["Mien", "Important", nil, nil] && s?.map.root.children[0].look.ink == nil && s?.map.root.lamp == false, "Freeplane : styles nommés repris, réglages de base ignorés")
        check(s?.ignored == ["formules (gardées en texte)": 1], "Freeplane : le reste est nommé, pas passé sous silence")

        let again = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(m))
        check(again == m, ".ramure : tout le nouveau revient à l'identique")
        check((try? JSONDecoder().decode(MindMap.self, from: Data(#"{"version":99,"root":{"text":"x"}}"#.utf8))) == nil, ".ramure : un fichier plus récent que l'app est refusé")

        let f = m.root.filtered([a2])
        check(f?.count == 3 && f?.children.first?.children.first?.id == a2, "filtre : les résultats et leurs parents")
        let q = MapWindow.matcher("#idée détail")
        check(q(m.root.find(a)!) && !q(m.root.find(b)!) && MapWindow.matcher("#image")(m.root.find(a1)!), "recherche : texte et critères se combinent")

        let dark = Placed(idea: { var i = Idea("x"); i.look.ink = "#171512"; return i }(), parent: nil, depth: 3, side: 1, frame: .zero, hidden: 0)
        check(Renderer.ink(dark, .night).luminance > 0.5 && Renderer.ink(dark, .day).luminance < 0.1, "couleurs : un texte noir reste lisible sur le papier de nuit")
        check(Formats.html(m).contains("data:image/png;base64,") && !Formats.html(MindMap(root: Idea("<script>"))).contains("<script>"), "page web : images incluses, texte échappé")
    }

    /// De vrais événements souris, envoyés à une carte hors écran.
    private static func gestures(_ check: (Bool, String) -> Void) {
        _ = NSApplication.shared
        let e = Editor(), u = UndoManager(), v = Canvas(editor: e)
        e.undo = u
        e.changed = { v.reload() }
        e.selected = { v.selectionChanged() }
        e.finishTyping = { v.commit() }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = v
        e.load(MindMap(root: Idea("centre", [Idea("a", [Idea("a1"), Idea("a2"), Idea("a3")]), Idea("b", [Idea("b1")])])))
        func settle() { for _ in 0..<80 { v.step(0.1) } }
        func id(_ t: String) -> UUID { var r: UUID?; e.map.root.walk { if $0.text == t { r = $0.id } }; return r! }
        func at(_ t: String) -> CGPoint { let f = v.toView(v.layout[id(t)]!.frame); return CGPoint(x: f.midX, y: f.midY) }
        func mouse(_ k: NSEvent.EventType, _ p: CGPoint, _ m: NSEvent.ModifierFlags) {
            let ev = NSEvent.mouseEvent(with: k, location: v.convert(p, to: nil), modifierFlags: m, timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            switch k { case .leftMouseDown: v.mouseDown(with: ev); case .leftMouseDragged: v.mouseDragged(with: ev); default: v.mouseUp(with: ev) }
        }
        func click(_ p: CGPoint, _ m: NSEvent.ModifierFlags = []) { mouse(.leftMouseDown, p, m); mouse(.leftMouseUp, p, m); settle() }
        func drag(_ a: CGPoint, _ b: CGPoint, _ m: NSEvent.ModifierFlags = []) {
            mouse(.leftMouseDown, a, m)
            for k in 1...8 { let t = CGFloat(k) / 8; mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), m) }
            mouse(.leftMouseUp, b, m); settle()
        }
        settle()

        click(at("a1")); click(at("a3"), .command)
        check(Set(e.chosen) == [id("a1"), id("a3")], "souris : ⌘ + clic ajoute au choix")
        click(at("a3"), .command)
        check(e.chosen == [id("a1")], "souris : ⌘ + clic une seconde fois retire")
        let f = ["a1", "a2", "a3"].map { v.toView(v.layout[id($0)]!.frame) }.reduce(CGRect.null) { $0.union($1) }
        drag(CGPoint(x: f.maxX + 12, y: f.minY - 8), CGPoint(x: f.minX + 4, y: f.maxY + 6), .shift)
        check(Set(e.chosen) == [id("a1"), id("a2"), id("a3")], "souris : ⇧ + glisser entoure les idées")
        drag(at("a2"), at("b"))
        check(e.map.root.find(id("b"))?.children.map(\.text) == ["b1", "a1", "a2", "a3"] && e.chosen.count == 3, "souris : glisser l'une emporte tout le choix")
        click(at("a2"))
        check(e.chosen == [id("a2")], "souris : un clic simple ne garde que l'idée cliquée")
        drag(at("a"), at("b1"), .option)
        check(e.map.arrows.count == 1 && e.map.arrows[0].from == id("a") && e.map.arrows[0].to == id("b1") && e.map.root.find(id("b"))?.children.count == 4, "souris : ⌥ + glisser tire une flèche sans rien déplacer")
        v.arrow = nil
        var r = Renderer(layout: v.layout)
        r.arrows = e.map.arrows
        click(v.toView(r.curve(e.map.arrows[0])!.at(0.5)))
        check(v.arrow == e.map.arrows[0].id, "souris : cliquer une flèche la choisit")
        v.delete(nil)
        check(e.map.arrows.isEmpty && e.map.root.count == 7, "clavier : supprimer n'enlève que la flèche choisie")

        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        pb.clearContents(); pb.setData(rep.representation(using: .png, properties: [:])!, forType: .png)
        click(at("a"))
        let took = v.take(pb, into: id("a"))
        settle()
        check(took && e.current.picture?.width == 120 && e.map.images.count == 1, "coller : une image habille l'idée choisie")
        let n = v.layout[id("a")]!, g = v.toView(Renderer.gripRect(n, n.frame)), c = CGPoint(x: g.midX, y: g.midY)
        drag(c, CGPoint(x: c.x + 60 * v.scale, y: c.y))
        check(abs((e.current.picture?.width ?? 0) - 180) <= 2 && abs((e.current.picture?.height ?? 0) - 90) <= 1, "souris : la poignée agrandit l'image sans la déformer")
        pb.clearContents(); pb.setString("https://exemple.fr/page", forType: .string)
        v.take(pb, into: id("a"))
        check(e.current.link == "https://exemple.fr/page" && e.current.text == "exemple.fr/page", "coller : une adresse web devient un lien")

        v.isolate(id("b")); settle()
        check(v.layout.nodes.first?.id == id("b") && v.layout.nodes.count == 5, "isoler : la branche seule à l'écran")
        v.isolate(nil); v.filter = [id("a3")]
        check(v.layout.nodes.count == 3, "filtre : à l'écran, le résultat et ses parents")
        v.filter = nil
        check(v.layout.nodes.count == e.map.root.count, "filtre levé : tout revient")
    }

    /// Durées, sons, conducteur. Le son d'essai est lu à volume nul.
    private static func flashing(_ check: (Bool, String) -> Void) {
        var m = MindMap(root: Idea("centre", [Idea("a"), Idea("b")]))
        m.capture(Idea("un"))
        let box = m.inboxID
        m.root.mutate(box!) { $0.folded = true }
        m.capture(Idea("deux"))
        check(m.root.children.count == 3 && m.inboxID == box && m.root.find(box!)?.children.map(\.text) == ["un", "deux"] && m.root.find(box!)?.folded == true, "saisie éclair : une seule branche « À ranger », qui reste repliée")

        _ = NSApplication.shared
        let one = Editor(), two = Editor(), u = UndoManager()
        one.undo = u
        one.load(MindMap(root: Idea("centre", [Idea("a"), Idea("b")])))
        two.load(MindMap(root: Idea("autre")))
        one.select(one.map.root.children[0].id)
        let base = one.map
        var open = [(one, "Une"), (two, "Deux")], made: MindMap?
        let f = Flash(editors: { open }, fresh: { made = $0 })
        f.aim()
        check(f.slots.map(\.branch) == ["À ranger", "sous « a »", "À ranger"] && f.slots.map(\.map) == ["Une", "Une", "Deux"], "saisie éclair : À ranger, l'idée choisie, puis les autres cartes")
        f.write("  \n ")
        check(!f.send() && one.map == base, "saisie éclair : rien d'écrit, rien de rangé")
        f.write("idée un"); f.send()
        check(one.map.root.children.last?.children.map(\.text) == ["idée un"] && one.selection == base.root.children[0].id, "saisie éclair : rangée sans toucher au choix en cours")
        u.undo()
        check(one.map == base, "saisie éclair : ⌘Z la retire")
        f.next(); f.write("https://exemple.fr/page"); f.send()
        let k = one.map.root.children[0].children.first
        check(k?.link == "https://exemple.fr/page" && k?.text == "exemple.fr/page", "saisie éclair : une adresse devient un lien, sous l'idée choisie")
        f.next(); f.write("ailleurs"); f.send()
        check(two.map.root.children.first?.children.first?.text == "ailleurs", "saisie éclair : Tab change de carte")
        func key(_ s: String, _ code: UInt16, _ m: NSEvent.ModifierFlags = []) {
            f.field.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
        }
        f.aim(); f.write("au clavier"); key("\t", 48); key("\t", 48); key("\u{1B}", 53)
        key("\r", 36, .shift)
        let kept = f.field.string == "au clavier\n" && f.at == 2
        key("\r", 36)
        check(kept && f.field.string.isEmpty && two.map.root.children.first?.children.last?.text == "au clavier", "saisie éclair : vraies touches Tab, Échap qui garde le texte, Retour qui range")
        open = []; f.aim(); f.write("seule"); f.send()
        check(made?.root.text == "En vrac" && made?.root.children.first?.children.first?.text == "seule", "saisie éclair : sans carte ouverte, une carte neuve")

        // Le raccourci : pris pour de vrai, puis déclenché par un évènement comme celui du système.
        var hits = 0
        let h = HotKey { hits += 1 }
        let ok = h.set(HotKey.combos[0])
        func press(_ sign: OSType) {
            var e: EventRef?, id = EventHotKeyID(signature: sign, id: 1)
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
            SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
            SendEventToEventTarget(e, GetApplicationEventTarget())
            ReleaseEvent(e)
        }
        press(HotKey.signature); press(0x41414141)
        h.set(nil)
        check(ok && hits == 1, "saisie éclair : le raccourci répond, et lui seul")
    }

    private static func telling(_ check: (Bool, String) -> Void) {
        var m = MindMap(root: Idea("C", [Idea("A", [Idea("a1"), Idea("a2")]), Idea("B", [Idea("b1")]), Idea("S", [Idea("s1")]), Idea("F", [Idea("f1")]), Idea("Z")]))
        m.twoSided = false
        let k = m.root.children
        m.root.mutate(k[2].id) { $0.secret = true }
        m.root.mutate(k[3].id) { $0.folded = true }
        m.arrows = [Arrow(from: k[0].id, to: k[1].id, label: ""), Arrow(from: k[0].id, to: k[3].children[0].id, label: "")]
        let s = Story(m, night: true)
        check(s.stops.indices.map(s.text) == ["C", "A", "a1", "a2", "B", "b1", "F", "Z", "La carte entière"], "récit : dans l'ordre de lecture, sans le voilé ni le replié")
        check(s.nextBranch(0) == 1 && s.nextBranch(2) == 4 && s.nextBranch(7) == 8 && s.nextBranch(8) == 8, "récit : branche suivante")
        check(s.previousBranch(3) == 1 && s.previousBranch(4) == 1 && s.previousBranch(1) == 0 && s.previousBranch(8) == 7 && s.previousBranch(0) == 0, "récit : branche précédente")
        let size = CGSize(width: 1440, height: 900), a = s.view(2, in: size), b = s.view(8, in: size), l = Layout(s.map, size: Renderer.size)
        check(l[k[0].children[0].id].map { a.eye == CGPoint(x: $0.frame.midX, y: $0.frame.midY) } == true && a.scale > 2, "récit : l'idée au milieu, en grand")
        let seen = CGRect(x: b.eye.x - size.width / 2 / b.scale, y: b.eye.y - size.height / 2 / b.scale, width: size.width / b.scale, height: size.height / b.scale)
        check(seen.contains(l.bounds), "récit : à la fin, toute la carte")
        check(Story.between(a, b, 0, in: size) == a && Story.between(a, b, 1, in: size) == b, "récit : le trajet part et arrive juste")
        let light = s.light(2)
        check(light[k[0].children[0].id] == nil && light[k[0].id] == 0.5 && light[k[1].id]! < 0.2 && s.light(8).isEmpty, "récit : la lumière suit l'idée")
        var big = MindMap(root: Idea("C", [Idea(String(repeating: "Une très longue idée. ", count: 60))]))
        big.twoSided = false
        let wide = Story(big, night: false), v = wide.view(1, in: size), f = Layout(wide.map, size: Renderer.size).nodes[1].frame
        check(f.width * v.scale <= size.width && f.height * v.scale <= size.height, "récit : une idée très longue tient à l'écran")
        let one = Story(MindMap(root: Idea("Seule")), night: true)
        check(one.stops.count == 1 && one.last == 0, "récit : une idée seule")

        _ = NSApplication.shared
        let w = StoryView(s)
        w.frame = CGRect(origin: .zero, size: size)
        var left = false
        w.leave = { left = true }
        func press(_ k: UInt16) { w.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: k)!) }
        press(123); let still = w.at
        press(124); w.step(0.3)
        let mid = w.now
        press(125)
        check(still == 0 && w.at == 4 && abs(w.now.eye.x - mid.eye.x) < 0.01 && abs(w.now.scale - mid.scale) < 0.01, "récit : un appui en route ne fait pas sauter la vue")
        press(119); press(124); w.step(5)
        check(w.at == s.last && w.now == b, "récit : la fin est la fin")
        press(115); press(53)
        check(w.at == 0 && left, "récit : retour au début, Échap quitte")
        for _ in 0..<2 { if let r = w.bitmapImageRepForCachingDisplay(in: w.bounds) { w.cacheDisplay(in: w.bounds, to: r) } }
    }

    private static func modeling(_ check: (Bool, String) -> Void) {
        func ids(_ m: MindMap) -> Set<UUID> { var s = Set<UUID>(); m.root.walk { s.insert($0.id) }; return s }
        for t in Models.builtIn {
            let l = Layout(t.map, size: Renderer.size), over = l.nodes.indices.contains { i in l.nodes.indices.contains { j in j > i && l.nodes[i].frame.intersects(l.nodes[j].frame) } }
            check(!over && ids(t.map).count == t.map.root.count, "modèle « \(t.name) » : rien ne se chevauche")
        }
        var m = Models.builtIn[0].map
        let a = m.root.children[0], b = m.root.children[1]
        m.images["i"] = Data([1, 2, 3])
        m.root.mutate(a.id) { $0.done = true; $0.link = "#" + b.id.uuidString; $0.picture = Picture(id: "i", width: 1, height: 1) }
        m.arrows = [Arrow(from: a.id, to: b.id, label: "x")]
        m.styles = [NamedStyle(name: "S", look: Look(bold: true))]
        m.setLevel(1) { $0.italic = true }
        let n = m.renewed(), a2 = n.root.children[0], b2 = n.root.children[1]
        check(ids(n).isDisjoint(with: ids(m)) && n.root.count == m.root.count, "modèle : la carte neuve ne partage rien avec lui")
        check(n.arrows.first?.from == a2.id && n.arrows.first?.to == b2.id && a2.link == "#" + b2.id.uuidString && b2.children.last?.gathers == b2.children.dropLast().map(\.id), "modèle : flèches, liens et accolades suivent")
        check(!a2.done && n.styles == m.styles && n.levels == m.levels && n.images == m.images && n.twoSided == m.twoSided, "modèle : styles et images gardés, rien n'est déjà fait")

        let old = Models.folder, dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramure-" + UUID().uuidString)
        Models.folder = dir
        defer { Models.folder = old; try? FileManager.default.removeItem(at: dir) }
        check(Models.own.isEmpty, "modèle : aucun au départ")
        check(Models.clean(" ../a:b/c\n ") == "-a-b-c" && Models.clean(" .. ") == nil && Models.clean("Été n°2") == "Été n°2", "modèle : nom de fichier sans piège")
        try? Models.save(m, as: "Zèbre"); try? Models.save(m, as: "Âne")
        try? Data("cassé".utf8).write(to: Models.url("Cassé"))
        let own = Models.own
        check(own.map(\.name) == ["Âne", "Zèbre"] && own.first?.map == m, "modèle : rangés, relus, un fichier abîmé ne gêne pas")

        // L'étagère au clavier.
        _ = NSApplication.shared
        let r = Shelf.Rack()
        var got: String?, shut = false
        r.open = { got = $0.name }; r.close = { shut = true }
        r.fill([("A", Models.builtIn), ("B", own)], night: true)
        func press(_ k: UInt16) { r.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: k)!) }
        press(124); press(124); press(125); press(36)
        check(got == Models.builtIn[3].name, "étagère : flèches et Retour")
        press(125); press(125); press(36)
        check(got == "Zèbre", "étagère : la flèche passe aux modèles à soi")
        press(53)
        check(shut, "étagère : Échap referme")
        r.slots.forEach { $0.on = false }
    }

    private static func growing(_ check: (Bool, String) -> Void) {
        var m = MindMap(root: Idea("centre", [Idea("a", [Idea("a1"), Idea("a2")]), Idea("b", [Idea("b1")]), Idea("secret", [Idea("caché")])]))
        let k = m.root.children, a1 = k[0].children[0].id, b1 = k[1].children[0].id
        m.twoSided = true
        m.root.mutate(k[1].id) { $0.side = -1; $0.cloud = "#E9B93A"; $0.look.fill = "#2F8F8B" }
        m.root.mutate(k[2].id) { $0.secret = true }
        m.arrows = [Arrow(from: a1, to: b1, label: "va", color: "#D64533")]
        guard let g = Grow(m, night: false) else { check(false, "carte qui pousse : se prépare"); return }
        let early = g.sprout.pose(0), late = g.sprout.pose(99), l = Layout(m, size: Renderer.size)
        check(l.nodes.allSatisfy { ($0.parent == nil) == (early.fades[$0.id] != 0) }, "carte qui pousse : au début, le centre seul")
        check(late.fades.isEmpty && l.nodes.allSatisfy { late.frames[$0.id] == $0.frame }, "carte qui pousse : à la fin, chaque idée est à sa place")
        check(stride(from: 0.0, to: 4, by: 0.05).allSatisfy { t in let p = g.sprout.pose(t); return l.nodes.allSatisfy { n in n.parent == nil || p.fades[n.id] == 0 || p.fades[n.parent!] != 0 } }, "carte qui pousse : jamais un enfant avant son parent")
        while g.step() {}
        let d = g.data
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), CGImageSourceGetStatus(s) == .statusComplete else { check(false, "carte qui pousse : GIF lisible"); return }
        let n = CGImageSourceGetCount(s)
        func wait(_ i: Int) -> Double { ((CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0 }
        check(n > 20 && (0..<n).allSatisfy { CGImageSourceCreateImageAtIndex(s, $0, nil) != nil } && wait(n - 1) >= 3, "carte qui pousse : GIF lisible, \(n) images, la dernière reste")
        // La dernière image, reconstruite par le lecteur du système, doit être la carte elle-même.
        func pixels(_ i: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
            var b = [UInt8](repeating: 0, count: w * h * 4)
            CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: i.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
            return b
        }
        if let e = CGImageSourceCreateImageAtIndex(s, n - 1, nil), let p = Renderer.forExport(m, night: false).png(), let q = NSBitmapImageRep(data: p)?.cgImage {
            let x = pixels(e, e.width, e.height), y = pixels(q, e.width, e.height)
            let off = zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            check(Double(off) / Double(x.count) < 2, "carte qui pousse : la dernière image est la carte (écart \(String(format: "%.2f", Double(off) / Double(x.count))))")
        } else { check(false, "carte qui pousse : dernière image") }
        check(Grow.data(m, night: false) == d, "carte qui pousse : même carte, même fichier")
        let seen = Grow(m.forPlayers, night: true)!
        check(seen.sprout.pose(99).frames.count == l.nodes.count - 2, "carte qui pousse : rien de voilé en version joueurs")
        check(Grow.data(MindMap(root: Idea("seule")), night: true).flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.map(CGImageSourceGetCount) == 1, "carte qui pousse : une idée seule donne une image")
    }

    private static func leveling(_ check: (Bool, String) -> Void) {
        var m = MindMap(root: Idea("centre", [Idea("a", [Idea("a1", [Idea("a2", [Idea("a3", [Idea("a4")])])])]), Idea("b", [Idea("b1")])]))
        func id(_ m: MindMap, _ t: String) -> UUID { var r: UUID?; m.root.walk { if $0.text == t { r = $0.id } }; return r! }
        func look(_ m: MindMap, _ t: String) -> Look { Layout(m, size: Renderer.size)[id(m, t)]!.idea.look }
        m.styles = [NamedStyle(name: "S", look: Look(fill: "#00FF00"))]
        m.setLevel(1) { $0 = Look(ink: "#FF0000", fill: "#0000FF", size: 23) }
        m.setLevel(5) { $0.italic = true }
        m.root.mutate(id(m, "a")) { $0.look.ink = "#111111" }
        m.root.mutate(id(m, "b")) { $0.style = "S" }
        check(look(m, "a") == Look(ink: "#111111", fill: "#0000FF", size: 23) && look(m, "b") == Look(ink: "#FF0000", fill: "#00FF00", size: 23), "niveau : l'idée passe avant son style, son style avant le niveau")
        check(look(m, "a1").isEmpty && look(m, "a2").italic == true && look(m, "a4").italic == true, "niveau : les détails valent pour tout ce qui est plus profond")
        var n = m
        n.promote(id(n, "b1"))
        check(look(n, "b1") == Look(ink: "#FF0000", fill: "#0000FF", size: 23), "niveau : une idée qui change de niveau change d'habit")
        let l = Layout(m, size: Renderer.size)
        check(l.nodes.indices.allSatisfy { i in l.nodes.indices.allSatisfy { j in j <= i || !l.nodes[i].frame.intersects(l.nodes[j].frame) } } && l[id(m, "b")]!.frame.height > Layout(MindMap(root: Idea("c", [Idea("b")])), size: Renderer.size).nodes[1].frame.height, "niveau : la place suit la taille des lettres")
        check((try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(m))) == m, "niveau : gardé dans .ramure")
        let mm = try? Formats.read(Data(Formats.freeplane(m).utf8), ext: "mm", name: "x").map
        check(mm.map { b in ["a", "b", "a1", "a4"].allSatisfy { look(b, $0) == look(m, $0) } } == true, "niveau : même allure après un aller-retour .mm")
        m.setLevel(1) { $0 = Look() }; m.setLevel(3) { $0 = Look() }
        check(m.levels.isEmpty, "niveau : effacé sans laisser de trace")

        func fp(_ value: String, _ deep: String) -> MindMap? {
            let s = "<map version=\"freeplane 1.12.1\"><node TEXT=\"r\"><hook NAME=\"MapStyle\"><map_styles><stylenode LOCALIZED_TEXT=\"styles.root_node\"><stylenode LOCALIZED_TEXT=\"styles.AutomaticLayout\"><stylenode LOCALIZED_TEXT=\"AutomaticLayout.level.root\" COLOR=\"#ff0000\"><font SIZE=\"18\"/></stylenode><stylenode LOCALIZED_TEXT=\"AutomaticLayout.level,1\" COLOR=\"#0033ff\"/><stylenode LOCALIZED_TEXT=\"AutomaticLayout.level,3\" COLOR=\"#990000\"/><stylenode LOCALIZED_TEXT=\"AutomaticLayout.level,4\" COLOR=\"\(deep)\"/></stylenode></stylenode></map_styles></hook><hook NAME=\"AutomaticLayout\" VALUE=\"\(value)\"/><node TEXT=\"p\"><node TEXT=\"q\"><node TEXT=\"s\"><node TEXT=\"t\"/></node></node></node><node TEXT=\"u\"/></node></map>"
            let got = try? Formats.read(Data(s.utf8), ext: "mm", name: "x")
            return got?.ignored.isEmpty == true ? got?.map : nil
        }
        let same = fp("ALL", "#990000"), apart = fp("ALL", "#00aa00"), heads = fp("HEADINGS", "#990000")
        check(same?.levels.map(\.ink) == ["#FF0000", "#0033FF", nil, "#990000"] && same?.root.look.isEmpty == true && same?.styles.isEmpty == true, "niveau : lu dans un fichier Freeplane")
        check(apart.map { look($0, "s").ink == "#990000" && look($0, "t").ink == "#00AA00" && $0.levels.count == 2 } == true, "niveau : au-delà de quatre, chaque idée garde sa couleur")
        check(heads.map { look($0, "p").ink == "#0033FF" && look($0, "u").ink == nil && $0.levels.isEmpty } == true, "niveau : « titres seulement » n'habille pas les feuilles")

        // La boîte à styles, en mode niveau.
        _ = NSApplication.shared
        let e = Editor(), u = UndoManager(), t = Toolbox(editor: e)
        e.undo = u
        e.load(MindMap(root: Idea("centre", [Idea("a"), Idea("b")])))
        e.select(id(e.map, "a"))
        let base = e.map
        t.toggleItalic(); t.spread()
        check(e.map.level(1) == Look(italic: true) && e.current.look.isEmpty && look(e.map, "b").italic == true, "niveau : « comme l'idée » donne son habit à toutes")
        t.whole = true; t.resize(by: 3); t.toggleBold()
        check(e.map.level(1) == Look(bold: false, italic: true, size: 16) && e.map.root.children.allSatisfy(\.look.isEmpty), "niveau : la boîte règle le niveau, pas l'idée")
        t.whole = false; t.toggleBold(); t.align()
        check(e.map.root.children.allSatisfy(\.look.isEmpty), "niveau : « tout aligner » retire les exceptions")
        while u.canUndo { u.undo() }
        check(e.map == base, "niveau : ⌘Z revient au départ")
    }

    private static func bracing(_ check: (Bool, String) -> Void) {
        func id(_ m: MindMap, _ t: String) -> UUID { var r: UUID?; m.root.walk { if $0.text == t { r = $0.id } }; return r ?? UUID() }
        func names(_ m: MindMap, _ s: String) -> [String] { m.root.find(id(m, s))?.gathers.compactMap { m.root.find($0)?.text } ?? [] }
        func order(_ m: MindMap, _ p: String) -> String { m.root.find(id(m, p))!.children.map(\.text).joined() }
        func add(_ m: inout MindMap, _ s: String, _ over: [String]) -> Bool {
            guard let g = m.gatherable(over.map { id(m, $0) }) else { return false }
            var i = Idea(s); i.gathers = g.members
            m.insert(i, in: g.parent.id, side: g.parent.children.first { $0.id == g.members[0] }?.side)
            m.tidyBraces()
            return true
        }
        func overlaps(_ l: Layout) -> Bool {
            l.nodes.indices.contains { i in l.nodes.indices.contains { j in j > i && l.nodes[i].frame.intersects(l.nodes[j].frame) } }
        }
        let base = MindMap(root: Idea("centre", [Idea("p", [Idea("a", [Idea("une branche assez longue")]), Idea("b"), Idea("c"), Idea("d"), Idea("e")]), Idea("q")]))
        var m = base
        check(add(&m, "S", ["c", "a"]) && names(m, "S") == ["a", "b", "c"] && order(m, "p") == "abcSde", "accolade : réunit la suite entière, résumé rangé derrière")
        check(m.gatherable([id(m, "c"), id(m, "d")]) == nil && m.gatherable([id(m, "a"), id(m, "q")]) == nil && m.gatherable([id(m, "S")]) == nil, "accolade : refuse d'en couper une autre, de mêler deux parents, de se doubler")
        check(add(&m, "T", ["S", "d"]) && names(m, "T") == ["a", "b", "c", "d"], "accolade : peut en contenir une autre")
        m.root.mutate(id(m, "S")) { $0.children = (0..<9).map { Idea("suite \($0)") } }
        let l = Layout(m, size: Renderer.size), s = l[id(m, "S")]!, t = l[id(m, "T")]!, far = l[id(m, "une branche assez longue")]!
        check(!overlaps(l) && s.side == l[id(m, "a")]!.side && (s.frame.midX - far.frame.midX) * s.side > 0 && (t.frame.midX - s.frame.midX) * s.side > 0, "accolade : le résumé est au large de tout, même plus haut que ses idées")
        let r = Renderer(layout: l), h = r.hooks()
        check(h.count == 2 && h[s.id]!.rect.contains(far.frame) && (h[s.id]!.tip.x - s.into(s.frame).x) * s.side < 0 && l.bounds.contains(h[t.id]!.rect), "accolade : dessinée entre les idées et leur résumé")
        check(l.neighbour(of: s.id, s.side > 0 ? .left : .right).map { m.root.find($0)!.gathers.isEmpty } == true && l.neighbour(of: id(m, "b"), s.side > 0 ? .right : .left) == s.id, "accolade : les flèches du clavier passent des idées au résumé")

        var k = base
        _ = add(&k, "S", ["b", "c"])
        var x = k
        x.shift(id(x, "c"), by: 1)
        check(names(x, "S") == ["b"] && order(x, "p") == "abSdce", "accolade : descendre par-dessus une idée du dehors fait sortir")
        x = k; x.shift(id(x, "d"), by: -1)
        check(names(x, "S") == ["b", "d", "c"], "accolade : monter parmi les idées réunies fait entrer")
        x = k; x.shift(id(x, "S"), by: 1)
        check(order(x, "p") == "adbcSe" && names(x, "S") == ["b", "c"] && x.grouped([id(x, "b"), id(x, "c")]) == [id(x, "S")], "accolade : déplacer le résumé déplace tout le groupe")
        x = k; x.move([id(x, "b"), id(x, "c")], to: id(x, "q"))
        check(order(x, "q") == "bcS" && names(x, "S") == ["b", "c"], "accolade : le groupe emporte son résumé ailleurs")
        x = k; x.move([id(x, "b")], to: id(x, "p"))
        check(names(x, "S") == ["c"] && order(x, "p") == "acSdeb", "accolade : glisser une idée plus loin la fait sortir")
        x = k; x.root.remove(id(x, "b")); x.root.remove(id(x, "c")); x.prune()
        check(order(x, "p") == "aSde" && names(x, "S").isEmpty, "accolade : sans idées, le résumé redevient une idée")
        x = k; x.root.mutate(id(x, "b")) { $0.text = "z" }; x.root.mutate(id(x, "p")) { $0.sortChildren() }; x.tidyBraces()
        check(order(x, "p") == "aczSde", "accolade : trier garde le groupe entier")
        let c = k.clip([k.root.find(id(k, "p"))!]).fresh()
        let copy = c.ideas[0].children.first { $0.text == "S" }!
        check(copy.gathers == c.ideas[0].children.filter { ["b", "c"].contains($0.text) }.map(\.id), "accolade : une copie réunit les copies")

        // Opérations au hasard : toujours une suite sans trou, du même côté, et rien de perdu.
        var g = SystemRandomNumberGenerator(), ok = true
        for _ in 0..<60 {
            var y = MindMap(root: Idea("centre", (0..<6).map { Idea("n\($0)", (0..<4).map { Idea("k\($0)") }) }))
            for _ in 0..<25 {
                var all: [Idea] = []; y.root.walk { all.append($0) }
                let i = all.randomElement(using: &g)!.id, j = all.randomElement(using: &g)!.id, n = y.root.count
                switch Int.random(in: 0..<6, using: &g) {
                case 0, 1: if let q = y.gatherable([i]) ?? y.gatherable([j]) { var s = Idea("S"); s.gathers = q.members; y.insert(s, in: q.parent.id, side: q.parent.children.first { $0.id == q.members[0] }?.side); y.prune(); ok = ok && y.root.count == n + 1 }
                case 2: y.move([i], to: j, side: Bool.random(using: &g) ? 1 : -1); y.prune(); ok = ok && y.root.count == n
                case 3: y.shift(i, by: Bool.random(using: &g) ? 1 : -1); y.prune(); ok = ok && y.root.count == n
                case 4: y.promote(i); y.prune(); ok = ok && y.root.count == n
                default: y.demote(i); y.prune(); ok = ok && y.root.count == n
                }
                y.root.walk { p in
                    for s in p.children where !s.gathers.isEmpty {
                        let line = p.children.filter { $0.gathers.isEmpty && $0.side == s.side }.map(\.id)
                        if let a = line.firstIndex(of: s.gathers[0]), a + s.gathers.count <= line.count, Array(line[a..<(a + s.gathers.count)]) == s.gathers {} else { ok = false }
                    }
                }
            }
            let l = Layout(y, size: Renderer.size)
            ok = ok && l.nodes.count == y.root.count && !overlaps(l)
            y.normalize()
            ok = ok && (try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(y))) == y
            let mm = try? Formats.read(Data(Formats.freeplane(y).utf8), ext: "mm", name: "x").map
            func groups(_ m: MindMap?) -> [[String]] { var o: [[String]] = []; m?.root.walk { i in if let m { o.append(i.gathers.compactMap { m.root.find($0)?.text }) } }; return o }
            ok = ok && groups(mm) == groups(y)
        }
        check(ok, "accolade : 1500 opérations au hasard, rien de perdu, rien ne se chevauche, .ramure et .mm fidèles")

        // Un fichier tel que Freeplane l'écrit : résumé vide dont l'enfant porte le texte.
        let fp = "<map version=\"freeplane 1.12.1\"><node TEXT=\"r\" ID=\"ID_1\"><node TEXT=\"x\" POSITION=\"bottom_or_right\" ID=\"ID_2\"/><node TEXT=\"y\" POSITION=\"bottom_or_right\" ID=\"ID_3\"><hook NAME=\"FirstGroupNode\"/></node><node TEXT=\"z\" POSITION=\"bottom_or_right\" ID=\"ID_4\"/><node TEXT=\"\" POSITION=\"bottom_or_right\" ID=\"ID_5\"><hook NAME=\"SummaryNode\"/><hook NAME=\"AlwaysUnfoldedNode\"/><node TEXT=\"bilan\" ID=\"ID_6\"/></node></node></map>"
        let got = try? Formats.read(Data(fp.utf8), ext: "mm", name: "x")
        check(got.map { names($0.map, "bilan") == ["y", "z"] && $0.map.root.count == 5 && $0.ignored.isEmpty } == true, "accolade : lue dans un fichier Freeplane")

        // Le vrai geste : choisir, réunir, écrire.
        _ = NSApplication.shared
        let e = Editor(), u = UndoManager(), v = Canvas(editor: e)
        e.undo = u
        e.changed = { v.reload() }; e.selected = { v.selectionChanged() }; e.finishTyping = { v.commit() }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 900), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = v
        e.load(base)
        e.choose([id(e.map, "b"), id(e.map, "c")])
        v.summarize()
        (w.firstResponder as? NSTextView)?.insertText("S", replacementRange: NSRange(location: 0, length: 0))
        v.commit()
        let done = names(e.map, "S") == ["b", "c"] && e.map.root.count == base.root.count + 1
        u.undo()
        check(done && e.map == base, "accolade : choisir, réunir, écrire ; un seul ⌘Z retire tout")
        e.load(base)
        e.perform("x") { m in var i = Idea("S"); i.gathers = [id(m, "b"), id(m, "c")]; m.insert(i, in: id(m, "p")) }
        e.select(id(e.map, "c"))
        v.addSibling(after: true)
        e.finishTyping()
        check(names(e.map, "S") == ["b", "c"], "accolade : une sœur laissée vide n'y reste pas")
        u.undo()
        check(e.map == base, "accolade : ⌘Z la retire")
    }

    private static func placing(_ check: (Bool, String) -> Void) {
        _ = NSApplication.shared
        let e = Editor(), u = UndoManager(), v = Canvas(editor: e)
        e.undo = u
        e.changed = { v.reload() }; e.selected = { v.selectionChanged() }; e.finishTyping = { v.commit() }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 900), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = v
        e.load(MindMap(root: Idea("centre", [Idea("a", [Idea("a1"), Idea("a2")]), Idea("b"), Idea("c")])))
        func settle() { for _ in 0..<80 { v.step(0.1) } }
        func id(_ t: String) -> UUID { var r: UUID?; e.map.root.walk { if $0.text == t { r = $0.id } }; return r! }
        func place(_ t: String) -> CGRect { v.layout[id(t)]!.frame }
        func drag(_ t: String, by d: CGPoint, _ m: NSEvent.ModifierFlags = []) {
            let f = v.toView(place(t)), a = CGPoint(x: f.midX, y: f.midY)
            func send(_ k: NSEvent.EventType, _ p: CGPoint, _ m: NSEvent.ModifierFlags) {
                let ev = NSEvent.mouseEvent(with: k, location: v.convert(p, to: nil), modifierFlags: m, timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                switch k { case .leftMouseDown: v.mouseDown(with: ev); case .leftMouseDragged: v.mouseDragged(with: ev); default: v.mouseUp(with: ev) }
            }
            let b = CGPoint(x: a.x + d.x * v.scale, y: a.y + d.y * v.scale)
            send(.leftMouseDown, a, [])
            for k in 1...6 { let t = CGFloat(k) / 6; send(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), m) }
            send(.leftMouseUp, b, m); settle()
        }
        func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.midX - b.midX) < 2 && abs(a.midY - b.midY) < 2 }
        settle()

        let a0 = place("a"), k0 = place("a1")
        drag("a", by: CGPoint(x: 30, y: 180), .shift)
        check(near(place("a"), a0.offsetBy(dx: 30, dy: 180)) && near(place("a1"), k0.offsetBy(dx: 30, dy: 180)) && e.map.parent(of: id("a"))?.id == e.map.root.id, "pose libre : ⇧ + glisser laisse l'idée là, sa branche suit, le parent ne change pas")
        let put = place("a")
        e.perform("x") { $0.insert(Idea("d"), in: $0.root.id, side: 1) }; settle()
        check(near(place("a"), put), "pose libre : une nouvelle sœur ne la déplace pas")
        u.undo(); u.undo(); settle()
        check(near(place("a"), a0) && e.map.root.find(id("a"))?.spot == nil, "pose libre : ⌘Z la remet à sa place")
        v.loose = true
        drag("a2", by: CGPoint(x: -20, y: 150))
        check(e.map.root.find(id("a2"))?.spot != nil && e.map.parent(of: id("a2"))?.text == "a", "pose libre : la touche LIBRE suffit")
        let gap = CGPoint(x: place("b").midX - place("a2").midX, y: place("b").midY - place("a2").midY)
        drag("a2", by: gap)
        check(e.map.parent(of: id("a2"))?.text == "b" && e.map.root.find(id("a2"))?.spot == nil, "pose libre : lâchée sur une idée, elle s'y range")
        drag("a", by: CGPoint(x: place("centre").midX - a0.midX - 260, y: 90))
        let n = v.layout[id("a")]!
        check(n.side == -1 && v.layout[id("a1")]!.frame.maxX < n.frame.minX, "pose libre : passée à gauche, sa branche s'ouvre à gauche")
        drag("c", by: CGPoint(x: place("centre").midX - place("c").midX, y: 260))
        let c = v.layout[id("c")]!, p = v.layout[e.map.root.id]!, (from, to, up) = Renderer.ends(p, p.frame, c, c.frame)
        check(up && from.y == p.frame.maxY && to.y == c.frame.minY, "pose libre : sous son parent, le câble passe par le bas")

        let back = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(e.map))
        let mm = try? Formats.read(Data(Formats.freeplane(e.map).utf8), ext: "mm", name: "x").map
        func spots(_ m: MindMap?) -> [Spot?] { var l: [Spot?] = []; m?.root.walk { l.append($0.spot) }; return l }
        check(back == e.map && spots(mm) == spots(e.map) && spots(mm).contains { $0 != nil }, "pose libre : gardée dans .ramure et .mm")
        check(Renderer.forExport(e.map, night: false).area.contains(c.frame), "pose libre : rien ne sort du cadre à l'export")
        var broken = e.map
        broken.root.children[0].spot = Spot(x: 1e12, y: 0, left: false)
        check((try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(broken)))?.root.children[0].spot == nil, "pose libre : une place absurde est ignorée")
    }

    private static func master(_ check: (Bool, String) -> Void) {
        var g = SystemRandomNumberGenerator()
        let two = [Idea("gauche"), Idea("droite")]
        var n = [0, 0]
        for _ in 0..<4000 { let t = Throw.flip(two, &g); if t.target == two[t.total - 1].id { n[t.total - 1] += 1 } }
        check(n[0] + n[1] == 4000 && abs(n[0] - 2000) < 200, "pièce : équitable, pile va à la première idée, face à la seconde")
        check(Throw.flip([], &g).target == nil && Throw.from(Idea("choix", two), &g)?.coin == true && Throw.from(Idea("choix", two + [Idea("x")]), &g)?.coin == false, "pièce : deux branches se jouent à pile ou face, trois au dé")
        var heavy = two; heavy[0].attributes = [Attribute(name: "poids", value: "3")]
        check(Throw.from(Idea("choix", heavy), &g)?.dice.sides == 4, "pièce : jamais quand les poids diffèrent")

        let d = Dice(count: 1, sides: 20, mod: 2), up = (0..<4000).map { _ in Throw.free(d, edge: 1, &g) }, down = (0..<4000).map { _ in Throw.free(d, edge: -1, &g) }
        func mean(_ l: [Throw]) -> Double { Double(l.map(\.total).reduce(0, +)) / Double(l.count) }
        check(up.allSatisfy { $0.faces.count == 2 && $0.total == $0.faces.max()! + 2 } && abs(mean(up) - 15.825) < 0.5 && abs(mean(down) - 9.175) < 0.5, "dé : avantage et désavantage")
        check(Throw.free(Dice(count: 3, sides: 6, mod: -1), edge: 0, &g).faces.count == 3, "dé : lancer libre")
        let v = Gauge("7/10")!
        check(v.told("-5") == "2/10" && v.told("−9") == "0/10" && v.told("+9") == "10/10" && v.told("4") == "4/10" && v.told("") == nil && v.told("-") == nil, "jauge : retirer, rendre, fixer")

        func who(_ s: String, _ b: String, _ pv: String) -> Idea { var i = Idea(s); i.attributes = [Attribute(name: "Init", value: b), Attribute(name: "Mana", value: "1/9"), Attribute(name: "*PV", value: pv)]; return i }
        let a = who("a", "+100", "5/5"), b = who("b", "+50", "0/5"), c = who("c", "−100", "5/5")
        var f = Combat()
        f.enter([c, b, a], &g)
        check(f.order.map(\.id) == [a.id, b.id, c.id] && f.now == a.id && Combat.life(a) == 2, "combat : rangé par initiative, bonus compris")
        let alive = { (id: UUID) in id != b.id }
        check(Combat.isDown(b) && f.next(up: alive) && f.now == c.id && f.round == 1 && f.next(up: alive) && f.now == a.id && f.round == 2, "combat : un combattant à terre est sauté, le tour avance")
        f.set(a.id, -200)
        check(f.now == a.id && f.order.last?.id == a.id && f.queue.first?.id == a.id, "combat : changer un score ne vole le tour de personne")
        f.enter([a, who("d", "0", "1/1")], &g)
        check(f.order.count == 4 && f.now == a.id, "combat : on y entre en route, une seule fois")
        f.keep { $0 != a.id }
        check(f.order.count == 3 && f.now == b.id, "combat : une idée supprimée en sort")
        check(!f.next { _ in false }, "combat : personne debout, on s'arrête")
    }

    private static func lore(_ check: (Bool, String) -> Void) {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("ramure-" + UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        func write(_ p: String, _ s: String) {
            let u = dir.appendingPathComponent(p)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(s.utf8).write(to: u)
        }
        let zoe = "---\nname: Zoé-7   # nom\naliases: [\"Zoé, la muette\", 'Z7', [[zoe|Z]]]\ntype: personnage\nrace: robotarii\nfaction: cgu\nstatut: canonique\ndate_revision: 2026-01-01\namis:\n  - pol\n  - \"Léa\"\n---\n\n# Zoé\n\nElle se tait.\nElle attend.\n"
        write("perso/zoe-7.md", zoe)
        write("perso/pol.md", "---\nname: Pol\nstatut: stub\n---\nPol.\n")
        write("factions/cgu.md", "---\nname: Conseil des Gouvernances Unies\naliases: [CGU]\nstatut: canonique\n---\nLe régime.\n")
        write("a/double.md", "un\n"); write("b/double.md", "deux\n")
        write("_templates/zoe.md", zoe); write("index.md", "index\n")
        guard let l = Library.scan(dir), let c = l.cards["perso/zoe-7.md"] else { check(false, "canon : dossier lu"); return }
        check(l.cards.count == 5 && c.names == ["Zoé-7", "zoe-7", "Zoé, la muette", "Z7", "zoe"] && c.front["amis"] == ["pol", "Léa"] && c.front["race"] == ["robotarii"], "canon : en-têtes lus, gabarits et index laissés de côté")
        check(l.named("ZOE 7")?.path == c.path && l.named("double") == nil && l.search("gouvern").map(\.name) == ["Conseil des Gouvernances Unies"], "canon : retrouvé par nom ou alias, jamais au hasard entre deux")
        var i = Idea("Zoé")
        check(l.state(i) == nil, "canon : une idée non liée n'a pas de voyant")
        i.canon = c.link
        i.attributes = [Attribute(name: "Race", value: "Robotarii"), Attribute(name: "Faction", value: "Conseil des gouvernances unies"), Attribute(name: "amis", value: "Pol, lea"), Attribute(name: "PV", value: "3/6")]
        check(l.state(i) == .ok, "canon : conforme, même écrit autrement")
        var j = i
        j.attributes[0].value = "humain"
        if case .clash(let k)? = l.state(j) { check(k.count == 1 && k[0].contains("robotarii"), "canon : un attribut qui contredit la fiche est nommé") } else { check(false, "canon : un attribut qui contredit la fiche est nommé") }
        var p = Idea("Pol"); p.canon = l.cards["perso/pol.md"]!.link
        check(l.state(p) == .draft("stub"), "canon : une fiche pas encore canonique se voit")

        write("perso/zoe-7.md", zoe.replacingOccurrences(of: "2026-01-01", with: "2026-12-23"))
        check(Library.scan(dir)?.state(i) == .ok, "canon : la date de révision seule ne compte pas")
        write("perso/zoe-7.md", zoe.replacingOccurrences(of: "Elle se tait.", with: "Elle parle."))
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: dir.appendingPathComponent("perso/zoe-7.md").path)
        let new = Library.scan(dir, old: l)
        let d = new?.card(i.canon!).flatMap { Library.difference(i.canon!, $0) }
        check(new?.state(i) == .changed && d?.map { ($0.gone ? "-" : "+") + $0.line } == ["-Elle se tait.", "+Elle parle."], "canon : une fiche modifiée se voit, ligne à ligne")
        try? fm.createDirectory(at: dir.appendingPathComponent("ailleurs"), withIntermediateDirectories: true)
        try? fm.moveItem(at: dir.appendingPathComponent("perso/pol.md"), to: dir.appendingPathComponent("ailleurs/pol.md"))
        try? fm.removeItem(at: dir.appendingPathComponent("perso/zoe-7.md"))
        let last = Library.scan(dir, old: new)
        check(last?.state(p) == .draft("stub") && last?.state(i) == .missing, "canon : fiche rangée ailleurs suivie, fiche supprimée signalée")
        check(Library.scan(dir.appendingPathComponent("absent")) == nil, "canon : dossier absent, aucune fausse alerte")

        var m = MindMap(root: Idea("r", [i]))
        let back = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(m))
        let mm = try? Formats.read(Data(Formats.freeplane(m).utf8), ext: "mm", name: "x").map.root.children.first
        check(back == m && mm?.canon?.path == c.path && mm?.canon?.mark == c.mark && mm?.attributes == i.attributes, "canon : gardé dans .ramure et .mm")
        m = m.forPlayers
        check(m.root.children[0].canon == nil, "canon : rien n'en passe chez les joueurs")
    }

    /// ⌘Z répond toujours, même curseur dans un texte.
    private static func undo(_ check: (Bool, String) -> Void) {
        _ = NSApplication.shared
        let e = Editor(), u = UndoManager(), v = Canvas(editor: e), p = NotePanel(editor: e), box = NSView(frame: NSRect(x: 0, y: 0, width: 1300, height: 700))
        e.undo = u
        e.changed = { v.reload(); p.refresh() }; e.selected = { v.selectionChanged(); p.refresh() }; e.finishTyping = { v.commit(); p.commit() }
        let w = NSWindow(contentRect: box.frame, styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = box
        v.frame = NSRect(x: 0, y: 0, width: 1000, height: 700); p.frame = NSRect(x: 1000, y: 0, width: 300, height: 700)
        box.addSubview(v); box.addSubview(p)
        e.load(MindMap(root: Idea("centre")))
        w.makeFirstResponder(v)
        // Comme le menu : l'action part du texte qui a le clavier et remonte.
        // Un tour de boucle entre deux gestes : c'est lui qui sépare les étapes annulables.
        func turn() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        func send(_ s: String) { turn(); _ = w.firstResponder?.tryToPerform(Selector((s)), with: nil); turn() }
        func type(_ s: String) { (w.firstResponder as? NSTextView)?.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)); turn() }
        var kids: [String] { e.map.root.children.map(\.text) }
        v.addChild(); type("un"); v.commit(); turn()
        v.addSibling(after: true); type("deux"); v.commit(); turn()
        v.addSibling(after: true)
        check(w.firstResponder is Field && kids == ["un", "deux", ""], "annuler : une idée neuve attend son texte")
        send("undo:")
        check(kids == ["un", "deux"] && w.firstResponder === v, "annuler : l'idée neuve encore vide s'en va")
        v.edit(); send("undo:")
        check(kids == ["un"] && w.firstResponder === v, "annuler : texte ouvert sans frappe, la dernière action s'annule")
        send("redo:")
        check(kids == ["un", "deux"], "annuler : rétablie")
        e.select(e.map.root.children[1].id)
        v.edit(); type("!"); send("undo:")
        check(kids == ["un", "deux"] && w.firstResponder is Field, "annuler : les frappes d'abord, le texte reste ouvert")
        send("undo:")
        check(kids == ["un"], "annuler : puis la carte")
        e.select(e.map.root.children[0].id)
        p.focus(); type("bonjour"); send("undo:")
        check(e.map.root.children[0].note.isEmpty && kids == ["un"], "annuler : dans la note, les frappes d'abord")
        send("undo:")
        check(kids.isEmpty && !u.canUndo, "annuler : dans la note, puis la carte")
        send("redo:")
        check(kids == ["un"], "annuler : rétabli depuis la note")
    }

    private static func patch(_ check: (Bool, String) -> Void) {
        let g: [(String, String, Signal)] = [("SAW", "IN", .audio), ("ENV", "CUTOFF CV", .cv), ("PITCH", "1V/OCT", .cv), ("GATE", "GATE", .gate), ("MIDI OUT", "MIDI IN", .midi), ("OUT L", "1", .audio)]
        check(g.allSatisfy { Signal.guess($0.0, $0.1) == $0.2 }, "patch : signal deviné d'après les prises")
        func module(_ t: String, _ ins: String, _ outs: String) -> Idea { var i = Idea(t); Patch.set(&i, ins: ins, outs: outs); return i }
        var vco = module("VCO", "1V/OCT, FM", "SAW, TRI")
        vco.attributes.append(Attribute(name: "PV", value: "2/4"))
        let vcf = module("VCF", "IN, CUTOFF CV", "OUT"), plain = Idea("Table")
        _ = NSApplication.shared
        let e = Editor(), u = UndoManager(), v = Canvas(editor: e)
        e.undo = u
        e.changed = { v.reload() }; e.selected = { v.selectionChanged() }; e.finishTyping = { v.commit() }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.contentView = v
        e.load(MindMap(root: Idea("rack", [vco, vcf, plain])))
        for _ in 0..<80 { v.step(0.1) }
        func hole(_ i: Idea, _ n: String, _ out: Bool) -> CGPoint { let p = v.layout[i.id]!; return v.toView(Renderer.hole(Jack(name: n, out: out), p, p.frame) ?? .zero) }
        func drag(_ a: CGPoint, _ b: CGPoint) {
            for (k, p) in [(NSEvent.EventType.leftMouseDown, a), (.leftMouseDragged, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)), (.leftMouseDragged, b), (.leftMouseUp, b)] {
                let ev = NSEvent.mouseEvent(with: k, location: v.convert(p, to: nil), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                switch k { case .leftMouseDown: v.mouseDown(with: ev); case .leftMouseDragged: v.mouseDragged(with: ev); default: v.mouseUp(with: ev) }
            }
            for _ in 0..<80 { v.step(0.1) }
        }
        let n = v.layout[vco.id]!, holes = Patch.jacks(vco).compactMap { Renderer.hole($0, n, n.frame) }
        check(holes.count == 4 && holes.allSatisfy(n.frame.contains) && Renderer.parts(vco, 1).rows.map(\.index) == [2], "patch : prises posées dans le module, jauge toujours là")
        drag(hole(vcf, "IN", false), hole(vco, "SAW", true))
        let a = e.map.arrows.first
        check(e.map.arrows.count == 1 && a?.from == vco.id && a?.plug == "SAW" && a?.to == vcf.id && a?.socket == "IN" && a?.kind == .audio && e.map.root.children.count == 3, "patch : tiré à l'envers, le câble va quand même de la sortie à l'entrée")
        drag(hole(vco, "TRI", true), hole(vcf, "IN", false))
        drag(hole(vco, "TRI", true), hole(vcf, "OUT", true))
        drag(hole(vco, "FM", false), hole(vcf, "CUTOFF CV", false))
        check(e.map.arrows.count == 1, "patch : prise occupée, deux sorties, deux entrées : refusé")
        drag(hole(vco, "SAW", true), hole(vcf, "CUTOFF CV", false))
        drag(hole(vco, "TRI", true), hole(vco, "FM", false))
        check(e.map.arrows.count == 3 && e.map.arrows[1].kind == .cv && e.map.arrows[2].from == e.map.arrows[2].to, "patch : une sortie alimente deux entrées, un module se branche sur lui-même")
        u.undo(); u.redo()
        let sheet = Patch.sheet(e.map)
        check(sheet.contains("VCO · SAW") && sheet.contains("→  VCF · IN") && sheet.hasPrefix("AUDIO") && sheet.contains("\nCV\n"), "patch : feuille rangée par signal")
        let r = Renderer.forExport(e.map, night: true)
        check(e.map.arrows.allSatisfy { r.curve($0).map { r.area.contains($0.a) && r.area.contains($0.at(0.5)) } == true }, "patch : tous les câbles tiennent dans l'export")
        let back = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(e.map))
        let mm = try? Formats.read(Data(Formats.freeplane(e.map).utf8), ext: "mm", name: "x")
        check(back == e.map && mm?.map.arrows.map(\.kind) == e.map.arrows.map(\.kind) && mm?.map.arrows.map(\.plug) == e.map.arrows.map(\.plug) && mm?.map.arrows.map(\.socket) == e.map.arrows.map(\.socket) && mm?.ignored.isEmpty == true, "patch : gardé dans .ramure et .mm")
        e.perform("x") { $0.root.remove(vcf.id) }
        check(e.map.arrows.count == 1, "patch : les câbles d'un module supprimé partent avec lui")
    }

    private static func game(_ check: (Bool, String) -> Void) {
        let ok: [(String, Dice?)] = [("2d6+3", Dice(count: 2, sides: 6, mod: 3)), ("Rencontre d20", Dice(count: 1, sides: 20, mod: 0)), ("d%", Dice(count: 1, sides: 100, mod: 0)),
                                     ("1D8 − 1", Dice(count: 1, sides: 8, mod: -1)), ("0d6", nil), ("d1", nil), ("abcd6", nil), ("rien", nil)]
        check(ok.allSatisfy { Dice.find($0.0) == $0.1 }, "dé : lu dans un texte, refusé si douteux")
        var g = SystemRandomNumberGenerator()
        let many = (0..<4000).map { _ in Dice(count: 2, sides: 6, mod: 3).roll(&g) }
        check(many.allSatisfy { $0.count == 2 && $0.allSatisfy((1...6).contains) } && Set(many.map { $0[0] }).count == 6, "dé : toutes les faces sortent, aucune autre")

        // Table : 2d6 pondère 7 bien plus que 2 ; une ligne sortie ne revient pas.
        var table = Idea("Rencontre 2d6", [Idea("2-6 : loups"), Idea("7 : rien"), Idea("8–12 : ogre")])
        check(Throw.ranges(table.children) == [2...6, 7...7, 8...12] && Throw.ranges([Idea("1 : a"), Idea("3 : b")]) == nil && Throw.ranges([Idea("01-50 a"), Idea("51-00 b")]) == [1...50, 51...100], "table : tranches lues, trous refusés, 00 vaut 100")
        var hits = [UUID: Int]()
        for _ in 0..<6000 { if let t = Throw.from(table, &g), let id = t.target { hits[id, default: 0] += 1; if t.dice.sides != 6 { hits[UUID()] = 1 } } }
        let share = table.children.map { Double(hits[$0.id] ?? 0) / 6000 }
        check(hits.count == 3 && abs(share[0] - 15.0 / 36) < 0.04 && abs(share[1] - 6.0 / 36) < 0.03, "table : les chances sont celles du dé écrit")
        table.children[0].done = true
        check((0..<300).allSatisfy { _ in Throw.from(table, &g)?.target != table.children[0].id }, "table : une ligne déjà sortie ne revient pas")
        for k in table.children.indices { table.children[k].done = true }
        check(Throw.from(table, &g) == nil, "table : tout est sorti, rien n'est tiré")
        var bag = Idea("sac", [Idea("a"), Idea("b")])
        bag.children[0].attributes = [Attribute(name: "Poids", value: "0")]
        check((0..<200).allSatisfy { _ in Throw.from(bag, &g)?.target == bag.children[1].id }, "tirage : l'attribut poids compte")

        check(Gauge("12/20")?.moved(1) == "13/20" && Gauge("0/6")?.moved(-1) == "0/6" && Gauge("6/6")?.moved(1) == "6/6" && Gauge("7/6") == nil && Gauge("24/12/2026") == nil && Gauge("a/b") == nil, "jauge : bornée, et une date n'en est pas une")

        // Voile : rien ne doit filtrer, sous aucun format.
        var trap = Idea("SECRET-piège", [Idea("SECRET-dessous")]), room = Idea("Salle", [Idea("Coffre")])
        trap.secret = true; trap.style = "SECRET-style"; trap.children[0].picture = Picture(id: "SECRET-image", width: 10, height: 10)
        room.attributes = [Attribute(name: "*PV", value: "SECRET"), Attribute(name: "PV", value: "3/4")]; room.note = "SECRET-note"; room.link = "/SECRET/chemin"; room.children[0].link = "#" + trap.id.uuidString
        var m = MindMap(root: Idea("Donjon", [room, trap]))
        m.images["SECRET-image"] = Data([1]); m.styles = [NamedStyle(name: "SECRET-style", look: Look())]
        m.arrows = [Arrow(from: room.id, to: trap.id, label: "SECRET-flèche")]
        let p = m.forPlayers
        var texts = [Formats.markdown(p.root), Formats.opml(p.root), Formats.html(p), Formats.plain(p.root), Formats.freeplane(p, folder: "x")]
        texts.append((try? JSONEncoder().encode(p)).map { String(decoding: $0, as: UTF8.self) } ?? "SECRET")
        check(m.secrets == 2 && texts.allSatisfy { !$0.contains("SECRET") && !$0.contains(trap.id.uuidString) && $0.contains("Coffre") }, "voile : aucun secret dans les six formats de la version joueurs")
        check(p.root.children[0].attributes.map(\.name) == ["PV"] && Combat.life(room) == 1, "voile : un attribut à étoile reste chez le MJ")
        check(m.isVeiled(trap.children[0].id) && !m.isVeiled(room.id), "voile : la branche suit")
        var nest = MindMap(root: Idea("r", [Idea("a", [Idea("b", [Idea("c")]), Idea("d")])]))
        let a = nest.root.children[0], b = a.children[0], c = b.children[0], d = a.children[1]
        nest.root.mutate(a.id) { $0.secret = true }
        nest.unveil(c.id)
        check(!nest.isVeiled(a.id) && !nest.isVeiled(b.id) && !nest.isVeiled(c.id) && nest.isVeiled(d.id), "voile : dévoiler une idée enfouie laisse ses voisines cachées")
        if let q = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(m)) { check(q.secrets == 2, "voile : gardé dans .ramure") } else { check(false, "voile : gardé dans .ramure") }
        let back = try? Formats.read(Data(Formats.freeplane(m, folder: "x").utf8), ext: "mm", name: "x", folder: nil).map
        check(back?.secrets == 2, "voile : aller-retour .mm")
        check(Rundown(m.root, twoSided: false).steps.filter(\.veiled).count == 2, "voile : signalé dans le conducteur")
    }

    private static func onAir(_ check: (Bool, String) -> Void) {
        UserDefaults.standard.setVolatileDomain(["volume": 0.0], forName: UserDefaults.argumentDomain)
        let good: [(String, Double?)] = [("3", 180), ("3:20", 200), ("1:02:03", 3723), ("90s", 90), ("2m30", 150), ("2 min", 120), ("1h15", 4500), ("1,5", 90),
                                         ("", nil), ("abc", nil), ("3:75", nil), ("-2", nil), ("0", nil), ("30:", nil), ("5s3", nil), ("99999h", nil)]
        check(good.allSatisfy { Clock.parse($0.0) == $0.1 } && [59.0, 200, 3723, 36000].allSatisfy { Clock.parse(Clock.text($0)) == $0 }, "durées : lues, refusées si douteuses, et relues telles qu'affichées")

        // Un WAV d'une seconde muette puis une seconde de son.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramure-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("é ssai.wav"), n = 44100 * 2
        func le(_ v: Int, _ size: Int) -> Data { Data((0..<size).map { UInt8((v >> (8 * $0)) & 255) }) }
        var wav = Data("RIFF".utf8)
        wav.append(le(36 + n * 2, 4)); wav.append(Data("WAVEfmt ".utf8))
        for (v, size) in [(16, 4), (1, 2), (1, 2), (44100, 4), (88200, 4), (2, 2), (16, 2)] { wav.append(le(v, size)) }
        wav.append(Data("data".utf8)); wav.append(le(n * 2, 4))
        for k in 0..<n {
            let x: Int = k < n / 2 ? 0 : Int(8000 * sin(Double(k) * 0.06))
            wav.append(le(x & 0xFFFF, 2))
        }
        try? wav.write(to: url)
        guard let sound = Sounds.load(url) else { check(false, "son : fichier lu"); return }
        let w = Array(Waves.measure(url) ?? Data())
        check(abs(sound.seconds - 2) < 0.11 && w.count == Waves.count && w[20] < 10 && w[120] > 200, "son : durée juste, l'onde montre le silence puis le son")
        try? Data("pas du son".utf8).write(to: dir.appendingPathComponent("faux.mp3"))
        check(Sounds.load(dir.appendingPathComponent("faux.mp3")) == nil, "son : un faux fichier est refusé")
        let moved = dir.appendingPathComponent("ailleurs.wav")
        try? FileManager.default.moveItem(at: url, to: moved)
        check(Sounds.find(sound, home: nil)?.lastPathComponent == "ailleurs.wav", "son : retrouvé après un déplacement")
        try? FileManager.default.moveItem(at: moved, to: url)
        var lost = sound; lost.mark = nil; lost.path = "/absent/é ssai.wav"
        check(Sounds.find(lost, home: nil) == nil && Sounds.find(lost, home: dir) != nil, "son : retrouvé à côté de la carte, sinon déclaré perdu")

        // Émission : intro 1:00 ; interview 10:00 pour toute la branche, avec une question à 2:00 ; un son de 2 s ; rien de prévu.
        var intro = Idea("intro"), talk = Idea("interview", [Idea("q1"), Idea("q2")]), song = Idea("morceau"), left = Idea("gauche")
        intro.seconds = 60; talk.seconds = 600; talk.children[0].seconds = 120; song.sound = sound; left.side = -1; left.seconds = 30
        intro.side = 1; talk.side = 1; song.side = 1
        var m = MindMap(root: Idea("émission", [left, intro, talk, song]))
        let r = Rundown(m.root, twoSided: true)
        check(r.steps.map(\.idea.text) == ["émission", "intro", "interview", "q1", "q2", "morceau", "gauche"], "conducteur : le côté droit d'abord, de haut en bas")
        check(abs(r.total - 692) < 0.2 && r.steps[2].start == 60 && r.steps[2].end == 660 && r.steps[4].start == 180 && r.steps[4].end == 660 && r.steps[5].start == 660, "conducteur : la durée d'un parent vaut pour sa branche")
        check(r.late(1, 30) == 0 && r.late(1, 75) == 15 && r.late(4, 100) == -80 && r.late(4, 400) == 0 && abs(r.left(5, 0) - 32) < 0.2, "conducteur : retard, avance et reste")
        check(Rundown(Idea("a", [Idea("b")]), twoSided: false).late(1, 500) == 0, "conducteur : sans durée, pas de retard")
        var sw = Stopwatch()
        let t0 = Date(timeIntervalSince1970: 1000)
        sw.toggle(t0); sw.toggle(t0 + 10); sw.toggle(t0 + 50)
        check(sw.read(t0 + 55) == 15 && sw.running, "chronomètre : les pauses ne comptent pas")

        let mm = dir.appendingPathComponent("x.mm")
        try? MapWindow.write(m, ext: "mm", night: false, to: mm)
        let back = (try? Data(contentsOf: mm)).flatMap { try? Formats.read($0, ext: "mm", name: "x", folder: dir) }?.map.root
        check(back?.children.first { $0.text == "interview" }?.seconds == 600 && back?.children.first { $0.text == "morceau" }?.sound?.path == sound.path
              && back?.children.allSatisfy { $0.attributes.isEmpty } == true, "Freeplane : durées et sons reviennent")
        check((try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(m))) == m, ".ramure : durées et sons reviennent à l'identique")

        // Le conducteur au clavier.
        let e = Editor()
        e.load(m)
        let c = Conductor(editor: e)
        c.frame = NSRect(x: 0, y: 0, width: 1240, height: 780)
        func key(_ code: UInt16, _ s: String = "") {
            c.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
        }
        c.open(branch: nil, from: m.root.children.first { $0.text == "interview" }!.id)
        check(c.at == 2, "conducteur : s'ouvre sur l'idée choisie")
        key(124); key(124); key(123)
        check(c.at == 3 && !c.busy, "conducteur : flèches pour avancer et reculer")
        key(49); check(c.busy, "conducteur : Espace lance le chronomètre")
        e.perform("x") { $0.root.children.removeAll { $0.text == "intro" } }
        c.reload()
        c.open(branch: nil, from: e.map.root.id)
        check(c.step.idea.text == "q1" && c.busy, "conducteur : rouvert en cours d'émission, il reprend où il en était")
        key(119); key(123)
        let song2 = c.step.idea
        key(36)
        check(song2.text == "morceau" && Player.shared.idea == song2.id && Player.shared.playing, "conducteur : Retour lance le son")
        key(124); check(Player.shared.playing, "conducteur : passer à la suite ne coupe pas le son")
        key(36); check(Player.shared.idea == nil, "conducteur : Retour l'arrête")
        key(15, "r"); check(c.at == 0 && !c.busy, "conducteur : R remet à zéro")
        for size in [NSSize(width: 1000, height: 560), NSSize(width: 2560, height: 1440)] {
            c.frame.size = size
            for k in c.plan.steps.indices { c.go(k); c.layoutSubtreeIfNeeded() }
        }
        c.close()

        m.root.children[0].sound = sound
        let f = MapWindow.matcher("#son #durée")
        check(f(m.root.children[0]) && !f(Idea("x")) && Renderer.forExport(m, night: false).png() != nil, "recherche : #son et #durée")
    }
}
