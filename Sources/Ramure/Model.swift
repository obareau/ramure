import Foundation

/// L'habit d'une idée. Un champ vide laisse décider le style, puis la carte.
struct Look: Codable, Equatable, Hashable {
    enum Shape: String, Codable, CaseIterable { case bare, card, rect, capsule, hexagon }
    /// Couleurs « #RRGGBB » : texte, fond, câble (le câble se transmet aux enfants).
    var ink, fill, edge: String?
    var shape: Shape?
    var bold, italic: Bool?
    var size: Double?

    var isEmpty: Bool { self == Look() }
    /// Cet habit posé par-dessus un autre.
    func over(_ b: Look) -> Look {
        Look(ink: ink ?? b.ink, fill: fill ?? b.fill, edge: edge ?? b.edge, shape: shape ?? b.shape,
             bold: bold ?? b.bold, italic: italic ?? b.italic, size: size ?? b.size)
    }
}

/// Image affichée dans une idée ; les octets sont dans `MindMap.images`.
struct Picture: Codable, Equatable, Hashable { var id: String; var width, height: Double }
/// Un fichier son lié à une idée. Il reste à sa place sur le disque ; `mark` le suit s'il est déplacé.
struct Sound: Codable, Equatable, Hashable { var path, name: String; var seconds: Double; var mark: Data?; var wave: Data? }
struct Attribute: Codable, Equatable, Hashable { var name, value: String }
struct NamedStyle: Codable, Equatable { var name: String; var look: Look }

/// Flèche entre deux idées, hors de l'arbre.
struct Arrow: Codable, Equatable {
    var id = UUID()
    var from, to: UUID
    var label = ""
    var both = false
    var color: String?
}

/// Une idée et tout ce qui en part. Type valeur : annuler, c'est remettre l'ancienne carte.
struct Idea: Codable, Equatable {
    var id = UUID()
    var text = ""
    var note = ""
    var link = ""
    var lamp = false
    var done = false
    /// Voilée : le MJ la voit, elle et sa branche ; les joueurs et les exports, non.
    var secret = false
    var folded = false
    /// Côté de la carte (−1 gauche, 1 droite), seulement pour les enfants du centre.
    var side: Int?
    var children: [Idea] = []
    var detail = ""
    var icons: [String] = []
    var attributes: [Attribute] = []
    var picture: Picture?
    var sound: Sound?
    /// Durée prévue, en secondes ; sur un parent, elle vaut pour toute la branche.
    var seconds: Double?
    var cloud: String?
    var style: String?
    var look = Look()

    /// Durée affichée : celle qu'on a prévue, sinon celle du son.
    var time: Double? { seconds ?? sound?.seconds }

    init(_ text: String = "", note: String = "", lamp: Bool = false, done: Bool = false, _ children: [Idea] = []) {
        self.text = text; self.note = note; self.lamp = lamp; self.done = done; self.children = children
    }

    private enum Key: String, CodingKey { case id, text, note, link, lamp, done, secret, folded, side, children, detail, icons, attributes, picture, sound, seconds, cloud, style, look }

