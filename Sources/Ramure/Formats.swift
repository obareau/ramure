import AppKit
import ImageIO

/// Lecture et écriture des formats des autres : Freeplane, OPML, Markdown, texte indenté.
enum Formats {
    struct Imported {
        var map: MindMap
        /// Ce que Ramure n'a pas su reprendre : nom → nombre.
        var ignored: [String: Int] = [:]
    }
    enum Failure: LocalizedError {
        case unreadable(String), empty
        var errorDescription: String? {
            switch self {
            case .unreadable(let why): return "Ce fichier n'a pas pu être lu : \(why)"
            case .empty: return "Ce fichier ne contient aucune idée."
            }
        }
    }

    static let foreign = ["mm", "opml", "md", "markdown", "txt"]

    static func read(_ data: Data, ext: String, name: String, folder: URL? = nil) throws -> Imported {
        switch ext.lowercased() {
        case "mm", "opml": return try Tree.parse(data, name: name, folder: folder)
        default:
            guard let s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw Failure.unreadable("encodage inconnu") }
            let list = outline(s)
            guard !list.isEmpty else { throw Failure.empty }
            if list.count == 1 { return Imported(map: MindMap(root: list[0])) }
            return Imported(map: MindMap(root: Idea(name, list)))
        }
    }

    // MARK: texte

    /// Titres Markdown, listes à puces ou simple texte indenté. « > » donne une note, « [x] » une idée faite.
    static func outline(_ s: String) -> [Idea] {
        var flat: [(level: Int, idea: Idea)] = []
        var heading = 0
        var indents: [Int] = []
        for raw in s.components(separatedBy: .newlines) {
            let line = raw.replacingOccurrences(of: "\t", with: "    ")
            var t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            if t.hasPrefix(">"), !flat.isEmpty {
                let n = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
                flat[flat.count - 1].idea.note += (flat[flat.count - 1].idea.note.isEmpty ? "" : "\n") + n
                continue
            }
            let hashes = t.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), t.dropFirst(hashes).first == " " {
                heading = hashes; indents = []
                flat.append((hashes, Idea(t.dropFirst(hashes).trimmingCharacters(in: .whitespaces))))
                continue
            }
            let indent = line.prefix { $0 == " " }.count
            while let l = indents.last, l >= indent { indents.removeLast() }
            indents.append(indent)
            if let r = t.range(of: #"^([-*+•]|\d+[.)])\s+"#, options: .regularExpression) { t.removeSubrange(r) }
            var idea = Idea(t)
            if t.lowercased().hasPrefix("[x] ") { idea.done = true; idea.text = String(t.dropFirst(4)) }
            else if t.hasPrefix("[ ] ") { idea.text = String(t.dropFirst(4)) }
            flat.append((heading + indents.count, idea))
        }
        var i = 0
        func take(above level: Int) -> [Idea] {
            var out: [Idea] = []
            while i < flat.count, flat[i].level > level {
                var idea = flat[i].idea
                let l = flat[i].level
                i += 1
                idea.children = take(above: l)
                out.append(idea)
            }
            return out
        }
        return take(above: -1)
    }

    private static func oneLine(_ s: String) -> String {
        s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Détail et note réunis, pour les formats qui n'ont qu'une note.
    static func fullNote(_ i: Idea) -> String {
        ([i.detail] + i.attributes.map { "\($0.name) : \($0.value)" } + [i.note]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Texte indenté, pour le presse-papiers.
    static func plain(_ i: Idea, _ depth: Int = 0) -> String {
        ([String(repeating: "\t", count: depth) + oneLine(i.text)] + i.children.map { plain($0, depth + 1) }).joined(separator: "\n")
    }

    static func markdown(_ root: Idea) -> String {
        var out: [String] = []
        func write(_ i: Idea, _ depth: Int) {
            let pad = String(repeating: "  ", count: max(0, depth - 2))
            let text = oneLine(i.text)
            if depth < 2 {
                if depth > 0 { out.append("") }
                out.append(String(repeating: "#", count: depth + 1) + " " + text)
                let note = fullNote(i)
                if i.children.first != nil || !note.isEmpty { out.append("") }
            } else { out.append(pad + "- " + (i.done ? "[x] " : "") + text) }
            for l in fullNote(i).components(separatedBy: .newlines) where !l.isEmpty { out.append((depth < 2 ? "" : pad + "  ") + "> " + l) }
            if depth < 2, !fullNote(i).isEmpty, !i.children.isEmpty { out.append("") }
            i.children.forEach { write($0, depth + 1) }
        }
        write(root, 0)
        return out.joined(separator: "\n") + "\n"
    }

    // MARK: XML

    static func escape(_ s: String) -> String {
        var o = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": o += "&amp;"
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            case "\"": o += "&quot;"
            case "\n": o += "&#10;"
            case "\t": o += "&#9;"
            default: if u.value >= 32, u.value != 0xFFFE, u.value != 0xFFFF { o.unicodeScalars.append(u) }
            }
        }
        return o
    }

    static func opml(_ root: Idea) -> String {
        func write(_ i: Idea, _ pad: String) -> String {
            var a = "text=\"\(escape(i.text))\""
            let note = fullNote(i)
            if !note.isEmpty { a += " _note=\"\(escape(note))\"" }
            if !i.link.isEmpty { a += " type=\"link\" url=\"\(escape(i.link))\"" }
            if i.done { a += " _status=\"checked\"" }
            if i.children.isEmpty { return "\(pad)<outline \(a)/>\n" }
            return "\(pad)<outline \(a)>\n" + i.children.map { write($0, pad + "  ") }.joined() + "\(pad)</outline>\n"
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head><title>\(escape(root.text))</title></head>\n  <body>\n"
            + write(root, "    ") + "  </body>\n</opml>\n"
    }

    /// Taille de lettre : le 10 de Freeplane vaut à peu près notre 11,5.
    private static let sizeRatio = 1.15

    /// `folder` : nom du dossier d'images écrit à côté du fichier.
    static func freeplane(_ map: MindMap, folder: String = "") -> String {
        func rich(_ type: String, _ t: String) -> String {
            let p = t.components(separatedBy: "\n").map { "<p>\(escape($0))</p>" }.joined()
            return "<richcontent TYPE=\"\(type)\"><html><head/><body>\(p)</body></html></richcontent>\n"
        }
        func write(_ i: Idea, _ depth: Int, first: Bool = false, loose: Bool = false) -> String {
            let pad = String(repeating: "  ", count: depth), l = map.look(of: i, at: depth)
            var a = "ID=\"ID_\(i.id.uuidString)\" TEXT=\"\(escape(i.text))\""
            if depth == 1 { a += " POSITION=\"\(map.twoSided && i.side == -1 ? "left" : "right")\"" }
            if i.folded { a += " FOLDED=\"true\"" }
            if !i.link.isEmpty { a += " LINK=\"\(escape(i.link.hasPrefix("#") ? "#ID_" + i.link.dropFirst() : i.link))\"" }
            if let c = l.ink { a += " COLOR=\"\(c.lowercased())\"" }
            if let c = l.fill { a += " BACKGROUND_COLOR=\"\(c.lowercased())\"" }
            if let s = l.shape { a += " STYLE=\"\(["bare": "fork", "card": "bubble", "rect": "rectangle", "capsule": "oval", "hexagon": "narrow_hexagon"][s.rawValue]!)\"" }
            var inside = ""
            func add(_ s: String) { inside += pad + "  " + s }
            if let c = l.edge { add("<edge COLOR=\"\(c.lowercased())\"/>\n") }
            if l.bold != nil || l.italic != nil || l.size != nil {
                add("<font" + (l.size.map { " SIZE=\"\(Int(($0 / sizeRatio).rounded()))\"" } ?? "") + (l.bold.map { " BOLD=\"\($0)\"" } ?? "")
                    + (l.italic.map { " ITALIC=\"\($0)\"" } ?? "") + "/>\n")
            }
            if let c = i.cloud { add("<cloud COLOR=\"\(c.lowercased())\" SHAPE=\"ROUND_RECT\"/>\n") }
            if first { add("<hook NAME=\"FirstGroupNode\"/>\n") }
            if !i.gathers.isEmpty { add("<hook NAME=\"SummaryNode\"/>\n") }
            if loose { add("<attribute NAME=\"accolade\" VALUE=\"\(i.gathers.map { "ID_" + $0.uuidString }.joined(separator: " "))\"/>\n") }
            if i.done { add("<icon BUILTIN=\"button_ok\"/>\n") }
            if i.lamp { add("<icon BUILTIN=\"yes\"/>\n") }
            for n in i.icons { add("<icon BUILTIN=\"\(escape(n))\"/>\n") }
            for t in i.attributes { add("<attribute NAME=\"\(escape(t.name))\" VALUE=\"\(escape(t.value))\"/>\n") }
            // Freeplane ne connaît ni l'un ni l'autre : deux attributs les gardent, et Ramure les relit.
            if i.secret { add("<attribute NAME=\"voile\" VALUE=\"oui\"/>\n") }
            if let s = i.spot { add("<attribute NAME=\"place\" VALUE=\"\(Int(s.x)) \(Int(s.y)) \(s.left ? "gauche" : "droite")\"/>\n") }
            if let k = i.canon { add("<attribute NAME=\"canon\" VALUE=\"\(escape(k.path + "#" + k.mark))\"/>\n") }
            if let s = i.seconds { add("<attribute NAME=\"durée\" VALUE=\"\(Clock.text(s))\"/>\n") }
            if let s = i.sound { add("<attribute NAME=\"son\" VALUE=\"\(escape(URL(fileURLWithPath: s.path).absoluteString))\"/>\n") }
            if let p = i.picture, let d = map.images[p.id] {
                let uri = (folder + "/" + p.id + "." + Pictures.ext(d)).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
                let w = pixelWidth(d)
                add("<hook URI=\"\(escape(uri))\" SIZE=\"\(w > 0 ? p.width / w : 1)\" NAME=\"ExternalObject\"/>\n")
            }
            if !i.detail.isEmpty { add(rich("DETAILS", i.detail)) }
            if !i.note.isEmpty { add(rich("NOTE", i.note)) }
            for r in map.arrows where r.from == i.id {
                add("<arrowlink DESTINATION=\"ID_\(r.to.uuidString)\" STARTARROW=\"\(r.both ? "DEFAULT" : "NONE")\" ENDARROW=\"DEFAULT\""
                    + (r.kind == nil && r.label.isEmpty ? "" : " MIDDLE_LABEL=\"\(escape([r.kind.map { "[\($0.rawValue)]" } ?? "", r.label].filter { !$0.isEmpty }.joined(separator: " ")))\"")
                    + (r.plug.map { " SOURCE_LABEL=\"\(escape($0))\"" } ?? "") + (r.socket.map { " TARGET_LABEL=\"\(escape($0))\"" } ?? "") + (r.color.map { " COLOR=\"\($0.lowercased())\"" } ?? "") + "/>\n")
            }
            let firsts = Set(i.children.compactMap(\.gathers.first))
            let seen = groups(i.children.map { ($0.id, !$0.gathers.isEmpty, firsts.contains($0.id), depth == 0 && map.twoSided ? $0.side ?? 1 : 1) })
            // Freeplane ne sait pas dire toutes les accolades emboîtées : celles-là gardent leur liste en attribut.
            inside += i.children.map { write($0, depth + 1, first: firsts.contains($0.id), loose: !$0.gathers.isEmpty && seen[$0.id].map(Set.init) != Set($0.gathers)) }.joined()
            return inside.isEmpty ? "\(pad)<node \(a)/>\n" : "\(pad)<node \(a)>\n\(inside)\(pad)</node>\n"
        }
        return "<map version=\"1.0.1\">\n" + write(map.root, 0) + "</map>\n"
    }

    /// Les idées réunies par chaque résumé, selon la règle de Freeplane : les sœurs qui précèdent, jusqu'à la marque de début ou au résumé d'avant.
    static func groups(_ k: [(id: UUID, sum: Bool, first: Bool, side: Int)]) -> [UUID: [UUID]] {
        guard k.contains(where: \.sum) else { return [:] }
        var level = [Int](repeating: 0, count: k.count), out: [UUID: [UUID]] = [:]
        for side in Set(k.map(\.side)) {
            var now = 1, asItem = true
            for i in k.indices where k[i].side == side {
                if !k[i].sum || asItem { now = 0; asItem = false } else { now += 1 }
                level[i] = now
            }
        }
        for i in k.indices where level[i] > 0 {
            var got: [UUID] = []
            for j in (0..<i).reversed() where k[j].side == k[i].side {
                if level[j] >= level[i] { break }
                guard level[j] == level[i] - 1 else { continue }
                got += level[j] == 0 ? [k[j].id] : out[k[j].id] ?? []
                if k[j].first { break }
            }
            out[k[i].id] = got
        }
        return out
    }

    private static func pixelWidth(_ d: Data) -> Double {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any] else { return 0 }
        return p[kCGImagePropertyPixelWidth] as? Double ?? 0
    }

    /// Page web autonome, images comprises.
    static func html(_ map: MindMap) -> String {
        func write(_ i: Idea, _ depth: Int) -> String {
            let l = map.look(of: i, at: depth)
            var css = ""
            if let c = l.ink { css += "color:\(escape(c));" }
            if let c = l.fill { css += "background:\(escape(c));padding:1px 6px;border-radius:4px;" }
            if l.bold == true { css += "font-weight:bold;" }
            if l.italic == true { css += "font-style:italic;" }
            if i.done { css += "text-decoration:line-through;opacity:.6;" }
            var t = escape(i.text).replacingOccurrences(of: "&#10;", with: "<br>")
            let u = i.link.lowercased()
            if u.hasPrefix("http://") || u.hasPrefix("https://") || u.hasPrefix("mailto:") || i.link.hasPrefix("#") { t = "<a href=\"\(escape(i.link))\">\(t)</a>" }
            var o = "<li id=\"\(i.id.uuidString)\">" + (i.secret ? "<small>[voilé]</small> " : "") + (i.lamp ? "<b class=\"v\">●</b> " : "") + i.icons.map { "<small>[\(escape(Stamps.label($0)))]</small> " }.joined()
                + "<span\(css.isEmpty ? "" : " style=\"\(css)\"")>\(t)</span>"
            if let p = i.picture, let d = map.images[p.id] {
                o += "<br><img alt=\"\" width=\"\(Int(p.width))\" src=\"data:image/\(Pictures.ext(d) == "jpg" ? "jpeg" : Pictures.ext(d));base64,\(d.base64EncodedString())\">"
            }
            if let time = i.time {
                let name = i.sound.map { "♪ " + escape($0.name) + " " } ?? ""
                o += " <small>\(name)(\(Clock.text(time)))</small>"
            }
            let note = fullNote(i)
            if !note.isEmpty { o += "<p>" + escape(note).replacingOccurrences(of: "&#10;", with: "<br>") + "</p>" }
            if !i.children.isEmpty { o += "\n<ul>\n" + i.children.map { write($0, depth + 1) }.joined() + "</ul>\n" }
            return o + "</li>\n"
        }
        return """
        <!DOCTYPE html>
        <html lang="fr"><head><meta charset="utf-8"><title>\(escape(map.root.text).replacingOccurrences(of: "&#10;", with: " "))</title>
        <style>body{background:#F1EBDF;color:#171512;font:14px/1.6 Menlo,monospace;max-width:60em;margin:3em auto;padding:0 1em}
        ul{list-style:none;border-left:2px solid #24211D;padding-left:1.2em;margin:.3em 0}p{margin:.2em 0 .6em;opacity:.75}a{color:#B84E06}.v{color:#F97316}</style></head>
        <body><ul>
        \(write(map.root, 0))</ul></body></html>

        """
    }

    /// Lit les `node` de Freeplane / FreeMind et les `outline` d'OPML.
    private final class Tree: NSObject, XMLParserDelegate {
        private var stack: [Idea] = [Idea()]
        private var rich: String?
        private var buffer = ""
        private var ignored: [String: Int] = [:]
        private var title = "", inTitle = false
        private var folder: URL?
        private var ids: [String: UUID] = [:]
        private var arrows: [(from: UUID, to: String, back: Bool, both: Bool, label: String, color: String?, plug: String?, socket: String?)] = []
        private var images: [String: Data] = [:]
        /// Styles de la carte : la clé du fichier, puis l'habit. Les réglages de base ne sont pas repris.
        private var styles: [(key: String, look: Look)] = []
        private var styleStack: [Int?] = []
        private var used: [String] = []

        static func parse(_ data: Data, name: String, folder: URL?) throws -> Imported {
            let t = Tree(), p = XMLParser(data: data)
            t.folder = folder
            p.delegate = t
            guard p.parse() else { throw Failure.unreadable("ligne \(p.lineNumber), XML mal formé") }
            let tops = t.stack[0].children
            guard !tops.isEmpty else { throw Failure.empty }
            var root = tops.count == 1 ? tops[0] : Idea(t.title.isEmpty ? name : t.title, tops)
            root.mutateAll { i, _ in i.children = t.braces(i.children) }
            let pictures = t.loadPictures()
            root.mutateAll { i, _ in
                i.picture = pictures[i.id]
                i.attributes.removeAll { a in
                    if a.name == "canon", i.canon == nil, let k = a.value.range(of: ".md#", options: .backwards) {
                        i.canon = Canon(path: a.value[..<k.lowerBound] + ".md", mark: String(a.value[k.upperBound...])); return true
                    }
                    if a.name == "place", i.spot == nil {
                        let p = a.value.split(separator: " ")
                        if p.count == 3, let x = Int(p[0]), let y = Int(p[1]), ["gauche", "droite"].contains(p[2]) {
                            let s = Spot(x: Double(x), y: Double(y), left: p[2] == "gauche")
                            if s.sane { i.spot = s; return true }
                        }
                    }
                    if a.name == "accolade", !i.gathers.isEmpty {
                        let ids = a.value.split(separator: " ").compactMap { t.ids[String($0)] }
                        if !ids.isEmpty { i.gathers = ids; return true }
                    }
                    if a.name == "voile", a.value == "oui" { i.secret = true; return true }
                    if a.name == "durée", i.seconds == nil, let s = Clock.parse(a.value) { i.seconds = s; return true }
                    if a.name == "son", i.sound == nil, let u = URL(string: a.value), let s = Sounds.load(u) { i.sound = s; return true }
                    return false
                }
                if i.link.hasPrefix("#"), let id = t.ids[String(i.link.dropFirst())] { i.link = "#" + id.uuidString }
                if let s = i.style, !t.styles.contains(where: { $0.key == s }) { i.style = nil }
                i.style = i.style.map(Tree.styleName)
            }
            var m = MindMap(root: root)
            m.images = t.images
            m.styles = t.styles.filter { (!$0.key.contains(".") || t.used.contains($0.key)) && !$0.look.isEmpty }.map { NamedStyle(name: Tree.styleName($0.key), look: $0.look) }
            m.root.mutateAll { i, _ in if let s = i.style, !m.styles.contains(where: { $0.name == s }) { i.style = nil } }
            t.applyLevels(&m)
            for a in t.arrows {
                guard let to = t.ids[a.to] else { t.skip("flèches vers une idée absente"); continue }
                var r = Arrow(from: a.back ? to : a.from, to: a.back ? a.from : to, label: a.label, both: a.both, color: a.color)
                // « [audio] texte » : un câble de patch écrit par Ramure.
                if let k = Signal.allCases.first(where: { a.label.hasPrefix("[\($0.rawValue)]") }) {
                    r.kind = k; r.plug = a.plug; r.socket = a.socket
                    r.label = String(a.label.dropFirst(k.rawValue.count + 2)).trimmingCharacters(in: .whitespaces)
                }
                m.arrows.append(r)
            }
            m.prune()
            return Imported(map: m, ignored: t.ignored)
        }

        private static func styleName(_ k: String) -> String {
            ["styles.important": "Important", "styles.topic": "Sujet", "styles.subtopic": "Sous-sujet", "styles.subsubtopic": "Détail"][k]
                ?? (k.hasPrefix("styles.") ? String(k.dropFirst(7)) : k)
        }

        private var depths: [Int: Int] = [:], auto: String?
        /// Les styles par niveau de Freeplane. Les siens vont plus loin que les quatre de Ramure : le surplus est donné aux idées elles-mêmes.
        func applyLevels(_ m: inout MindMap) {
            guard let auto, !depths.isEmpty else { return }
            func look(_ d: Int) -> Look { depths[d].map { styles[$0].look } ?? Look() }
            var deepest = 0
            m.root.mutateAll { _, d in deepest = max(deepest, d) }
            // « HEADINGS » : seules les idées qui ont des enfants sont habillées, donc rien ne vaut pour tout un niveau.
            let headings = auto == "HEADINGS", tail = deepest <= 3 || (3...deepest).allSatisfy { look($0) == look(3) }
            let shared = headings ? 0 : tail ? 4 : 3
            for d in 0..<shared { let l = look(d); if !l.isEmpty { m.setLevel(d) { $0 = l } } }
            let styled = m
            m.root.mutateAll { i, d in
                guard d >= shared, !headings || !i.children.isEmpty, !look(d).isEmpty else { return }
                i.look = styled.own(i).over(look(d))
            }
        }

        private var sums = Set<UUID>(), firsts = Set<UUID>()
        /// Retrouve les accolades d'une fratrie. Freeplane pose souvent des idées vides et invisibles pour les tenir : elles s'effacent.
        func braces(_ kids: [Idea]) -> [Idea] {
            guard kids.contains(where: { sums.contains($0.id) }) else { return kids }
            var out: [Idea] = [], open = Set<Int>()
            for k in kids {
                var k = k
                let side = k.side ?? 1, sum = sums.contains(k.id)
                if !sum, firsts.contains(k.id), k.text.isEmpty, k.children.isEmpty { open.insert(side); continue }
                if !sum, open.remove(side) != nil { firsts.insert(k.id) }
                if sum, k.text.isEmpty, k.children.count == 1 {
                    // Le vrai résumé est l'enfant unique du résumé vide.
                    let old = k.id, s = k.side
                    k = k.children[0]; k.side = s
                    sums.insert(k.id)
                    if firsts.contains(old) { firsts.insert(k.id) }
                    for (name, id) in ids where id == old { ids[name] = k.id }
                } else if sum, k.text.isEmpty { k.text = "Résumé" }
                out.append(k)
            }
            let g = Formats.groups(out.map { ($0.id, sums.contains($0.id), firsts.contains($0.id), $0.side ?? 1) })
            for i in out.indices { out[i].gathers = g[out[i].id] ?? [] }
            return out
        }

        private func skip(_ what: String) { ignored[what, default: 0] += 1 }

        private func color(_ s: String?) -> String? { s.flatMap { NSColor(css: $0)?.css } }

        private func look(_ a: [String: String]) -> Look {
            var l = Look()
            // Noir sur blanc est le défaut de Freeplane, pas un choix : le papier de nuit le rendrait illisible.
            if let c = color(a["COLOR"]), c != "#000000" { l.ink = c }
            if let c = color(a["BACKGROUND_COLOR"]), c != "#FFFFFF" { l.fill = c }
            switch a["STYLE"] {
            case "fork": l.shape = .bare
            case "bubble": l.shape = .card
            case "rectangle", "parallelogram": l.shape = .rect
            case "oval": l.shape = .capsule
            case "narrow_hexagon", "wide_hexagon": l.shape = .hexagon
            default: break
            }
            return l
        }

        /// Modifie l'habit de l'élément ouvert : un style, sinon une idée.
        private func dress(_ f: (inout Look) -> Void) {
            if let top = styleStack.last { if let k = top { f(&styles[k].look) } } else if stack.count > 1 { f(&stack[stack.count - 1].look) }
        }

        /// Notées ici, chargées une fois l'analyse finie : décoder une image pendant qu'XMLParser travaille l'interrompt.
        private var pending: [(idea: UUID, uri: String, scale: Double?)] = []
        private func picture(_ uri: String, scale: Double?) { if stack.count > 1 { pending.append((stack[stack.count - 1].id, uri, scale)) } }

        private func loadPictures() -> [UUID: Picture] {
            var out: [UUID: Picture] = [:]
            for (idea, uri, scale) in pending {
                if out[idea] != nil { skip("images en plus sur une même idée"); continue }
                guard let clean = uri.removingPercentEncoding, !uri.lowercased().hasPrefix("http") else { skip("images en ligne"); continue }
                let path = clean.hasPrefix("file:") ? URL(string: uri)?.path ?? "" : clean
                guard let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.map({ $0.appendingPathComponent(path) }),
                      let got = Pictures.load(url) else { skip("images introuvables"); continue }
                var pic = got.picture
                if let scale, scale > 0, scale.isFinite, let i = NSImage(data: got.data)?.representations.first, i.pixelsWide > 0 {
                    let w = min(1200, max(24, Double(i.pixelsWide) * scale)).rounded()
                    pic.height = max(1, (Double(i.pixelsHigh) * w / Double(i.pixelsWide)).rounded())
                    pic.width = w
                }
                images[pic.id] = got.data
                out[idea] = pic
            }
            return out
        }

        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            if rich != nil { if e == "img", let u = a["src"] { picture(u, scale: nil) }; return }
            let n = stack.count - 1
            switch e {
            case "node":
                var i = Idea(a["TEXT"] ?? "")
                i.folded = a["FOLDED"] == "true"
                i.link = a["LINK"] ?? ""
                i.side = a["POSITION"].flatMap { $0.hasSuffix("left") ? -1 : $0.hasSuffix("right") ? 1 : nil }
                i.look = look(a)
                i.style = a["STYLE_REF"] ?? a["LOCALIZED_STYLE_REF"]
                if let s = i.style { used.append(s) }
                if let id = a["ID"] { ids[id] = i.id }
                if i.text.hasPrefix("=") { skip("formules (gardées en texte)") }
                if a["ENCRYPTED_CONTENT"] != nil { skip("branches chiffrées") }
                if a["CONTENT_ID"] != nil || a["TREE_ID"] != nil { skip("clones") }
                stack.append(i)
            case "outline":
                var i = Idea(a["text"] ?? a["title"] ?? "", note: a["_note"] ?? "")
                i.link = a["url"] ?? a["htmlUrl"] ?? ""
                i.done = a["_status"] == "checked"
                stack.append(i)
            case "stylenode":
                let key = a["TEXT"] ?? a["LOCALIZED_TEXT"] ?? ""
                let group = ["styles.root_node", "styles.predefined", "styles.user-defined", "styles.AutomaticLayout"].contains(key)
                if key.isEmpty || group || key == "default" || key.hasPrefix("defaultstyle.") { styleStack.append(nil) }
                else if key.hasPrefix("AutomaticLayout.") {
                    guard let d = key == "AutomaticLayout.level.root" ? 0 : Int(key.replacingOccurrences(of: "AutomaticLayout.level,", with: "")) else { styleStack.append(nil); break }
                    styles.append((key, look(a))); styleStack.append(styles.count - 1); depths[d] = styles.count - 1
                }
                else { styles.append((key, look(a))); styleStack.append(styles.count - 1) }
            case "font":
                dress {
                    if let s = a["SIZE"].flatMap(Double.init), s > 0, s != 10 { $0.size = min(48, max(8, (s * Formats.sizeRatio * 2).rounded() / 2)) }
                    if let b = a["BOLD"] { $0.bold = b == "true" }
                    if let i = a["ITALIC"] { $0.italic = i == "true" }
                }
            case "edge": let c = color(a["COLOR"]); dress { if let c { $0.edge = c } }
            case "cloud" where n > 0: stack[n].cloud = color(a["COLOR"]) ?? "#E9B93A"
            case "attribute" where n > 0:
                if a["NAME"]?.hasPrefix("script") == true { skip("scripts (gardés en attributs)") }
                stack[n].attributes.append(Attribute(name: a["NAME"] ?? "", value: a["VALUE"] ?? ""))
            case "richcontent": rich = a["TYPE"] ?? "NODE"; buffer = ""
            case "icon" where n > 0 && styleStack.isEmpty:
                switch a["BUILTIN"] ?? "" {
                case "button_ok", "checked": stack[n].done = true
                case "yes": stack[n].lamp = true
                case "": break
                case let name: stack[n].icons.append(name)
                }
            case "arrowlink" where n > 0:
                func on(_ k: String) -> Bool? { a[k].map { $0.uppercased() != "NONE" } }
                let start = on("STARTARROW") ?? false, end = on("ENDARROW") ?? true
                arrows.append((stack[n].id, a["DESTINATION"] ?? "", start && !end, start && end,
                               a["MIDDLE_LABEL"] ?? a["SOURCE_LABEL"] ?? a["TARGET_LABEL"] ?? "", color(a["COLOR"]).flatMap { $0 == "#000000" ? nil : $0 }, a["SOURCE_LABEL"], a["TARGET_LABEL"]))
            case "hook":
                switch a["NAME"] ?? "" {
                case "ExternalObject": picture(a["URI"] ?? "", scale: a["SIZE"].flatMap(Double.init))
                case "SummaryNode" where n > 0: sums.insert(stack[n].id)
                case "FirstGroupNode" where n > 0: firsts.insert(stack[n].id)
                case "FreeNode": skip("positions libres")
                case "AutomaticLayout": auto = a["VALUE"] ?? "ALL"
                case "NodeConditionalStyles", "MapConditionalStyles": skip("styles conditionnels")
                case let h where h.contains("TimeManagement"): skip("rappels")
                case let h where h.lowercased().contains("latex"): skip("équations LaTeX")
                default: break
                }
            case "title": inTitle = true
            default: break
            }
        }

        func parser(_ p: XMLParser, foundCharacters s: String) {
            if inTitle { title += s }
            guard rich != nil else { return }
            let words = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // Un blanc au bord d'un morceau sépare deux mots, sauf en début de ligne.
            let lead = s.first?.isWhitespace == true && !buffer.isEmpty && buffer.last?.isWhitespace == false
            buffer += (lead ? " " : "") + words
            if !words.isEmpty, s.last?.isWhitespace == true { buffer += " " }
        }

        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            if let kind = rich {
                if ["p", "br", "li", "div", "tr", "h1", "h2", "h3"].contains(e) {
                    while buffer.last == " " { buffer.removeLast() }
                    buffer += "\n"
                }
                guard e == "richcontent" else { return }
                rich = nil
                let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                guard stack.count > 1, !t.isEmpty, styleStack.isEmpty else { return }
                let k = stack.count - 1
                switch kind {
                case "NODE": stack[k].text = t
                case "DETAILS": stack[k].detail = t
                default: stack[k].note += (stack[k].note.isEmpty ? "" : "\n\n") + t
                }
                return
            }
            if e == "title" { inTitle = false }
            if e == "stylenode", !styleStack.isEmpty { styleStack.removeLast() }
            if e == "node" || e == "outline", stack.count > 1 {
                let done = stack.removeLast()
                stack[stack.count - 1].children.append(done)
            }
        }
    }
}
