import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// Prépare une image pour la carte : réduite si elle est immense, rangée sous l'empreinte de son contenu.
enum Pictures {
    static let maxPixels = 1600

    static func prepare(_ data: Data) -> (picture: Picture, data: Data)? {
        guard data.count < 100_000_000, let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        let kind = (CGImageSourceGetType(src) as String?).flatMap { UTType($0) }
        let turned = (p[kCGImagePropertyOrientation] as? Int ?? 1) > 1
        var out = data, size = CGSize(width: w, height: h)
        if max(w, h) > maxPixels || turned || !(kind == .png || kind == .jpeg || kind == .gif) {
            let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                      kCGImageSourceThumbnailMaxPixelSize: min(maxPixels, max(w, h))]
            guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { return nil }
            let opaque = [.none, .noneSkipLast, .noneSkipFirst].contains(img.alphaInfo)
            guard let d = NSBitmapImageRep(cgImage: img).representation(using: opaque ? .jpeg : .png, properties: opaque ? [.compressionFactor: 0.85] : [:]) else { return nil }
            out = d
            size = CGSize(width: img.width, height: img.height)
        }
        let id = SHA256.hash(data: out).prefix(12).map { String(format: "%02x", $0) }.joined()
        let k = min(1, 220 / size.width, 260 / size.height)
        return (Picture(id: id, width: (size.width * k).rounded(), height: max(1, (size.height * k).rounded())), out)
    }

    static func load(_ url: URL) -> (picture: Picture, data: Data)? {
        guard url.isFileURL, let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true,
              (v.fileSize ?? 0) < 100_000_000, let d = try? Data(contentsOf: url) else { return nil }
        return prepare(d)
    }

    private static let cache = NSCache<NSString, NSImage>()
    static func image(_ id: String, _ images: [String: Data]) -> NSImage? {
        if let i = cache.object(forKey: id as NSString) { return i }
        guard let d = images[id], let i = NSImage(data: d) else { return nil }
        cache.setObject(i, forKey: id as NSString)
        return i
    }

    static func ext(_ d: Data) -> String { d.starts(with: [0xFF, 0xD8]) ? "jpg" : d.starts(with: [0x47, 0x49]) ? "gif" : "png" }
}

