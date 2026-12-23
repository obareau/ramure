import Foundation

/// Lecture et écriture des formats des autres : Freeplane, OPML, Markdown, texte indenté.
enum Formats {
    struct Imported { var root: Idea; var ignored = 0 }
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

    static func read(_ data: Data, ext: String, name: String) throws -> Imported {
        switch ext.lowercased() {
        case "mm", "opml": return try Tree.parse(data, name: name)
        default:
            guard let s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw Failure.unreadable("encodage inconnu") }
            let list = outline(s)
            guard !list.isEmpty else { throw Failure.empty }
            if list.count == 1 { return Imported(root: list[0]) }
            return Imported(root: Idea(name, list))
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
                if i.children.first != nil || !i.note.isEmpty { out.append("") }
            } else { out.append(pad + "- " + (i.done ? "[x] " : "") + text) }
            for l in i.note.components(separatedBy: .newlines) where !l.isEmpty { out.append((depth < 2 ? "" : pad + "  ") + "> " + l) }
            if depth < 2, !i.note.isEmpty, !i.children.isEmpty { out.append("") }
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
            if !i.note.isEmpty { a += " _note=\"\(escape(i.note))\"" }
            if !i.link.isEmpty { a += " type=\"link\" url=\"\(escape(i.link))\"" }
            if i.done { a += " _status=\"checked\"" }
            if i.children.isEmpty { return "\(pad)<outline \(a)/>\n" }
            return "\(pad)<outline \(a)>\n" + i.children.map { write($0, pad + "  ") }.joined() + "\(pad)</outline>\n"
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head><title>\(escape(root.text))</title></head>\n  <body>\n"
            + write(root, "    ") + "  </body>\n</opml>\n"
    }

    static func freeplane(_ map: MindMap) -> String {
        func write(_ i: Idea, _ depth: Int) -> String {
            let pad = String(repeating: "  ", count: depth)
            var a = "ID=\"ID_\(i.id.uuidString)\" TEXT=\"\(escape(i.text))\""
            if depth == 1 { a += " POSITION=\"\(map.twoSided && i.side == -1 ? "left" : "right")\"" }
            if i.folded { a += " FOLDED=\"true\"" }
            if !i.link.isEmpty { a += " LINK=\"\(escape(i.link))\"" }
            var inside = ""
            if i.done { inside += "\(pad)  <icon BUILTIN=\"button_ok\"/>\n" }
            if i.lamp { inside += "\(pad)  <icon BUILTIN=\"yes\"/>\n" }
            if !i.note.isEmpty {
                let p = i.note.components(separatedBy: "\n").map { "<p>\(escape($0))</p>" }.joined()
                inside += "\(pad)  <richcontent TYPE=\"NOTE\"><html><head/><body>\(p)</body></html></richcontent>\n"
            }
            inside += i.children.map { write($0, depth + 1) }.joined()
            return inside.isEmpty ? "\(pad)<node \(a)/>\n" : "\(pad)<node \(a)>\n\(inside)\(pad)</node>\n"
        }
        return "<map version=\"1.0.1\">\n" + write(map.root, 0) + "</map>\n"
    }

    /// Lit les `node` de Freeplane / FreeMind et les `outline` d'OPML.
    private final class Tree: NSObject, XMLParserDelegate {
        private var stack: [Idea] = [Idea()]
        private var rich: String?
        private var buffer = ""
        private var ignored = 0
        private var title = "", inTitle = false

        static func parse(_ data: Data, name: String) throws -> Imported {
            let t = Tree(), p = XMLParser(data: data)
            p.delegate = t
            guard p.parse() else { throw Failure.unreadable("ligne \(p.lineNumber), XML mal formé") }
            let tops = t.stack[0].children
            guard !tops.isEmpty else { throw Failure.empty }
            if tops.count == 1 { return Imported(root: tops[0], ignored: t.ignored) }
            return Imported(root: Idea(t.title.isEmpty ? name : t.title, tops), ignored: t.ignored)
        }

        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            if rich != nil { if e == "img" { ignored += 1 }; return }
            switch e {
            case "node":
                var i = Idea(a["TEXT"] ?? "")
                i.folded = a["FOLDED"] == "true"
                i.link = a["LINK"] ?? ""
                i.side = a["POSITION"] == "left" ? -1 : a["POSITION"] == "right" ? 1 : nil
                stack.append(i)
            case "outline":
                var i = Idea(a["text"] ?? a["title"] ?? "", note: a["_note"] ?? "")
                i.link = a["url"] ?? a["htmlUrl"] ?? ""
                i.done = a["_status"] == "checked"
                stack.append(i)
            case "richcontent": rich = a["TYPE"] ?? "NODE"; buffer = ""
            case "icon" where stack.count > 1:
                if ["button_ok", "checked"].contains(a["BUILTIN"] ?? "") { stack[stack.count - 1].done = true }
                else { stack[stack.count - 1].lamp = true }
            case "arrowlink": ignored += 1
            case "hook": if a["URI"] != nil || a["NAME"] == "ExternalObject" { ignored += 1 }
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
                guard stack.count > 1, !t.isEmpty else { return }
                let k = stack.count - 1
                if kind == "NODE" { stack[k].text = t } else { stack[k].note += (stack[k].note.isEmpty ? "" : "\n\n") + t }
                return
            }
            if e == "title" { inTitle = false }
            if e == "node" || e == "outline", stack.count > 1 {
                let done = stack.removeLast()
                stack[stack.count - 1].children.append(done)
            }
        }
    }
}
