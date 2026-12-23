import AppKit
import CryptoKit

/// Lien d'une idée vers une fiche du canon, et ce que la fiche disait la dernière fois qu'on l'a lue.
struct Canon: Codable, Equatable, Hashable { var path, mark: String; var seen: Data? }

/// Une fiche Markdown du dossier du canon. Ramure la lit, jamais ne l'écrit.
struct Card {
    var path: String, url: URL, stamp: Date
    var name = "", names: [String] = [], front: [String: [String]] = [:], text = "", mark = ""
    var status: String { front["statut"]?.first ?? front["status"]?.first ?? "" }
    var kind: String { front["type"]?.first ?? "" }
    var definition: String { front["definition"]?.joined(separator: ", ") ?? "" }

    var link: Canon { Canon(path: path, mark: mark, seen: try? (Data(text.utf8) as NSData).compressed(using: .zlib) as Data) }

    init(path: String, url: URL, stamp: Date, raw: String) {
        self.path = path; self.url = url; self.stamp = stamp
        let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var body = lines, kept: [String] = []
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            body = Array(lines[(end + 1)...])
            var key = ""
            for l in lines[1..<end] where !l.isEmpty && !l.hasPrefix("#") {
                if l.hasPrefix("- ") { if !key.isEmpty { front[key, default: []] += Self.values(String(l.dropFirst(2))) } }
                else if let k = l.firstIndex(of: ":") {
                    key = Library.fold(String(l[..<k]))
                    front[key] = Self.values(String(l[l.index(after: k)...]))
                }
                // Une date de révision qui bouge seule n'est pas un changement du canon.
                if !key.hasPrefix("date") { kept.append(l) }
            }
        }
        text = (kept + [""] + body.filter { !$0.isEmpty }).joined(separator: "\n")
        mark = SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let stem = url.deletingPathExtension().lastPathComponent
        name = ["name", "titre", "title"].compactMap { front[$0]?.joined(separator: ", ") }.first { !$0.isEmpty } ?? stem
        names = [name, stem] + (front["aliases"] ?? [])
    }

    /// Valeurs d'une ligne YAML simple : guillemets, liste entre crochets, [[lien|texte]], commentaire.
    static func values(_ s: String) -> [String] {
        var out: [String] = [], now = "", quote: Character?, last: Character = " "
        let t = s.trimmingCharacters(in: .whitespaces), list = t.hasPrefix("[") && !t.hasPrefix("[[")
        func push() {
            var v = now.trimmingCharacters(in: .whitespaces)
            if v.hasPrefix("[["), let e = v.range(of: "]]") { v = String(v[v.index(v.startIndex, offsetBy: 2)..<e.lowerBound].split(separator: "|").first ?? "") }
            if !v.isEmpty { out.append(v) }
            now = ""
        }
        for c in list ? t.dropFirst() : t[...] {
            if let q = quote { if c == q { quote = nil } else { now.append(c) } }
            else if c == "\"" || (c == "'" && now.trimmingCharacters(in: .whitespaces).isEmpty) { quote = c }
            else if c == "#", last == " " { break }
            else if list, c == "," { push() }
            else if list, c == "]", !now.contains("[[") || now.hasSuffix("]]") { break }
            else { now.append(c) }
            last = c
        }
        push()
        return out
    }
}

/// Toutes les fiches, rangées pour les retrouver par chemin ou par nom.
struct Library {
    private(set) var cards: [String: Card] = [:]
    private var names: [String: Set<String>] = [:], stems: [String: Set<String>] = [:]

    enum State: Equatable {
        /// Conforme ; pas encore canonique ; fiche modifiée ; attributs contredits ; fiche disparue ; dossier absent.
        case ok, draft(String), changed, clash([String]), missing, unknown
        var off: Bool { switch self { case .changed, .clash, .missing: return true; default: return false } }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'")
            .split { $0.isWhitespace || $0 == "-" || $0 == "_" }.joined(separator: " ")
    }

