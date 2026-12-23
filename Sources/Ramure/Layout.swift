import CoreGraphics
import Foundation

/// Une idée posée sur le papier, centre de la carte en (0, 0), y vers le bas.
struct Placed {
    var idea: Idea
    var parent: UUID?
    var depth: Int
    var side: CGFloat
    var frame: CGRect
    /// Idées cachées dessous quand la branche est repliée.
    var hidden: Int
    /// Couleur du câble, héritée du parent si l'idée n'en a pas.
    var edge: String?
    /// Cachée aux joueurs, par elle-même ou par un parent.
    var veiled = false
    var id: UUID { idea.id }
    /// Point de départ des câbles vers les enfants, et point d'arrivée du câble du parent.
    func out(_ f: CGRect) -> CGPoint { CGPoint(x: side > 0 ? f.maxX : f.minX, y: f.midY) }
    func into(_ f: CGRect) -> CGPoint { CGPoint(x: side > 0 ? f.minX : f.maxX, y: f.midY) }
}

struct Layout {
    private(set) var nodes: [Placed] = []
    private(set) var index: [UUID: Int] = [:]
    private(set) var bounds = CGRect.zero
    /// Pour chaque idée repliée, celle qui la cache : une flèche s'y accroche.
    private(set) var cover: [UUID: UUID] = [:]
    /// Accolades visibles, par résumé.
    private(set) var braces: [UUID: Brace] = [:]
    static let cloudPad: CGFloat = 14
    /// Du bord des idées réunies au résumé : l'accolade, puis un bout de câble.
    static let braceGap: CGFloat = 44

    /// `inside` : les idées réunies, et les résumés d'accolades plus petites à l'intérieur.
    struct Brace { var inside: [UUID], members: [UUID], side: CGFloat }

    subscript(_ id: UUID) -> Placed? { index[id].map { nodes[$0] } }

    static func gapX(_ depth: Int) -> CGFloat { depth == 0 ? 92 : depth == 1 ? 62 : 44 }
    static func gapY(_ depth: Int) -> CGFloat { depth == 0 ? 26 : depth == 1 ? 12 : 5 }

    init() {}

