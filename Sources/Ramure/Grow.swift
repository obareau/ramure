import AppKit

/// Le mouvement d'une carte qui pousse : chaque idée sort de son parent, l'une après l'autre.
struct Sprout {
    private static let start = 0.7, birth = 0.45
    private let r: Renderer, times: [UUID: Double], arrows: [(arrow: Arrow, at: Double)]
    let end: Double

    init(_ r: Renderer, _ all: [Arrow]) {
        let nodes = r.layout.nodes
        // Une petite carte prend son temps, une grande ne dure pas plus de dix secondes.
        let gap = min(0.28, 8 / Double(max(1, nodes.count)))
        var times: [UUID: Double] = [:]
        for (k, n) in nodes.enumerated() { times[n.id] = k == 0 ? -1 : Self.start + Double(k - 1) * gap }
        let arrows = all.compactMap { a -> (Arrow, Double)? in
            guard let f = times[r.layout.cover[a.from] ?? a.from], let t = times[r.layout.cover[a.to] ?? a.to] else { return nil }
            return (a, max(f, t) + Self.birth)
        }
        end = max(times.values.max() ?? 0, arrows.map(\.1).max() ?? 0) + Self.birth
        self.r = r; self.times = times; self.arrows = arrows
    }

    /// La carte telle qu'elle est à l'instant `t`.
    func at(_ t: Double) -> Renderer {
        var r = r
        (r.frames, r.fades) = pose(t)
        r.arrows = arrows.filter { $0.at < t }.map(\.arrow)
        r.arrowFades = Dictionary(arrows.map { ($0.arrow.id, CGFloat(min(1, (t - $0.at) / Self.birth))) }) { a, _ in a }
        return r
    }

    /// L'état de chaque idée à l'instant `t` : où elle est, et si on la voit.
    func pose(_ t: Double) -> (frames: [UUID: CGRect], fades: [UUID: CGFloat]) {
        var frames: [UUID: CGRect] = [:], fades: [UUID: CGFloat] = [:]
        for n in r.layout.nodes {
            guard let pid = n.parent, let p = r.layout[pid], let pf = frames[pid] else { frames[n.id] = n.frame; continue }
            let x = min(1, max(0, (t - times[n.id]!) / Self.birth))
            var q = p
            q.side = n.side
            let o = q.out(pf)
            // Pas encore née : un point au bout de son parent, qui ne gonfle ni nuage ni accolade.
            guard x > 0 else { frames[n.id] = CGRect(origin: CGPoint(x: pf.midX, y: pf.midY), size: .zero); fades[n.id] = 0; continue }
            let e = CGFloat(1 - pow(1 - x, 3)), f = n.frame
            let from = CGPoint(x: n.side > 0 ? o.x : o.x - f.width, y: o.y - f.height / 2)
            frames[n.id] = x == 1 ? f : CGRect(x: from.x + (f.minX - from.x) * e, y: from.y + (f.minY - from.y) * e, width: f.width, height: f.height)
            if x < 1 { fades[n.id] = min(1, CGFloat(x) * 2) }
        }
        return (frames, fades)
    }
}

/// La carte qui pousse, dans un GIF animé.
/// Avance image par image, pour que la fenêtre puisse montrer où ça en est.
final class Grow {
    private static let hold = 3.0, fps = 20.0
    /// Assez de points pour lire, pas assez pour peser ; et jamais un côté démesuré.
    static let pixels: CGFloat = 1_600_000, side: CGFloat = 4000

    let sprout: Sprout
    private let area: CGRect, scale: CGFloat
    private var end: Double { sprout.end }
    private let rep: NSBitmapImageRep, context: CGContext, gif: GIF
    private var frame = 0
    let count: Int
    var progress: Double { Double(frame) / Double(count) }

