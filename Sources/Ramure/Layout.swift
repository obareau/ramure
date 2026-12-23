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
    static let cloudPad: CGFloat = 14

    subscript(_ id: UUID) -> Placed? { index[id].map { nodes[$0] } }

    static func gapX(_ depth: Int) -> CGFloat { depth == 0 ? 92 : depth == 1 ? 62 : 44 }
    static func gapY(_ depth: Int) -> CGFloat { depth == 0 ? 26 : depth == 1 ? 12 : 5 }

    init() {}

    init(_ map: MindMap, size: (Idea, Int) -> CGSize) {
        var sizes: [UUID: CGSize] = [:], heights: [UUID: CGFloat] = [:]
        func block(_ kids: [Idea], _ depth: Int) -> CGFloat {
            kids.reduce(0) { $0 + measure($1, depth + 1) } + CGFloat(max(0, kids.count - 1)) * Self.gapY(depth)
        }
        /// L'idée avec son habit réel, style compris.
        func dressed(_ i: Idea) -> Idea { var c = i; c.look = map.look(of: i); return c }
        func measure(_ i: Idea, _ depth: Int) -> CGFloat {
            let s = size(dressed(i), depth)
            sizes[i.id] = s
            let h = max(s.height, i.folded ? 0 : block(i.children, depth)) + (i.cloud == nil ? 0 : Self.cloudPad * 2)
            heights[i.id] = h
            return h
        }
        func add(_ i: Idea, _ parent: UUID?, _ depth: Int, _ side: CGFloat, _ frame: CGRect) {
            var light = dressed(i)
            light.children = []
            if i.folded { i.children.forEach { $0.walk { cover[$0.id] = i.id } } }
            let inherited = parent.flatMap { self[$0]?.edge }
            let veiled = parent != nil && (light.secret || parent.flatMap { self[$0]?.veiled } == true)
            index[i.id] = nodes.count
            nodes.append(Placed(idea: light, parent: parent, depth: depth, side: side, frame: frame,
                                hidden: i.folded ? i.count - 1 : 0, edge: light.look.edge ?? inherited, veiled: veiled))
            bounds = bounds.union(frame)
        }
        func spread(_ kids: [Idea], under p: Idea, _ depth: Int, _ side: CGFloat, edge: CGFloat, mid: CGFloat) {
            let total = kids.reduce(0) { $0 + heights[$1.id]! } + CGFloat(max(0, kids.count - 1)) * Self.gapY(depth)
            var y = mid - total / 2
            for k in kids {
                let h = heights[k.id]!, s = sizes[k.id]!, x = edge + side * Self.gapX(depth)
                let f = CGRect(x: side > 0 ? x : x - s.width, y: y + (h - s.height) / 2, width: s.width, height: s.height)
                add(k, p.id, depth + 1, side, f)
                if !k.folded { spread(k.children, under: k, depth + 1, side, edge: side > 0 ? f.maxX : f.minX, mid: f.midY) }
                y += h + Self.gapY(depth)
            }
        }
        let root = map.root, s = size(dressed(root), 0)
        sizes[root.id] = s
        let f = CGRect(x: -s.width / 2, y: -s.height / 2, width: s.width, height: s.height)
        bounds = f
        add(root, nil, 0, 1, f)
        let right = root.children.filter { !map.twoSided || ($0.side ?? 1) > 0 }
        let left = root.children.filter { map.twoSided && ($0.side ?? 1) < 0 }
        for (kids, side) in [(right, CGFloat(1)), (left, CGFloat(-1))] {
            _ = block(kids, 0)
            spread(kids, under: root, 0, side, edge: side > 0 ? f.maxX : f.minX, mid: 0)
        }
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
            if me.depth > 0 && me.side != want { return me.parent }
            return nearest(nodes.filter { $0.parent == id && $0.side == want })
        case .up, .down:
            let sign: CGFloat = dir == .down ? 1 : -1
            let line = nodes.filter { $0.id != id && $0.side == me.side && $0.depth > 0 && me.depth > 0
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
            let next = free.first { $0.parent == n.id && $0.side == side && $0.frame.midY > p.y }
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
                for k in free where k.parent == n.id && k.side == side { low = min(low, k.frame.minY); high = max(high, k.frame.maxY) }
                let dy = max(0, low - p.y, p.y - high)
                let cost = dx + dy * 2
                if cost < 340, cost < best?.cost ?? .infinity { best = (cost, n) }
            }
        }
        return best.map { place($0.node) }
    }
}
