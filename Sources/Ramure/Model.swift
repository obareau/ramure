import Foundation

/// Une idée et tout ce qui en part. Type valeur : annuler, c'est remettre l'ancienne carte.
struct Idea: Codable, Equatable {
    var id = UUID()
    var text = ""
    var note = ""
    var link = ""
    var lamp = false
    var done = false
    var folded = false
    /// Côté de la carte (−1 gauche, 1 droite), seulement pour les enfants du centre.
    var side: Int?
    var children: [Idea] = []

    init(_ text: String = "", note: String = "", lamp: Bool = false, done: Bool = false, _ children: [Idea] = []) {
        self.text = text; self.note = note; self.lamp = lamp; self.done = done; self.children = children
    }

    private enum Key: String, CodingKey { case id, text, note, link, lamp, done, folded, side, children }

    /// Tolérant : un champ absent prend sa valeur par défaut. Tout nouveau champ doit être ajouté ici.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        link = try c.decodeIfPresent(String.self, forKey: .link) ?? ""
        lamp = try c.decodeIfPresent(Bool.self, forKey: .lamp) ?? false
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        folded = try c.decodeIfPresent(Bool.self, forKey: .folded) ?? false
        side = try c.decodeIfPresent(Int.self, forKey: .side)
        children = try c.decodeIfPresent([Idea].self, forKey: .children) ?? []
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id)
        try c.encode(text, forKey: .text)
        if !note.isEmpty { try c.encode(note, forKey: .note) }
        if !link.isEmpty { try c.encode(link, forKey: .link) }
        if lamp { try c.encode(true, forKey: .lamp) }
        if done { try c.encode(true, forKey: .done) }
        if folded { try c.encode(true, forKey: .folded) }
        try c.encodeIfPresent(side, forKey: .side)
        if !children.isEmpty { try c.encode(children, forKey: .children) }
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

    /// Même contenu, identifiants neufs : pour coller ou dupliquer.
    func fresh() -> Idea {
        var c = self
        c.mutateAll { i, _ in i.id = UUID() }
        return c
    }
}

struct MindMap: Codable, Equatable {
    var version = 1
    var root: Idea
    /// Vrai : branches des deux côtés. Faux : tout part vers la droite.
    var twoSided = true

    init(root: Idea) { self.root = root; normalize() }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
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