    init?(_ map: MindMap, night: Bool) {
        let r = Renderer.forExport(map, night: night)
        sprout = Sprout(r, map.arrows)
        area = r.area
        let k = min(2, (Self.pixels / (area.width * area.height)).squareRoot(), Self.side / max(area.width, area.height)), w = max(1, Int(area.width * k)), h = max(1, Int(area.height * k))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32),
              let c = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
        self.rep = rep; context = c; scale = k
        count = max(1, Int((sprout.end * Self.fps).rounded(.up))) + 1
        gif = GIF(width: w, height: h)
        // Les couleurs se choisissent sur la carte finie : elle les a toutes.
        draw(sprout.end)
        gif.learn(rep.bitmapData!)
    }

    /// Dessine l'image suivante. Faux quand tout est fait.
    func step() -> Bool {
        guard frame < count else { return false }
        autoreleasepool { draw(frame == count - 1 ? end : Double(frame) / Self.fps) }
        gif.add(rep.bitmapData!, seconds: frame == count - 1 ? Self.hold : 1 / Self.fps)
        frame += 1
        return frame < count
    }

    var data: Data { gif.finish() }

    static func data(_ map: MindMap, night: Bool) -> Data? {
        guard let g = Grow(map, night: night) else { return nil }
        while g.step() {}
        return g.data
    }

    private func draw(_ t: Double) {
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        sprout.at(t).page(context, area)
        context.restoreGState()
        context.flush()
    }
}

/// Un GIF animé où chaque image ne garde que ce qui a changé : ImageIO, lui, les réécrit toutes en entier.
final class GIF {
    private let w, h: Int
    private var out = Data(), palette: [(Int, Int, Int)] = [], last: [UInt8] = [], now: [UInt8]
    /// Couleur sur 18 bits → numéro dans la palette ; −1 tant qu'on ne l'a pas cherchée.
    private var table = [Int16](repeating: -1, count: 1 << 18)
    private var pending: (box: (x: Int, y: Int, w: Int, h: Int), pixels: [UInt8])?, wait = 0.0, owed = 0.0
    private static let clear: UInt8 = 255

    init(width: Int, height: Int) { w = width; h = height; now = [UInt8](repeating: 0, count: width * height) }

    private static func key(_ r: Int, _ g: Int, _ b: Int) -> Int { (r >> 2) << 12 | (g >> 2) << 6 | b >> 2 }

    /// Choisit 255 couleurs : les plus fréquentes telles quelles, les autres par moitiés successives.
    func learn(_ p: UnsafePointer<UInt8>) {
        var exact: [UInt32: Int] = [:]
        var k = 0, prev: UInt32 = .max, run = 0
        for _ in 0..<w * h {
            let v = UInt32(p[k]) << 16 | UInt32(p[k + 1]) << 8 | UInt32(p[k + 2])
            if v == prev { run += 1 } else { if run > 0 { exact[prev, default: 0] += run }; prev = v; run = 1 }
            k += 4
        }
        exact[prev, default: 0] += run
        typealias C = (r: Int, g: Int, b: Int, n: Int)
        // À égalité, l'ordre des couleurs tranche : la même carte donne toujours le même fichier.
        let all: [C] = exact.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { (Int($0.key >> 16), Int($0.key >> 8 & 255), Int($0.key & 255), $0.value) }
        let kept = min(24, all.count)
        var boxes: [[C]] = all.count > kept ? [Array(all[kept...])] : []
        func spread(_ b: [C]) -> (size: Int, axis: Int) {
            let v = [b.map(\.r), b.map(\.g), b.map(\.b)].map { $0.max()! - $0.min()! }, m = v.max()!
            return (m, v.firstIndex(of: m)!)
        }
        var sizes = boxes.map(spread)
        while boxes.count + kept < 255, let i = sizes.indices.max(by: { sizes[$0].size < sizes[$1].size }), sizes[i].size > 0 {
            let axis = sizes[i].axis, b = boxes[i].sorted { a, z in axis == 0 ? a.r < z.r : axis == 1 ? a.g < z.g : a.b < z.b }
            let v = b.map { axis == 0 ? $0.r : axis == 1 ? $0.g : $0.b }, mid = (v.first! + v.last!) / 2, cut = v.firstIndex { $0 > mid }!
            boxes[i] = Array(b[..<cut]); boxes.append(Array(b[cut...]))
            sizes[i] = spread(boxes[i]); sizes.append(spread(boxes.last!))
        }
        palette = all[..<kept].map { ($0.r, $0.g, $0.b) } + boxes.map { b in
            let n = b.reduce(0) { $0 + $1.n }
            return (b.reduce(0) { $0 + $1.r * $1.n } / n, b.reduce(0) { $0 + $1.g * $1.n } / n, b.reduce(0) { $0 + $1.b * $1.n } / n)
        }
        // Les plus fréquentes d'abord : le papier garde sa teinte exacte.
        for c in all { let k = Self.key(c.r, c.g, c.b); if table[k] < 0 { table[k] = nearest(c.r, c.g, c.b) } }

        out.append(contentsOf: Array("GIF89a".utf8)); word(w); word(h)
        out.append(contentsOf: [0xF7, 0, 0])
        for i in 0..<256 { let c = i < palette.count ? palette[i] : (0, 0, 0); out.append(contentsOf: [UInt8(c.0), UInt8(c.1), UInt8(c.2)]) }
        out.append(contentsOf: [0x21, 0xFF, 11] + Array("NETSCAPE2.0".utf8) + [3, 1, 0, 0, 0])
    }

