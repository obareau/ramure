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
