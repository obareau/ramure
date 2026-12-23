import AppKit

extension NSColor {
    convenience init(hex: UInt32, _ alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Charte Robōtariis : noir, crème, un seul accent orange, Menlo partout.
enum Theme {
    static let bg = NSColor(hex: 0x0A0A0A)
    static let panel = NSColor(hex: 0x1B1A18)
    static let line = NSColor(hex: 0x2E2E2E)
    static let cream = NSColor(hex: 0xF3EEE3)
    static let accent = NSColor(hex: 0xF97316)

    static func mono(_ size: CGFloat, bold: Bool = false) -> NSFont {
        NSFont(name: bold ? "Menlo-Bold" : "Menlo-Regular", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
    }
}

/// Les deux papiers : ivoire le jour, noir la nuit.
struct Palette {
    var paper, dot, ink, card, edge, cable, shine, box, boxInk: NSColor
    static let day = Palette(paper: NSColor(hex: 0xF1EBDF), dot: NSColor(hex: 0xCFC6B4), ink: NSColor(hex: 0x171512),
                             card: NSColor(hex: 0xFFFDF8), edge: NSColor(hex: 0xBDB3A0), cable: NSColor(hex: 0x24211D),
                             shine: NSColor(hex: 0x8D857A), box: NSColor(hex: 0x171512), boxInk: NSColor(hex: 0xF3EEE3))
    static let night = Palette(paper: NSColor(hex: 0x0E0E0D), dot: NSColor(hex: 0x292724), ink: NSColor(hex: 0xEDE8DD),
                               card: NSColor(hex: 0x1D1B19), edge: NSColor(hex: 0x4A453E), cable: NSColor(hex: 0x6B645A),
                               shine: NSColor(hex: 0xA79E90), box: NSColor(hex: 0xEDE8DD), boxInk: NSColor(hex: 0x171512))
}

extension NSColor {
    /// « #RRGGBB » ou « #RRGGBBAA » (transparence ignorée).
    convenience init?(css: String) {
        let h = css.hasPrefix("#") ? css.dropFirst() : css[...]
        guard h.count == 6 || h.count == 8, let v = UInt32(h.prefix(6), radix: 16) else { return nil }
        self.init(hex: v)
    }
    var css: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        func b(_ x: CGFloat) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", b(c.redComponent), b(c.greenComponent), b(c.blueComponent))
    }
    /// Clarté relative (WCAG).
    var luminance: CGFloat {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        func l(_ x: CGFloat) -> CGFloat { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * l(c.redComponent) + 0.7152 * l(c.greenComponent) + 0.0722 * l(c.blueComponent)
    }
    func contrast(_ o: NSColor) -> CGFloat {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Onze encres, choisies pour tenir ensemble sur l'ivoire comme sur le noir.
enum Inks {
    static let all: [(css: String, name: String)] = [
        ("#171512", "Noir"), ("#8A8378", "Gris"), ("#F3EEE3", "Crème"), ("#D64533", "Rouge"), ("#F97316", "Orange"), ("#E9B93A", "Jaune"),
        ("#5E8C4A", "Vert"), ("#2F8F8B", "Sarcelle"), ("#3B6EA8", "Bleu"), ("#7A5AA0", "Violet"), ("#D4759B", "Rose"),
    ]
    /// Ordre pour une couleur par branche : des voisines bien distinctes.
    static let branches = ["#D64533", "#3B6EA8", "#5E8C4A", "#E9B93A", "#7A5AA0", "#2F8F8B", "#D4759B", "#F97316"]
}