    private func nearest(_ r: Int, _ g: Int, _ b: Int) -> Int16 {
        var best = Int.max, at = 0
        for (i, c) in palette.enumerated() {
            let x = c.0 - r, y = c.1 - g, z = c.2 - b, d = 3 * x * x + 5 * y * y + 2 * z * z
            if d < best { best = d; at = i; if d == 0 { break } }
        }
        return Int16(at)
    }

    func add(_ p: UnsafePointer<UInt8>, seconds: Double) {
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        let first = last.isEmpty
        now.withUnsafeMutableBufferPointer { now in table.withUnsafeMutableBufferPointer { table in last.withUnsafeBufferPointer { last in
            var i = 0
            for y in 0..<h { for x in 0..<w {
                let r = Int(p[i * 4]), g = Int(p[i * 4 + 1]), b = Int(p[i * 4 + 2]), k = Self.key(r, g, b)
                if table[k] < 0 { table[k] = nearest(r, g, b) }
                let v = UInt8(table[k])
                now[i] = v
                if first || last[i] != v { if x < x0 { x0 = x }; if x > x1 { x1 = x }; if y < y0 { y0 = y }; y1 = y }
                i += 1
            } }
        } } }
        // Rien n'a bougé : l'image d'avant reste plus longtemps.
        guard x1 >= 0 else { wait += seconds; return }
        flush()
        let bw = x1 - x0 + 1, bh = y1 - y0 + 1
        var px = [UInt8](repeating: 0, count: bw * bh), o = 0
        for y in y0...y1 { for i in y * w + x0...y * w + x1 { px[o] = !first && last[i] == now[i] ? Self.clear : now[i]; o += 1 } }
        pending = ((x0, y0, bw, bh), px); wait = seconds
        last = now
    }

    func finish() -> Data { flush(); pending = nil; return out + [0x3B] }

    private func word(_ v: Int) { out.append(UInt8(v & 255)); out.append(UInt8(v >> 8 & 255)) }

    private func flush() {
        guard let f = pending else { return }
        // L'arrondi au centième se reporte d'une image à l'autre.
        let want = wait * 100 + owed, t = max(2, Int(want.rounded()))
        owed = want - Double(t)
        out.append(contentsOf: [0x21, 0xF9, 4, 0x05]); word(t); out.append(contentsOf: [Self.clear, 0])
        out.append(0x2C); word(f.box.x); word(f.box.y); word(f.box.w); word(f.box.h); out.append(0)
        out.append(8)
        let d = Self.pack(f.pixels)
        var i = 0
        while i < d.count { let n = min(255, d.count - i); out.append(UInt8(n)); out.append(contentsOf: d[i..<i + n]); i += n }
        out.append(0)
        pending = nil
    }