    /// Lit le dossier. Une fiche inchangée depuis `old` n'est pas relue. Les dossiers en « . » ou « _ » ne sont pas du canon.
    static func scan(_ root: URL, old: Library? = nil) -> Library? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        // Le vrai chemin, liens suivis : les fiches se nomment par rapport à lui.
        guard let base = (try? root.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath else { return nil }
        guard let walk = FileManager.default.enumerator(at: URL(fileURLWithPath: base), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        guard (try? FileManager.default.contentsOfDirectory(atPath: base)) != nil else { return nil }
        var lib = Library()
        for case let u as URL in walk {
            let v = try? u.resourceValues(forKeys: Set(keys))
            if v?.isDirectory == true { if u.lastPathComponent.hasPrefix("_") { walk.skipDescendants() }; continue }
            guard u.pathExtension.lowercased() == "md", (v?.fileSize ?? 0) < 2_000_000,
                  u.path.hasPrefix(base + "/"), !["index", "readme", "changelog", "claude", "license"].contains(u.deletingPathExtension().lastPathComponent.lowercased()) else { continue }
            let path = String(u.path.dropFirst(base.count + 1)), stamp = v?.contentModificationDate ?? .distantPast
            if let c = old?.cards[path], c.stamp == stamp, c.url == u { lib.add(c); continue }
            guard let d = try? Data(contentsOf: u) else { continue }
            lib.add(Card(path: path, url: u, stamp: stamp, raw: String(decoding: d, as: UTF8.self)))
        }
        return lib
    }

    private mutating func add(_ c: Card) {
        cards[c.path] = c
        stems[Self.stem(c.path), default: []].insert(c.path)
        for n in c.names { let k = Self.fold(n); if !k.isEmpty { names[k, default: []].insert(c.path) } }
    }
    private static func stem(_ p: String) -> String { ((p as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased() }
    private static func only(_ s: Set<String>?) -> String? { s?.count == 1 ? s?.first : nil }

    /// La fiche liée, même rangée ailleurs depuis, si une seule porte ce nom de fichier.
    func card(_ c: Canon) -> Card? { cards[c.path] ?? Self.only(stems[Self.stem(c.path)]).flatMap { cards[$0] } }

    /// La seule fiche qui porte exactement ce nom, ou cet alias.
    func named(_ s: String) -> Card? { Self.only(names[Self.fold(s)]).flatMap { cards[$0] } }

    func search(_ q: String) -> [Card] {
        let q = Self.fold(q)
        func rank(_ c: Card) -> Int? {
            if q.isEmpty { return 3 }
            let n = c.names.map(Self.fold)
            return n.contains(q) ? 0 : n.contains { $0.hasPrefix(q) } ? 1 : n.contains { $0.contains(q) } ? 2 : Self.fold(c.path).contains(q) ? 3 : nil
        }
        return cards.values.compactMap { c in rank(c).map { ($0, c) } }
            .sorted { ($0.0, $0.1.name.lowercased(), $0.1.path) < ($1.0, $1.1.name.lowercased(), $1.1.path) }.map(\.1)
    }

    /// Attributs de l'idée que l'en-tête de la fiche contredit.
    func clashes(_ i: Idea, _ c: Card) -> [String] {
        i.attributes.compactMap { a in
            let k = Self.fold(a.name)
            guard !k.hasPrefix("date"), let there = c.front[k], !there.isEmpty else { return nil }
            func same(_ x: String, _ y: String) -> Bool { Self.fold(x) == Self.fold(y) || (named(x).map { $0.path == named(y)?.path } ?? false) }
            let whole = there.contains { same($0, a.value) }
            let mine = a.value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !mine.isEmpty, !whole, !mine.allSatisfy({ m in there.contains { same($0, m) } }) else { return nil }
            return "\(a.name) : « \(a.value) » ici, « \(there.joined(separator: ", ")) » dans la fiche"
        }
    }

    func state(_ i: Idea) -> State? {
        guard let l = i.canon else { return nil }
        guard let c = card(l) else { return .missing }
        let k = clashes(i, c)
        if !k.isEmpty { return .clash(k) }
        if c.mark != l.mark { return .changed }
        let s = Self.fold(c.status)
        return s.isEmpty || s.hasPrefix("canon") || s == "final" || s == "actif" ? .ok : .draft(c.status)
    }

    /// Ce qui a changé dans la fiche depuis la dernière lecture : lignes parties, lignes arrivées.
    static func difference(_ l: Canon, _ c: Card) -> [(gone: Bool, line: String)]? {
        guard let d = l.seen, let raw = try? (d as NSData).decompressed(using: .zlib) as Data else { return nil }
        let a = String(decoding: raw, as: UTF8.self).components(separatedBy: "\n"), b = c.text.components(separatedBy: "\n")
        let diff = b.difference(from: a)
        var gone: [Int: String] = [:], new: [Int: String] = [:]
        for x in diff { switch x { case .remove(let o, let e, _): gone[o] = e; case .insert(let o, let e, _): new[o] = e } }
        // Dans l'ordre de lecture : ce qui est parti juste avant ce qui l'a remplacé.
        var out: [(Bool, String)] = [], i = 0, j = 0
        while i < a.count || j < b.count {
            if let g = gone[i] { out.append((true, g)); i += 1 } else if let n = new[j] { out.append((false, n)); j += 1 } else { i += 1; j += 1 }
        }
        return out.filter { !$0.1.isEmpty }
    }
}

/// Le dossier choisi, commun à toutes les cartes, relu quand on revient dans Ramure.
enum Vault {
    static let ready = Notification.Name("canon")
    private static let queue = DispatchQueue(label: "canon", qos: .userInitiated)
    static var library: Library?

    static var root: URL? {
        get { UserDefaults.standard.string(forKey: "canon").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { UserDefaults.standard.set(newValue?.path, forKey: "canon"); library = nil }
    }

    static func reload(_ done: @escaping () -> Void = {}) {
        guard let r = root else { return }
        let old = library
        queue.async {
            let lib = Library.scan(r, old: old)
            DispatchQueue.main.async {
                guard root == r else { return }
                library = lib
                NotificationCenter.default.post(name: ready, object: nil)
                done()
            }
        }
    }

    static func state(_ i: Idea) -> Library.State? { i.canon == nil ? nil : library?.state(i) ?? .unknown }

    /// Le voyant : losange plein, conforme ; creux, pas encore canonique ; carré rouge, à revoir.
    static func draw(_ s: Library.State, _ c: CGContext, _ r: CGRect, ink: NSColor) {
        if s.off {
            c.addPath(CGPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 3, cornerHeight: 3, transform: nil))
            c.setFillColor(NSColor(hex: 0xC93A28).cgColor); c.fillPath()
            let t = (s == .missing ? "?" : "≠") as NSString, a: [NSAttributedString.Key: Any] = [.font: Theme.mono(11, bold: true), .foregroundColor: NSColor.white], z = t.size(withAttributes: a)
            t.draw(at: CGPoint(x: r.midX - z.width / 2, y: r.midY - z.height / 2), withAttributes: a)
            return
        }
        let k = r.width / 2 - 1.5, p = CGMutablePath()
        p.addLines(between: [CGPoint(x: r.midX, y: r.midY - k), CGPoint(x: r.midX + k, y: r.midY), CGPoint(x: r.midX, y: r.midY + k), CGPoint(x: r.midX - k, y: r.midY)])
        p.closeSubpath()
        c.addPath(p); c.setLineWidth(1.4)
        if s == .ok { c.setFillColor(ink.withAlphaComponent(0.85).cgColor); c.fillPath() }
        else { c.setStrokeColor(ink.withAlphaComponent(s == .unknown ? 0.35 : 0.85).cgColor); c.strokePath() }
    }
}

/// Choisir une fiche : on tape, la liste se resserre.
final class CardPicker: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let field = NSSearchField(), table = NSTableView()
    private let library: Library
    private var list: [Card] = []
    var chosen: Card? { list.indices.contains(table.selectedRow) ? list[table.selectedRow] : nil }

    init(_ l: Library, _ q: String) {
        library = l
        super.init(frame: NSRect(x: 0, y: 0, width: 520, height: 300))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 264))
        for (id, w) in [("nom", 230.0), ("type", 110), ("statut", 140)] {
            let c = NSTableColumn(identifier: .init(id))
            c.title = id.capitalized; c.width = w
            table.addTableColumn(c)
        }
        table.dataSource = self; table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
        field.frame = NSRect(x: 0, y: 272, width: 520, height: 24)
        field.placeholderString = "Nom, alias ou dossier"
        field.delegate = self
        // On part du nom de l'idée ; s'il ne dit rien à personne, de toute la liste.
        field.stringValue = l.search(q).isEmpty ? "" : q
        [scroll, field].forEach(addSubview)
        look()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func look() { list = library.search(field.stringValue); table.reloadData(); if !list.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false); table.scrollRowToVisible(0) } }
    func controlTextDidChange(_ n: Notification) { look() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        let d = s == #selector(moveDown(_:)) ? 1 : s == #selector(moveUp(_:)) ? -1 : 0
        guard d != 0, !list.isEmpty else { return false }
        let k = min(list.count - 1, max(0, table.selectedRow + d))
        table.selectRowIndexes([k], byExtendingSelection: false); table.scrollRowToVisible(k)
        return true
    }
    func numberOfRows(in t: NSTableView) -> Int { list.count }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let k = list[row], id = c?.identifier.rawValue
        let v = NSTextField(labelWithString: id == "nom" ? k.name : id == "type" ? k.kind : k.status)
        v.lineBreakMode = .byTruncatingTail
        v.toolTip = k.path
        return v
    }
}