    /// Tolérant : un champ absent prend sa valeur par défaut. Tout nouveau champ doit être ajouté ici.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        link = try c.decodeIfPresent(String.self, forKey: .link) ?? ""
        lamp = try c.decodeIfPresent(Bool.self, forKey: .lamp) ?? false
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        secret = try c.decodeIfPresent(Bool.self, forKey: .secret) ?? false
        folded = try c.decodeIfPresent(Bool.self, forKey: .folded) ?? false
        side = try c.decodeIfPresent(Int.self, forKey: .side)
        children = try c.decodeIfPresent([Idea].self, forKey: .children) ?? []
        detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        icons = try c.decodeIfPresent([String].self, forKey: .icons) ?? []
        attributes = try c.decodeIfPresent([Attribute].self, forKey: .attributes) ?? []
        picture = try c.decodeIfPresent(Picture.self, forKey: .picture)
        sound = try c.decodeIfPresent(Sound.self, forKey: .sound)
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds).flatMap { $0 > 0 && $0 <= 86400 ? $0 : nil }
        cloud = try c.decodeIfPresent(String.self, forKey: .cloud)
        style = try c.decodeIfPresent(String.self, forKey: .style)
        look = try c.decodeIfPresent(Look.self, forKey: .look) ?? Look()
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        if !note.isEmpty { try c.encode(note, forKey: .note) }
        if !link.isEmpty { try c.encode(link, forKey: .link) }
        if lamp { try c.encode(true, forKey: .lamp) }
        if done { try c.encode(true, forKey: .done) }
        if secret { try c.encode(true, forKey: .secret) }
        if folded { try c.encode(true, forKey: .folded) }
        try c.encodeIfPresent(side, forKey: .side)
        if !children.isEmpty { try c.encode(children, forKey: .children) }
        if !detail.isEmpty { try c.encode(detail, forKey: .detail) }
        if !icons.isEmpty { try c.encode(icons, forKey: .icons) }
        if !attributes.isEmpty { try c.encode(attributes, forKey: .attributes) }
        try c.encodeIfPresent(picture, forKey: .picture)
        try c.encodeIfPresent(sound, forKey: .sound)
        try c.encodeIfPresent(seconds, forKey: .seconds)
        try c.encodeIfPresent(cloud, forKey: .cloud)
        try c.encodeIfPresent(style, forKey: .style)
        if !look.isEmpty { try c.encode(look, forKey: .look) }
    }

    // MARK: parcours

    /// Nombre d'idées, celle-ci comprise.
    var count: Int { children.reduce(1) { $0 + $1.count } }

    func walk(_ visit: (Idea) -> Void) { visit(self); children.forEach { $0.walk(visit) } }

    func find(_ id: UUID) -> Idea? {
        if self.id == id { return self }
        for c in children { if let f = c.find(id) { return f } }
        return nil
    }

    /// Identifiants du sommet jusqu'à `id`, extrémités comprises.
    func path(to id: UUID) -> [UUID]? {
        if self.id == id { return [id] }
        for c in children { if let p = c.path(to: id) { return [self.id] + p } }
        return nil
    }

    @discardableResult
    mutating func mutate(_ id: UUID, _ body: (inout Idea) -> Void) -> Bool {
        if self.id == id { body(&self); return true }
        for i in children.indices where children[i].mutate(id, body) { return true }
        return false
    }

    mutating func mutateAll(depth: Int = 0, _ body: (inout Idea, Int) -> Void) {
        body(&self, depth)
        for i in children.indices { children[i].mutateAll(depth: depth + 1, body) }
    }

    @discardableResult
    mutating func remove(_ id: UUID) -> Idea? {
        if let i = children.firstIndex(where: { $0.id == id }) { return children.remove(at: i) }
        for i in children.indices { if let r = children[i].remove(id) { return r } }
        return nil
    }

    /// Ne garde que `keep` et les idées qui y mènent.
    func filtered(_ keep: Set<UUID>) -> Idea? {
        let kids = children.compactMap { $0.filtered(keep) }
        guard keep.contains(id) || !kids.isEmpty else { return nil }
        var c = self
        c.children = kids
        if !kids.isEmpty { c.folded = false }
        return c
    }
}

/// Un morceau de carte à copier : idées, leurs images, les flèches qui les relient entre elles.
struct Clip: Codable {
    var ideas: [Idea]
    var images: [String: Data] = [:]
    var arrows: [Arrow] = []
    var styles: [NamedStyle] = []

    /// Identifiants neufs partout, flèches comprises.
    func fresh() -> Clip {
        var c = self, new: [UUID: UUID] = [:]
        for k in c.ideas.indices { c.ideas[k].mutateAll { i, _ in let n = UUID(); new[i.id] = n; i.id = n } }
        for k in c.ideas.indices {
            c.ideas[k].mutateAll { i, _ in
                if i.link.hasPrefix("#"), let o = UUID(uuidString: String(i.link.dropFirst())), let n = new[o] { i.link = "#" + n.uuidString }
            }
        }
        c.arrows = arrows.compactMap { a in
            guard let f = new[a.from], let t = new[a.to] else { return nil }
            var b = a
            b.id = UUID(); b.from = f; b.to = t
            return b
        }
        return c
    }
}

struct MindMap: Codable, Equatable {
    static let current = 4
    var version = MindMap.current
    var root: Idea
    var arrows: [Arrow] = []
    var images: [String: Data] = [:]
    var styles: [NamedStyle] = []
    /// Vrai : branches des deux côtés. Faux : tout part vers la droite.
    var twoSided = true

    init(root: Idea) { self.root = root; normalize() }