/// Les tampons. Leur nom de fichier est celui de Freeplane, pour l'aller-retour ; le dessin est le nôtre.
enum Stamps {
    /// L'œil barré posé sur le bord d'une idée voilée.
    static func eye(in r: CGRect, ground: NSColor) {
        ground.setFill(); NSBezierPath(roundedRect: r.insetBy(dx: -3, dy: -1), xRadius: 4, yRadius: 4).fill()
        NSImage(systemSymbolName: "eye.slash.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 11, weight: .bold).applying(.init(paletteColors: [Theme.accent])))?
            .draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    struct Stamp { var name, symbol, label: String; var color: String? }
    static let all: [Stamp] = (1...5).map { Stamp(name: "full-\($0)", symbol: "\($0).circle.fill", label: "Priorité \($0)", color: nil) }
        + [0, 25, 50, 75, 100].map { Stamp(name: "\($0)%", symbol: "", label: "Avancement \($0) %", color: nil) } + [
            .init(name: "idea", symbol: "lightbulb.fill", label: "Idée", color: "#E9B93A"),
            .init(name: "help", symbol: "questionmark.circle.fill", label: "Question", color: "#3B6EA8"),
            .init(name: "messagebox_warning", symbol: "exclamationmark.triangle.fill", label: "Attention", color: "#E9B93A"),
            .init(name: "button_cancel", symbol: "xmark.circle.fill", label: "Refusé", color: "#D64533"),
            .init(name: "info", symbol: "info.circle.fill", label: "Information", color: "#3B6EA8"),
            .init(name: "bookmark", symbol: "star.fill", label: "Excellent", color: "#E9B93A"),
            .init(name: "flag", symbol: "flag.fill", label: "Drapeau rouge", color: "#D64533"),
            .init(name: "flag-green", symbol: "flag.fill", label: "Drapeau vert", color: "#5E8C4A"),
            .init(name: "flag-blue", symbol: "flag.fill", label: "Drapeau bleu", color: "#3B6EA8"),
            .init(name: "clock", symbol: "clock.fill", label: "Temps", color: nil),
            .init(name: "calendar", symbol: "calendar", label: "Date", color: nil),
            .init(name: "bell", symbol: "bell.fill", label: "Rappel", color: nil),
            .init(name: "kmail", symbol: "envelope.fill", label: "Courrier", color: nil),
            .init(name: "kaddressbook", symbol: "phone.fill", label: "Téléphone", color: nil),
            .init(name: "male1", symbol: "person.fill", label: "Personne", color: nil),
            .init(name: "group", symbol: "person.3.fill", label: "Groupe", color: nil),
            .init(name: "gohome", symbol: "house.fill", label: "Maison", color: nil),
            .init(name: "internet", symbol: "globe", label: "Internet", color: nil),
            .init(name: "attach", symbol: "paperclip", label: "Pièce jointe", color: nil),
            .init(name: "folder", symbol: "folder.fill", label: "Dossier", color: nil),
            .init(name: "edit", symbol: "pencil", label: "À écrire", color: nil),
            .init(name: "xmag", symbol: "magnifyingglass", label: "À chercher", color: nil),
            .init(name: "launch", symbol: "paperplane.fill", label: "Lancer", color: nil),
            .init(name: "knotify", symbol: "music.note", label: "Musique", color: nil),
            .init(name: "ksmiletris", symbol: "face.smiling", label: "Content", color: nil),
            .init(name: "clanbomber", symbol: "flame.fill", label: "Explosif", color: "#D64533"),
        ]
    /// Présents dans des fichiers Freeplane mais pas dans la boîte.
    private static let more: [Stamp] = [6, 7, 8, 9, 0].map { Stamp(name: "full-\($0)", symbol: "\($0).circle.fill", label: "Priorité \($0)", color: nil) } + [
        .init(name: "flag-yellow", symbol: "flag.fill", label: "Drapeau jaune", color: "#E9B93A"),
        .init(name: "flag-orange", symbol: "flag.fill", label: "Drapeau orange", color: "#F97316"),
        .init(name: "flag-pink", symbol: "flag.fill", label: "Drapeau rose", color: "#D4759B"),
        .init(name: "flag-black", symbol: "flag.fill", label: "Drapeau noir", color: nil),
        .init(name: "go", symbol: "circle.fill", label: "Feu vert", color: "#5E8C4A"),
        .init(name: "prepare", symbol: "circle.fill", label: "Feu orange", color: "#E9B93A"),
        .init(name: "stop", symbol: "circle.fill", label: "Feu rouge", color: "#D64533"),
        .init(name: "stop-sign", symbol: "xmark.octagon.fill", label: "Stop", color: "#D64533"),
        .init(name: "closed", symbol: "minus.circle.fill", label: "Fermé", color: "#D64533"),
        .init(name: "back", symbol: "arrow.left", label: "Retour", color: nil),
        .init(name: "forward", symbol: "arrow.right", label: "Avant", color: nil),
        .init(name: "up", symbol: "arrow.up", label: "Haut", color: nil),
        .init(name: "down", symbol: "arrow.down", label: "Bas", color: nil),
        .init(name: "list", symbol: "list.bullet", label: "Liste", color: nil),
        .init(name: "wizard", symbol: "wand.and.stars", label: "Magie", color: nil),
        .init(name: "password", symbol: "lock.fill", label: "Secret", color: nil),
        .init(name: "desktop_new", symbol: "desktopcomputer", label: "Ordinateur", color: nil),
        .init(name: "female1", symbol: "person.fill", label: "Personne", color: nil),
        .init(name: "smily_bad", symbol: "hand.thumbsdown.fill", label: "Mécontent", color: nil),
    ]
    static let known = Dictionary((all + more).map { ($0.name, $0) }) { a, _ in a }
    static func label(_ n: String) -> String { known[n]?.label ?? n }

    private static var cache: [String: NSImage] = [:]
    static func image(_ symbol: String, _ color: NSColor, _ size: CGFloat) -> NSImage? {
        let key = "\(symbol)|\(color)|\(size)"
        if let i = cache[key] { return i }
        if cache.count > 500 { cache.removeAll() }
        // Teinté en bitmap : le chiffre d'une pastille reste ajouré, à l'écran comme en PDF.
        guard let s = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .semibold)),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(s.size.width * 6)), pixelsHigh: Int(ceil(s.size.height * 6)), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = s.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let r = NSRect(origin: .zero, size: s.size)
        s.draw(in: r)
        color.set()
        r.fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        let i = NSImage(size: s.size)
        i.addRepresentation(rep)
        cache[key] = i
        return i
    }

    /// Dessine un tampon dans `r`, contexte retourné.
    static func draw(_ name: String, in r: CGRect, ink: NSColor) {
        if name.hasSuffix("%"), let v = Double(name.dropLast()) {
            let c = CGPoint(x: r.midX, y: r.midY), q = min(r.width, r.height) / 2 - 1.5
            let ring = NSBezierPath(ovalIn: CGRect(x: c.x - q, y: c.y - q, width: q * 2, height: q * 2))
            ring.lineWidth = 1.4
            ink.setStroke(); ring.stroke()
            Theme.accent.setFill()
            if v >= 100 { NSBezierPath(ovalIn: CGRect(x: c.x - q + 2, y: c.y - q + 2, width: q * 2 - 4, height: q * 2 - 4)).fill() }
            else if v > 0 {
                let p = NSBezierPath()
                p.move(to: c)
                p.appendArc(withCenter: c, radius: q - 2, startAngle: -90, endAngle: -90 + v * 3.6)
                p.close(); p.fill()
            }
            return
        }
        let s = known[name]
        let color = s?.color.flatMap { NSColor(css: $0) } ?? ink
        guard let i = image(s?.symbol ?? "tag.fill", color, min(r.width, r.height) * 0.76) else { return }
        let k = min(1, r.width / i.size.width, r.height / i.size.height), z = CGSize(width: i.size.width * k, height: i.size.height * k)
        i.draw(in: CGRect(x: r.midX - z.width / 2, y: r.midY - z.height / 2, width: z.width, height: z.height),
               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