    /// Compression LZW, codes de 9 à 12 bits.
    private static func pack(_ px: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [], acc = 0, bits = 0, width = 9, next = 258
        out.reserveCapacity(px.count / 8)
        let size = 1 << 14
        var keys = [Int32](repeating: -1, count: size), codes = [Int32](repeating: 0, count: size)
        func put(_ v: Int) { acc |= v << bits; bits += width; while bits >= 8 { out.append(UInt8(acc & 255)); acc >>= 8; bits -= 8 } }
        put(256)
        keys.withUnsafeMutableBufferPointer { keys in codes.withUnsafeMutableBufferPointer { codes in px.withUnsafeBufferPointer { px in
            var cur = Int(px[0])
            for i in 1..<max(1, px.count) {
                let key = Int32(cur << 8 | Int(px[i]))
                var s = (Int(key) &* 40503) >> 4 & (size - 1)
                while keys[s] >= 0, keys[s] != key { s = (s + 1) & (size - 1) }
                if keys[s] == key { cur = Int(codes[s]); continue }
                put(cur)
                if next < 4096 {
                    keys[s] = key; codes[s] = Int32(next); next += 1
                    if next > 1 << width, width < 12 { width += 1 }
                } else {
                    put(256)
                    for k in 0..<size { keys[k] = -1 }
                    next = 258; width = 9
                }
                cur = Int(px[i])
            }
            put(cur)
        } } }
        // Le lecteur, lui, compte un code de plus après le dernier.
        if next == 1 << width, width < 12 { width += 1 }
        put(257)
        if bits > 0 { out.append(UInt8(acc & 255)) }
        return out
    }
}

/// Pendant la fabrication : un câble pousse jusqu'à sa prise.
final class GrowSheet: NSPanel {
    private final class Shoot: NSView {
        var part = 0.0 { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            let y = bounds.midY, a = CGPoint(x: 16, y: y), z = bounds.maxX - 16
            NSColor(hex: 0x4A453E).setFill(); NSRect(x: a.x, y: y - 1, width: z - a.x, height: 2).fill()
            NSRect(x: z, y: y - 7, width: 12, height: 14).fill()
            let x = a.x + (z - a.x) * CGFloat(part)
            Renderer.cable(c, from: a, to: CGPoint(x: x, y: y), width: 5, color: Theme.accent, shine: NSColor(hex: 0xFFC79A), scale: 1)
            Theme.accent.setFill(); NSRect(x: 4, y: y - 7, width: 12, height: 14).fill(); NSRect(x: x - 4, y: y - 5, width: 10, height: 10).fill()
        }
    }
    private let shoot = Shoot(frame: NSRect(x: 20, y: 52, width: 320, height: 34))
    private(set) var stopped = false

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 124), styleMask: [.titled], backing: .buffered, defer: true)
        appearance = NSAppearance(named: .darkAqua)
        let t = NSTextField(labelWithString: "La carte pousse…")
        t.font = Theme.mono(12, bold: true); t.textColor = Theme.cream
        t.frame = NSRect(x: 20, y: 92, width: 320, height: 18)
        let b = NSButton(title: "Annuler", target: self, action: #selector(stop))
        b.keyEquivalent = "\u{1b}"
        b.frame = NSRect(x: 250, y: 12, width: 92, height: 30)
        [t, shoot, b].forEach { contentView!.addSubview($0) }
    }
    @objc private func stop() { stopped = true }

    /// Fabrique le GIF sans figer l'app : quelques images, puis la main à la fenêtre.
    static func run(_ g: Grow, over w: NSWindow, done: @escaping (Data?) -> Void) {
        let s = GrowSheet()
        w.beginSheet(s)
        func turn() {
            let t = CACurrentMediaTime()
            var more = !s.stopped
            while more, CACurrentMediaTime() - t < 0.05 { more = g.step() }
            s.shoot.part = g.progress
            if more, !s.stopped { DispatchQueue.main.asyncAfter(deadline: .now() + 0.002) { turn() }; return }
            w.endSheet(s)
            done(s.stopped ? nil : g.data)
        }
        turn()
    }
}
