import AppKit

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
        check(m.look(of: m.root.find(b)!) == Look(ink: "#D64533", bold: false), "style : l'idée garde le dernier mot sur son style")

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
        check(s?.ignored == ["formules (gardées en texte)": 1, "accolades de résumé": 1], "Freeplane : le reste est nommé, pas passé sous silence")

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
        room.note = "SECRET-note"; room.link = "/SECRET/chemin"; room.children[0].link = "#" + trap.id.uuidString
        var m = MindMap(root: Idea("Donjon", [room, trap]))
        m.images["SECRET-image"] = Data([1]); m.styles = [NamedStyle(name: "SECRET-style", look: Look())]
        m.arrows = [Arrow(from: room.id, to: trap.id, label: "SECRET-flèche")]
        let p = m.forPlayers
        var texts = [Formats.markdown(p.root), Formats.opml(p.root), Formats.html(p), Formats.plain(p.root), Formats.freeplane(p, folder: "x")]
        texts.append((try? JSONEncoder().encode(p)).map { String(decoding: $0, as: UTF8.self) } ?? "SECRET")
        check(m.secrets == 2 && texts.allSatisfy { !$0.contains("SECRET") && !$0.contains(trap.id.uuidString) && $0.contains("Coffre") }, "voile : aucun secret dans les six formats de la version joueurs")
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
