import AppKit

/// Vérifie modèle, disposition et formats sans ouvrir de fenêtre : `Ramure --selftest`.
enum SelfTest {
    static func export(_ from: String, _ to: String, night: Bool) -> Int32 {
        do {
            let i = URL(fileURLWithPath: from), o = URL(fileURLWithPath: to), d = try Data(contentsOf: i)
            let m = i.pathExtension == "ramure" ? try JSONDecoder().decode(MindMap.self, from: d)
                : MindMap(root: try Formats.read(d, ext: i.pathExtension, name: i.deletingPathExtension().lastPathComponent).root)
            try MapWindow.write(m, ext: o.pathExtension, night: night, to: o)
            print("✓ \(m.root.count) idées → \(to)")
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
        let mm = try? Formats.read(Data(Formats.freeplane(r).utf8), ext: "mm", name: "x").root
        check(mm.map(shape) == shape(r.root) && mm?.children.map(\.side) == r.root.children.map(\.side), "Freeplane : aller-retour sans perte")
        var noLamp = r.root
        noLamp.mutateAll { i, _ in i.lamp = false }
        check((try? Formats.read(Data(Formats.opml(noLamp).utf8), ext: "opml", name: "x").root).map(shape) == shape(noLamp), "OPML : aller-retour sans perte")
        var md = Tour.map
        md.mutateAll { i, _ in i.lamp = false; i.text = i.text.replacingOccurrences(of: "\n", with: " "); i.note = i.note.replacingOccurrences(of: "\n\n", with: "\n") }
        check((try? Formats.read(Data(Formats.markdown(md).utf8), ext: "md", name: "x").root).map(shape) == shape(md), "Markdown : aller-retour")
        let o = Formats.outline("a\n\tb\n\t\tc\n\td\ne")
        check(o.map(shape) == [Idea("a", [Idea("b", [Idea("c")]), Idea("d")]), Idea("e")].map(shape), "texte indenté : les niveaux deviennent des branches")
        let html = "<map><node TEXT=\"r\"><node><richcontent TYPE=\"NODE\"><html><body><p>un <b>mot</b> gras</p><p>deux</p></body></html></richcontent><arrowlink/></node></node></map>"
        let h = try? Formats.read(Data(html.utf8), ext: "mm", name: "x")
        check(h?.root.children.first?.text == "un mot gras\ndeux" && h?.ignored == 1, "Freeplane : texte riche lu, flèche signalée")
        check((try? Formats.read(Data("<map><node".utf8), ext: "mm", name: "x")) == nil, "fichier abîmé : refusé, pas de carte à moitié lue")
        let json = try? JSONDecoder().decode(MindMap.self, from: JSONEncoder().encode(r))
        check(json == r, ".ramure : aller-retour identique")
        let old = try? JSONDecoder().decode(MindMap.self, from: Data(#"{"root":{"text":"x","children":[{"text":"y"}]}}"#.utf8))
        check(old?.root.children.first?.side == 1, ".ramure : champs absents tolérés")

        // Grande carte.
        let big = MindMap(root: Idea("grand", (0..<20).map { a in Idea("b\(a)", (0..<20).map { b in Idea("c\(a) \(b)", (0..<10).map { Idea("feuille \($0)") }) }) }))
        _ = Layout(big, size: Renderer.size)
        let s = Date(), bl = Layout(big, size: Renderer.size), ms = Date().timeIntervalSince(s) * 1000
        check(ms < 50, String(format: "%d idées disposées en %.1f ms", bl.nodes.count, ms))
        print(bad == 0 ? "tout est bon" : "\(bad) échec(s)")
        return bad == 0 ? 0 : 1
    }
}