    private enum CodingKeys: String, CodingKey { case version, root, arrows, images, styles, twoSided }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        // Un fichier plus récent que l'app perdrait des données à l'enregistrement : on refuse.
        guard try c.decodeIfPresent(Int.self, forKey: .version) ?? 1 <= Self.current else {
            throw Formats.Failure.unreadable("il vient d'une version plus récente de Ramure")
        }
        arrows = try c.decodeIfPresent([Arrow].self, forKey: .arrows) ?? []
        images = try c.decodeIfPresent([String: Data].self, forKey: .images) ?? [:]
        styles = try c.decodeIfPresent([NamedStyle].self, forKey: .styles) ?? []
        root = try c.decode(Idea.self, forKey: .root)
        twoSided = try c.decodeIfPresent(Bool.self, forKey: .twoSided) ?? true
        normalize()
    }

    /// Identifiants uniques, et un côté pour chaque branche principale.
    mutating func normalize() {
        var seen = Set<UUID>()
        root.mutateAll { i, depth in
            if !seen.insert(i.id).inserted { i.id = UUID(); seen.insert(i.id) }
            if depth != 1 { i.side = nil } else if let s = i.side { i.side = s < 0 ? -1 : 1 }
        }
        root.folded = false
        guard root.children.contains(where: { $0.side == nil }) else { return }
        // Sens de lecture : la première moitié à droite, le reste à gauche.
        let total = root.count - 1
        var before = 0
        for i in root.children.indices {
            let n = root.children[i].count
            if root.children[i].side == nil { root.children[i].side = before * 2 + n <= total || i == 0 ? 1 : -1 }
            before += n
        }
    }

    /// Retire les flèches sans bout et les images que plus personne n'affiche.
    mutating func prune() {
        guard !arrows.isEmpty || !images.isEmpty else { return }
        var ids = Set<UUID>(), used = Set<String>()
        root.walk { ids.insert($0.id); if let p = $0.picture { used.insert(p.id) } }
        arrows.removeAll { $0.from == $0.to || !ids.contains($0.from) || !ids.contains($0.to) }
        if used.count != images.count { images = images.filter { used.contains($0.key) } }
    }

    // MARK: voile

    /// Idées cachées aux joueurs, branches comprises.
    var secrets: Int {
        func go(_ i: Idea) -> Int { i.children.reduce(0) { $0 + ($1.secret ? $1.count : go($1)) } }
        return go(root)
    }

    /// Voilée elle-même, ou rangée sous une idée voilée. Le centre se voit toujours.
    func isVeiled(_ id: UUID) -> Bool { (root.path(to: id) ?? []).dropFirst().contains { root.find($0)?.secret == true } }

    /// Dévoile une idée et sa branche. Sous un parent voilé, le parent apparaît aussi, mais ses autres enfants restent voilés.
    mutating func unveil(_ id: UUID) {
        guard let path = root.path(to: id) else { return }
        for (k, p) in path.enumerated() where root.find(p)?.secret == true {
            root.mutate(p) { i in
                i.secret = false
                guard k + 1 < path.count else { return }
                for c in i.children.indices where i.children[c].id != path[k + 1] { i.children[c].secret = true }
            }
            // La suite du chemin était cachée par ce parent : on la dévoile à son tour.
            if k + 1 < path.count, p != id { root.mutate(path[k + 1]) { $0.secret = true } }
        }
    }

    /// La carte telle que les joueurs peuvent la voir : ni idées voilées, ni notes, ni sons, ni durées.
    var forPlayers: MindMap {
        var m = self
        m.root.secret = false
        m.root.mutateAll { i, _ in
            i.children.removeAll(where: \.secret)
            i.note = ""; i.sound = nil; i.seconds = nil
        }
        var ids = Set<String>()
        m.root.walk { ids.insert("#" + $0.id.uuidString) }
        m.root.mutateAll { i, _ in if !i.link.isEmpty, !ids.contains(i.link), !i.link.lowercased().hasPrefix("http") { i.link = "" } }
        // Un style au nom parlant trahirait ce qu'il habille.
        var used = Set<String>()
        m.root.walk { if let s = $0.style { used.insert(s) } }
        m.styles.removeAll { !used.contains($0.name) }
        m.prune()
        return m
    }

    /// Habit réel : celui de l'idée par-dessus celui de son style.
    func look(of i: Idea) -> Look {
        guard let n = i.style, let s = styles.first(where: { $0.name == n }) else { return i.look }
        return i.look.over(s.look)
    }

    /// Les idées choisies sans celles qu'une autre emporte déjà, dans l'ordre de la carte.
    func tops(_ chosen: Set<UUID>) -> [Idea] {
        var out: [Idea] = []
        func go(_ i: Idea) { if chosen.contains(i.id), i.id != root.id { out.append(i) } else { i.children.forEach(go) } }
        go(root)
        return out
    }

    func clip(_ ideas: [Idea]) -> Clip {
        var c = Clip(ideas: ideas), ids = Set<UUID>()
        for i in ideas {
            i.walk { k in
                ids.insert(k.id)
                if let p = k.picture { c.images[p.id] = images[p.id] }
                if let n = k.style, !c.styles.contains(where: { $0.name == n }), let s = styles.first(where: { $0.name == n }) { c.styles.append(s) }
            }
        }
        c.arrows = arrows.filter { ids.contains($0.from) && ids.contains($0.to) }
        return c
    }

    mutating func paste(_ c: Clip, in parent: UUID, at index: Int? = nil, side: Int? = nil) {
        images.merge(c.images) { a, _ in a }
        for s in c.styles where !styles.contains(where: { $0.name == s.name }) { styles.append(s) }
        for (k, i) in c.ideas.enumerated() { insert(i, in: parent, at: index.map { $0 + k }, side: side) }
        arrows += c.arrows
    }

    /// Le côté le moins chargé, où poser une nouvelle branche principale.
    var lighterSide: Int {
        let w = root.children.reduce(into: [1: 0, -1: 0]) { $0[$1.side ?? 1, default: 0] += $1.count }
        return w[1]! <= w[-1]! ? 1 : -1
    }

    func parent(of id: UUID) -> Idea? {
        guard let p = root.path(to: id), p.count > 1 else { return nil }
        return root.find(p[p.count - 2])
    }

    mutating func insert(_ idea: Idea, in parent: UUID, at index: Int? = nil, side: Int? = nil) {
        var idea = idea
        idea.side = parent == root.id ? (side ?? lighterSide) : nil
        root.mutate(parent) { p in
            p.children.insert(idea, at: min(max(index ?? p.children.count, 0), p.children.count))
            p.folded = false
        }
    }

    /// Déplace une idée avec toute sa branche. Refuse de la ranger dans elle-même.
    @discardableResult
    mutating func move(_ id: UUID, to parent: UUID, before sibling: UUID? = nil, side: Int? = nil) -> Bool {
        guard id != root.id, sibling != id, let moving = root.find(id), moving.find(parent) == nil,
              root.find(parent) != nil else { return false }
        root.remove(id)
        let index = sibling.flatMap { s in root.find(parent)?.children.firstIndex { $0.id == s } }
        insert(moving, in: parent, at: index, side: side ?? (parent == root.id ? moving.side : nil))
        return true
    }

    /// Monte ou descend parmi les sœurs (du même côté, au premier niveau).
    @discardableResult
    mutating func shift(_ id: UUID, by step: Int) -> Bool {
        guard let p = parent(of: id), let i = p.children.firstIndex(where: { $0.id == id }) else { return false }
        var j = i + step
        while p.children.indices.contains(j), twoSided, p.children[j].side != p.children[i].side { j += step }
        guard p.children.indices.contains(j) else { return false }
        root.mutate(p.id) { $0.children.swapAt(i, j) }
        return true
    }

    /// Vers le centre : l'idée devient la sœur de son parent ; au premier niveau, elle change de côté.
    @discardableResult
    mutating func promote(_ id: UUID) -> Bool {
        guard let path = root.path(to: id), path.count > 1 else { return false }
        if path.count == 2 {
            guard twoSided else { return false }
            root.mutate(id) { $0.side = -($0.side ?? 1) }
            return true
        }
        let parent = path[path.count - 2], grand = path[path.count - 3]
        guard let g = root.find(grand), let i = g.children.firstIndex(where: { $0.id == parent }) else { return false }
        let side = g.children[i].side
        guard let moving = root.remove(id) else { return false }
        insert(moving, in: grand, at: i + 1, side: side)
        return true
    }

    /// Vers l'extérieur : l'idée se range sous la sœur qui la précède.
    @discardableResult
    mutating func demote(_ id: UUID) -> Bool {
        guard let p = parent(of: id), let i = p.children.firstIndex(where: { $0.id == id }) else { return false }
        let me = p.children[i]
        guard let above = p.children[..<i].last(where: { !twoSided || $0.side == me.side }) else { return false }
        return move(id, to: above.id)
    }

    /// Ouvre tout ce qui cache `id`.
    mutating func reveal(_ id: UUID) {
        for p in (root.path(to: id) ?? []).dropLast() { root.mutate(p) { $0.folded = false } }
    }

    /// Montre `levels` niveaux sous le centre et replie la suite.
    mutating func unfold(levels: Int) {
        root.mutateAll { i, depth in i.folded = depth > 0 && depth >= levels && !i.children.isEmpty }
    }
}