    init(_ map: MindMap, size: (Idea, Int) -> CGSize) {
        var sizes: [UUID: CGSize] = [:], heights: [UUID: CGFloat] = [:], reach: [UUID: CGRect] = [:], any = false
        map.root.walk { if !$0.gathers.isEmpty { any = true } }
        /// Les accolades d'une fratrie, de la plus petite à la plus grande, avec les idées présentes à l'écran.
        func gathered(_ all: [Idea]) -> [(idea: Idea, members: [UUID])] {
            guard any, all.contains(where: { !$0.gathers.isEmpty }) else { return [] }
            let here = Set(all.filter(\.gathers.isEmpty).map(\.id))
            return all.compactMap { s in
                let m = s.gathers.filter(here.contains)
                return m.isEmpty ? nil : (s, m)
            }.sorted { $0.1.count < $1.1.count }
        }
        /// Les idées en file, avec le jeu qu'un résumé plus haut qu'elles réclame autour.
        func file(_ all: [Idea], _ depth: Int) -> (kids: [Idea], tops: [CGFloat], total: CGFloat, mids: [UUID: CGFloat]) {
            let sums = gathered(all), ids = Set(sums.map(\.idea.id)), gap = Self.gapY(depth)
            let kids = all.filter { $0.spot == nil && !ids.contains($0.id) }
            var before = [CGFloat](repeating: 0, count: kids.count), after = before
            func ends(_ m: [UUID]) -> (Int, Int)? {
                guard let a = kids.firstIndex(where: { m.contains($0.id) }), let b = kids.lastIndex(where: { m.contains($0.id) }) else { return nil }
                return (a, b)
            }
            for s in sums where s.idea.spot == nil {
                guard let (a, b) = ends(s.members) else { continue }
                let have = (a...b).reduce(CGFloat(b - a) * gap) { $0 + before[$1] + heights[kids[$1].id]! + after[$1] }
                let miss = max(0, heights[s.idea.id]! - have)
                before[a] += miss / 2; after[b] += miss / 2
            }
            var y: CGFloat = 0, tops: [CGFloat] = []
            for (k, i) in kids.enumerated() { tops.append(y + before[k]); y += before[k] + heights[i.id]! + after[k] + gap }
            var mids: [UUID: CGFloat] = [:]
            for s in sums { if let (a, b) = ends(s.members) { mids[s.idea.id] = (tops[a] - before[a] + tops[b] + heights[kids[b].id]! + after[b]) / 2 } }
            return (kids, tops, max(0, y - gap), mids)
        }
        func block(_ kids: [Idea], _ depth: Int) -> CGFloat {
            // Une idée posée à la main est mesurée, mais ne prend pas de place dans la file.
            kids.forEach { _ = measure($0, depth + 1) }
            return file(kids, depth).total
        }
        /// L'idée avec son habit réel, style compris.
        func dressed(_ i: Idea, _ depth: Int) -> Idea { var c = i; c.look = map.look(of: i, at: depth); return c }
        func measure(_ i: Idea, _ depth: Int) -> CGFloat {
            let s = size(dressed(i, depth), depth)
            sizes[i.id] = s
            let h = max(s.height, i.folded ? 0 : block(i.children, depth)) + (i.cloud == nil ? 0 : Self.cloudPad * 2)
            heights[i.id] = h
            return h
        }
        func add(_ i: Idea, _ parent: UUID?, _ depth: Int, _ side: CGFloat, _ frame: CGRect) {
            var light = dressed(i, depth)
            light.children = []
            if i.folded { i.children.forEach { $0.walk { cover[$0.id] = i.id } } }
            let inherited = parent.flatMap { self[$0]?.edge }
            let veiled = parent != nil && (light.secret || parent.flatMap { self[$0]?.veiled } == true)
            index[i.id] = nodes.count
            nodes.append(Placed(idea: light, parent: parent, depth: depth, side: side, frame: frame,
                                hidden: i.folded ? i.count - 1 : 0, edge: light.look.edge ?? inherited, veiled: veiled))
            bounds = bounds.union(frame)
        }
        func children(of i: Idea, _ depth: Int, _ side: CGFloat, _ f: CGRect) {
            guard !i.folded else { return }
            let mids = spread(i.children, under: i, depth, side, edge: side > 0 ? f.maxX : f.minX, mid: f.midY)
            loose(i, depth, f)
            brace(i.children, under: i, depth, mids)
        }
        /// Pose une idée et toute sa branche.
        func put(_ k: Idea, under p: Idea, _ depth: Int, _ side: CGFloat, _ f: CGRect) {
            let start = nodes.count
            add(k, p.id, depth, side, f)
            children(of: k, depth, side, f)
            guard any else { return }
            let pad = nodes[start...].contains { $0.idea.cloud != nil } ? Self.cloudPad : 0
            reach[k.id] = nodes[start...].reduce(CGRect.null) { $0.union($1.frame) }.insetBy(dx: -pad, dy: 0)
        }
        /// Les résumés viennent en dernier, au large de tout ce qu'ils réunissent.
        func brace(_ all: [Idea], under p: Idea, _ depth: Int, _ mids: [UUID: CGFloat]) {
            let sums = gathered(all)
            for (n, s) in sums.enumerated() {
                guard let side = self[s.members[0]]?.side else { continue }
                let smaller = sums[..<n].filter { Set($0.members).isSubset(of: s.members) }.map(\.idea.id)
                let inside = (s.members + smaller).filter { self[$0]?.side == side }
                let r = inside.reduce(CGRect.null) { $0.union(reach[$1] ?? .null) }
                if s.idea.spot == nil {
                    let z = sizes[s.idea.id]!, x = side > 0 ? r.maxX + Self.braceGap : r.minX - Self.braceGap - z.width
                    put(s.idea, under: p, depth + 1, side, CGRect(x: x, y: (mids[s.idea.id] ?? r.midY) - z.height / 2, width: z.width, height: z.height))
                }
                braces[s.idea.id] = Brace(inside: inside, members: s.members, side: side)
                bounds = bounds.union(r.insetBy(dx: -Self.braceGap / 2, dy: 0))
            }
        }
        func loose(_ p: Idea, _ depth: Int, _ pf: CGRect) {
            for k in p.children {
                guard let s = k.spot else { continue }
                let f = s.frame(sizes[k.id]!, from: pf), side: CGFloat = s.left ? -1 : 1
                put(k, under: p, depth + 1, side, f)
            }
        }
        @discardableResult
        func spread(_ all: [Idea], under p: Idea, _ depth: Int, _ side: CGFloat, edge: CGFloat, mid: CGFloat) -> [UUID: CGFloat] {
            let (kids, tops, total, mids) = file(all, depth), top = mid - total / 2
            for (n, k) in kids.enumerated() {
                let h = heights[k.id]!, s = sizes[k.id]!, x = edge + side * Self.gapX(depth)
                let f = CGRect(x: side > 0 ? x : x - s.width, y: top + tops[n] + (h - s.height) / 2, width: s.width, height: s.height)
                put(k, under: p, depth + 1, side, f)
            }
            return mids.mapValues { $0 + top }
        }
        let root = map.root, s = size(dressed(root, 0), 0)
        sizes[root.id] = s
        let f = CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height)
        bounds = f
        add(root, nil, 0, 1, f)
        let right = root.children.filter { !map.twoSided || ($0.side ?? 1) > 0 }
        let left = root.children.filter { map.twoSided && ($0.side ?? 1) < 0 }
        var mids: [UUID: CGFloat] = [:]
        for (kids, side) in [(right, CGFloat(1)), (left, CGFloat(-1))] {
            _ = block(kids, 0)
            mids.merge(spread(kids, under: root, 0, side, edge: side > 0 ? f.maxX : f.minX, mid: 0)) { a, _ in a }
        }
        loose(root, 0, f)
        for kids in [right, left] { brace(kids, under: root, 0, mids) }
    }

    enum Direction { case left, right, up, down }

    /// L'idée visible voisine quand on presse une flèche.
    func neighbour(of id: UUID, _ dir: Direction) -> UUID? {
        guard let me = self[id] else { return nil }
        func nearest(_ list: [Placed]) -> UUID? {
            list.min { abs($0.frame.midY - me.frame.midY) < abs($1.frame.midY - me.frame.midY) }?.id
        }
        switch dir {
        case .left, .right:
            let want: CGFloat = dir == .right ? 1 : -1
            // D'un résumé, on revient aux idées qu'il réunit ; au bout d'une branche, on passe au résumé.
            if me.depth > 0 && me.side != want { return braces[id].flatMap { b in nearest(b.inside.compactMap { self[$0] }) } ?? me.parent }
            if let kid = nearest(nodes.filter { $0.parent == id && $0.side == want && braces[$0.id] == nil }) { return kid }
            var up: UUID? = id
            while let u = up {
                if let b = braces.filter({ $0.value.side == want && $0.value.inside.contains(u) }).min(by: { $0.value.members.count < $1.value.members.count }) { return b.key }
                up = self[u]?.parent
            }
            return nil
        case .up, .down:
            let sign: CGFloat = dir == .down ? 1 : -1
            let line = nodes.filter { $0.id != id && $0.side == me.side && $0.depth > 0 && me.depth > 0 && (braces[$0.id] == nil) == (braces[id] == nil)
                && ($0.frame.midY - me.frame.midY) * sign > 0 }
            // D'abord au même niveau ; à défaut, la plus proche en hauteur.
            return nearest(line.filter { $0.depth == me.depth }) ?? nearest(line)
        }
    }

    struct Drop: Equatable { var parent: UUID; var before: UUID?; var side: Int }

    /// Où tomberait une branche lâchée en `p`. Les idées de `moving` ne comptent pas.
    func drop(at p: CGPoint, moving: Set<UUID>, twoSided: Bool) -> Drop? {
        let free = nodes.filter { !moving.contains($0.id) }
        func place(_ n: Placed) -> Drop {
            let side: CGFloat = n.depth == 0 ? (twoSided && p.x < n.frame.midX ? -1 : 1) : n.side
            let next = free.first { $0.parent == n.id && $0.side == side && $0.idea.spot == nil && braces[$0.id] == nil && $0.frame.midY > p.y }
            return Drop(parent: n.id, before: next?.id, side: Int(side))
        }
        if let hit = free.first(where: { $0.frame.contains(p) }) {
            let d = place(hit)
            return Drop(parent: hit.id, before: nil, side: d.side)
        }
        var best: (cost: CGFloat, node: Placed)?
        for n in free {
            for side in n.depth == 0 ? (twoSided ? [CGFloat(1), -1] : [1]) : [n.side] {
                let dx = (p.x - (side > 0 ? n.frame.maxX : n.frame.minX)) * side
                guard dx >= 0, dx < 340 else { continue }
                var low = n.frame.minY, high = n.frame.maxY
                for k in free where k.parent == n.id && k.side == side && k.idea.spot == nil && braces[k.id] == nil { low = min(low, k.frame.minY); high = max(high, k.frame.maxY) }
                let dy = max(0, low - p.y, p.y - high)
                let cost = dx + dy * 2
                if cost < 340, cost < best?.cost ?? .infinity { best = (cost, n) }
            }
        }
        return best.map { place($0.node) }
    }
}
