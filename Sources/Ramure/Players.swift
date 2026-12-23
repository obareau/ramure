import AppKit

/// La fenêtre des joueurs : la même carte, sans rien de ce que le MJ garde pour lui. On la pose sur le second écran.
final class Players: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let mirror = Editor(), canvas: Canvas, spot = Spot(), board = Board(), drape = Drape(), tray = Tray(frame: NSRect(origin: .zero, size: Tray.size))
    private(set) var shown: UUID?
    var closed: () -> Void = {}

    /// Rien ne s'y clique : on regarde, on peut déplacer et zoomer.
    private final class Board: NSView {
        weak var canvas: Canvas?
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
        override func layout() { super.layout(); subviews.forEach { if !($0 is Tray) { $0.frame = bounds } }; place() }
        /// Le dé des joueurs grandit avec l'écran : on le lit du bout de la table.
        private func place() {
            guard let t = subviews.first(where: { $0 is Tray }) else { return }
            let k = max(1, min(bounds.width / 1000, bounds.height / 650) * 1.4), s = NSSize(width: Tray.size.width * k, height: Tray.size.height * k)
            t.frame = NSRect(x: bounds.midX - s.width / 2, y: bounds.height - s.height - 30 * k, width: s.width, height: s.height)
            t.setBoundsSize(Tray.size)
        }
        override func scrollWheel(with e: NSEvent) { canvas?.scrollWheel(with: e) }
        override func magnify(with e: NSEvent) { canvas?.magnify(with: e) }
        override func mouseDown(with e: NSEvent) { if e.clickCount == 2 { window?.toggleFullScreen(nil) } }
        override func keyDown(with e: NSEvent) { if e.charactersIgnoringModifiers?.lowercased() == "f" { window?.toggleFullScreen(nil) } }
    }

    init(beside: NSWindow?) {
        canvas = Canvas(editor: mirror)
        canvas.display = true
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 650), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "Vue des joueurs"
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(hex: 0x1B1A18)
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 400, height: 300)
        window.delegate = self
        mirror.changed = { [weak self] in self?.canvas.reload() }
        board.canvas = canvas
        spot.isHidden = true; drape.isHidden = true
        [canvas, spot, tray, drape].forEach(board.addSubview)
        board.toolTip = "Double-clic ou F : plein écran"
        window.contentView = board
        // Un second écran est sans doute celui des joueurs.
        if let s = NSScreen.screens.first(where: { $0 != beside?.screen }), NSScreen.screens.count > 1 {
            window.setFrameOrigin(NSPoint(x: s.visibleFrame.midX - 500, y: s.visibleFrame.midY - 325))
        } else if let f = beside?.frame { window.setFrameOrigin(NSPoint(x: f.minX + 60, y: f.minY + 40)) }
    }

    func windowWillClose(_ n: Notification) { tray.close(); closed() }

    /// Rideau : l'écran ne montre plus rien, le temps de préparer la suite.
    var curtain: Bool { get { !drape.isHidden } set { drape.isHidden = !newValue } }

    /// Un lancer fait devant tout le monde. `name` est vide quand l'idée tirée est voilée.
    func roll(_ t: Throw, name: String) { tray.roll(t, name: name) }

    private final class Drape: NSView {
        override var isOpaque: Bool { true }
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            NSColor(hex: 0x0E0E0D).setFill(); bounds.fill()
            let h = max(24, bounds.height / 14), cell = max(3, (h / 9).rounded())
            Renderer.weave(c, "rideau", CGRect(x: 0, y: 0, width: bounds.width, height: h), Theme.accent, cell: cell)
            Renderer.weave(c, "rideau", CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h), Theme.accent, cell: cell)
        }
    }

    func update(_ map: MindMap, night: Bool) {
        let m = map.forPlayers
        canvas.night = night
        if m != mirror.map { mirror.load(m); canvas.fit() }
        show(shown)
    }

    /// Montre une idée en grand, ou revient à la carte. Une idée voilée n'existe pas ici.
    func show(_ id: UUID?) {
        let i = id.flatMap { mirror.map.root.find($0) }
        shown = i?.id
        spot.isHidden = i == nil
        spot.set(i, mirror.map.images, night: canvas.night)
    }

    var visible: MindMap { mirror.map }

    private final class Spot: NSView {
        private var idea: Idea?, images: [String: Data] = [:], night = false
        override var isFlipped: Bool { true }
        override var isOpaque: Bool { true }
        func set(_ i: Idea?, _ m: [String: Data], night n: Bool) {
            idea = i; images = m; night = n
            setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(i?.text ?? "")
            needsDisplay = true
        }
        override func draw(_ r: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext, let i = idea else { return }
            let pal = night ? Palette.night : .day, z = min(bounds.width / 1000, bounds.height / 650), pad = 40 * z
            Renderer.paper(c, bounds, pal, scale: 1)
            Renderer.weave(c, i.text, CGRect(x: 0, y: bounds.height - 16 * z, width: bounds.width, height: 16 * z), Theme.accent, cell: max(2, (4 * z).rounded()))
            let mid = NSMutableParagraphStyle(); mid.alignment = .center
            let small = [i.detail].filter { !$0.isEmpty }.joined(), w = bounds.width - pad * 2, o: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine]
            let img = i.picture.flatMap { Pictures.image($0.id, images) }
            func type(_ s: CGFloat, _ bold: Bool) -> [NSAttributedString.Key: Any] { [.font: Theme.mono(s, bold: bold), .foregroundColor: pal.ink, .paragraphStyle: mid] }
            func tall(_ s: String, _ a: [NSAttributedString.Key: Any]) -> CGFloat { s.isEmpty ? 0 : ceil((s as NSString).boundingRect(with: NSSize(width: w, height: 1e5), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: a).height) }
            let room = bounds.height - 16 * z - pad * 2
            var size = (img == nil ? 76 : 34) * z
            while size > 12, tall(i.text, type(size, true)) > room * (img == nil ? 0.7 : 0.22) { size -= 2 }
            let a = type(size, true), b = type(max(12, 22 * z), false), h1 = tall(i.text, a), h2 = min(tall(small, b), room * 0.25), gap = small.isEmpty ? 0 : 14 * z
            var y = pad
            if let img, img.size.width > 0 {
                let box = NSRect(x: pad, y: pad, width: w, height: max(10, room - h1 - h2 - gap - (h1 > 0 ? 18 * z : 0))), k = min(box.width / img.size.width, box.height / img.size.height)
                let s = NSSize(width: img.size.width * k, height: img.size.height * k)
                img.draw(in: NSRect(x: box.midX - s.width / 2, y: box.midY - s.height / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
                y = box.maxY + 18 * z
            } else { y = pad + (room - h1 - h2 - gap) / 2 }
            (i.text as NSString).draw(with: NSRect(x: pad, y: y, width: w, height: h1), options: o, attributes: a)
            (small as NSString).draw(with: NSRect(x: pad, y: y + h1 + gap, width: w, height: h2), options: o, attributes: b)
        }
    }
}
