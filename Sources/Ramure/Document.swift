import AppKit
import UniformTypeIdentifiers

/// Un fichier .ramure. Enregistrement automatique, versions et onglets viennent de NSDocument.
@objc(MapDocument)
final class MapDocument: NSDocument {
    static let typeName = "com.robotariis.ramure.carte"
    let editor = Editor()
    private var controller: MapWindow? { windowControllers.first as? MapWindow }

    override init() {
        super.init()
        editor.undo = undoManager
        editor.touched = { [weak self] in self?.updateChangeCount($0) }
    }

    override class var autosavesInPlace: Bool { true }

    override func makeWindowControllers() { addWindowController(MapWindow(editor: editor)) }

    override func data(ofType: String) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(Waves.filled(editor.map))
    }

    override func read(from data: Data, ofType: String) throws {
        do { editor.load(try JSONDecoder().decode(MindMap.self, from: data)) }
        catch let f as Formats.Failure { throw f }
        catch { throw Formats.Failure.unreadable("ce n'est pas une carte Ramure valide") }
    }

    // Une phrase en cours d'écriture fait partie de la carte : on la range avant d'enregistrer ou de fermer.
    override func save(_ sender: Any?) { controller?.settle(); super.save(sender) }
    override func saveAs(_ sender: Any?) { controller?.settle(); super.saveAs(sender) }
    override func canClose(withDelegate d: Any, shouldClose s: Selector?, contextInfo c: UnsafeMutableRawPointer?) {
        controller?.settle()
        super.canClose(withDelegate: d, shouldClose: s, contextInfo: c)
    }

    /// La carte entière sur une page, couchée si elle est plus large que haute.
    override func printOperation(withSettings settings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        controller?.settle()
        let info = printInfo.copy() as! NSPrintInfo, r = Renderer.forExport(editor.map.secrets > 0 ? editor.map.forPlayers : editor.map, night: false)
        info.orientation = r.area.width > r.area.height ? .landscape : .portrait
        info.horizontalPagination = .fit; info.verticalPagination = .fit
        info.topMargin = 24; info.bottomMargin = 24; info.leftMargin = 24; info.rightMargin = 24
        info.dictionary().addEntries(from: Dictionary(uniqueKeysWithValues: settings.map { ($0.key.rawValue, $0.value) }))
        return NSPrintOperation(view: Sheet(r, NSSize(width: info.paperSize.width - 48, height: info.paperSize.height - 48)), printInfo: info)
    }

    private final class Sheet: NSView {
        let r: Renderer
        init(_ r: Renderer, _ s: NSSize) { self.r = r; super.init(frame: NSRect(origin: .zero, size: s)) }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func draw(_ d: NSRect) { if let c = NSGraphicsContext.current?.cgContext { c.saveGState(); r.fit(c, in: bounds); c.restoreGState() } }
    }

    /// Nom proposé : le texte du centre.
    override func defaultDraftName() -> String {
        let t = editor.map.root.text.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return t.isEmpty || t == "Idée centrale" ? "Carte" : String(t.prefix(60))
    }
}

/// Ouvre aussi les formats des autres, toujours dans une nouvelle carte : l'original n'est jamais réécrit.
final class Documents: NSDocumentController {
    override func openDocument(withContentsOf url: URL, display: Bool, completionHandler done: @escaping (NSDocument?, Bool, Error?) -> Void) {
        guard Formats.foreign.contains(url.pathExtension.lowercased()) else {
            super.openDocument(withContentsOf: url, display: display, completionHandler: done)
            return
        }
        do {
            let got = try Formats.read(try Data(contentsOf: url), ext: url.pathExtension, name: url.deletingPathExtension().lastPathComponent, folder: url.deletingLastPathComponent())
            let doc = try add(got.map, changed: true)
            noteNewRecentDocumentURL(url)
            done(doc, false, nil)
            if !got.ignored.isEmpty, let w = doc.windowControllers.first?.window {
                let a = NSAlert()
                a.messageText = "Carte importée, mais tout n'a pas suivi"
                a.informativeText = "Ramure ne sait pas reprendre :\n" + got.ignored.sorted { $0.key < $1.key }.map { "• \($0.key) : \($0.value)" }.joined(separator: "\n")
                    + "\n\nLe fichier d'origine n'est pas modifié."
                a.beginSheetModal(for: w)
            }
        } catch { done(nil, false, error) }
    }

    @discardableResult
    func add(_ map: MindMap, changed: Bool) throws -> MapDocument {
        guard let doc = try makeUntitledDocument(ofType: MapDocument.typeName) as? MapDocument else { throw Formats.Failure.empty }
        doc.editor.load(map)
        addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()
        if changed { doc.updateChangeCount(.changeDone) }
        return doc
    }
}

/// La fenêtre : façade, papier, fiche.
final class MapWindow: NSWindowController, NSWindowDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
    let editor: Editor
    let canvas: Canvas
    private let note: NotePanel
    private var header: Header!
    private let toolbox: Toolbox
    private let toolScroll = NSScrollView()
    private var conductor: Conductor?
    private var conducting: Bool { conductor?.superview != nil }
    private var home: URL? { (document as? NSDocument)?.fileURL?.deletingLastPathComponent() }
    private var players: Players?
    private let tray = Tray(frame: NSRect(origin: .zero, size: Tray.size))
    private var veilKey, diceKey, airKey, linkKey, styleKey, childKey, sisterKey, lampKey, doneKey, foldKey, sidesKey, noteKey, nightKey, fitKey: KeyCap!

    private final class Board: NSView {
        var arrange: (NSRect) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override func layout() { super.layout(); arrange(bounds) }
    }

    private var noteOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "note") }
        set { UserDefaults.standard.set(newValue, forKey: "note") }
    }
    private var stylesOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "styles") }
        set { UserDefaults.standard.set(newValue, forKey: "styles") }
    }
    private var night: Bool {
        get { UserDefaults.standard.bool(forKey: "nuit") }
        set { UserDefaults.standard.set(newValue, forKey: "nuit") }
    }

    init(editor: Editor) {
        self.editor = editor
        canvas = Canvas(editor: editor)
        note = NotePanel(editor: editor)
        toolbox = Toolbox(editor: editor)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: w)
        w.minSize = NSSize(width: 1050, height: 560)
        w.appearance = NSAppearance(named: .darkAqua)
        w.titlebarAppearsTransparent = true
        w.backgroundColor = NSColor(hex: 0x1B1A18)
        w.tabbingMode = .preferred
        w.delegate = self
        w.center()
        windowFrameAutosaveName = "carte"
        shouldCascadeWindows = true

        childKey = KeyCap("arrow.turn.down.right", "ENFANT", "Ajouter une idée sous celle-ci (Tab)", self, #selector(addChild))
        sisterKey = KeyCap("plus", "SŒUR", "Ajouter une idée au même niveau (Retour)", self, #selector(addSister))
        lampKey = KeyCap("lightbulb.fill", "VOYANT", "Allumer le voyant : important (⌘L)", self, #selector(toggleLamp))
        doneKey = KeyCap("checkmark", "FAIT", "Marquer comme fait (⌘K)", self, #selector(toggleDone))
        linkKey = KeyCap("arrow.up.right", "RELIER", "Tirer une flèche vers une autre idée (⌘J, ou ⌥ + glisser)", self, #selector(linkIdeas))
        styleKey = KeyCap("paintpalette.fill", "STYLES", "Couleurs, formes et tampons (⌘T)", self, #selector(toggleStyles))
        veilKey = KeyCap("eye.slash.fill", "VOILE", "Cacher la branche aux joueurs et aux exports, ou la dévoiler (⌘E)", self, #selector(toggleVeil))
        diceKey = KeyCap("dice.fill", "DÉ", "Tirer au sort parmi les enfants, ou lancer le dé écrit dans l'idée (⌘R)", self, #selector(rollDice))
        foldKey = KeyCap("rectangle.compress.vertical", "REPLIER", "Replier ou déplier la branche (Espace)", self, #selector(toggleFold))
        sidesKey = KeyCap("arrow.left.and.right", "2 CÔTÉS", "Branches des deux côtés, ou toutes à droite", self, #selector(toggleSides))
        fitKey = KeyCap("viewfinder", "CADRER", "Voir toute la carte (⌘0)", self, #selector(fitMap))
        noteKey = KeyCap("note.text", "NOTE", "Ouvrir la fiche : note et lien (⌘I)", self, #selector(toggleNote))
        nightKey = KeyCap("moon.fill", "NUIT", "Papier noir ou ivoire", self, #selector(toggleNight))
        airKey = KeyCap("dot.radiowaves.left.and.right", "ANTENNE", "Conducteur : dérouler la carte en grand, au chronomètre (⌥⌘P)", self, #selector(toggleConductor))
        header = Header(groups: [[childKey, sisterKey, linkKey], [lampKey, doneKey, foldKey], [veilKey, diceKey], [sidesKey, fitKey], [styleKey, noteKey, nightKey, airKey]])
        header.search.delegate = self
        header.search.searchMenuTemplate = MainMenu.search(self)
        toolScroll.documentView = toolbox
        toolScroll.hasVerticalScroller = true
        toolScroll.autohidesScrollers = true
        toolScroll.backgroundColor = Theme.panel
        toolbox.ask = { [weak self] in self?.ask($0, $1, $2, $3) }

        let board = Board()
        [canvas, note, toolScroll, header, tray].forEach { board.addSubview($0) }
        board.arrange = { [weak self] b in
            guard let self else { return }
            let top: CGFloat = 60, side: CGFloat = self.noteOpen ? 300 : 0, left: CGFloat = self.stylesOpen ? Toolbox.width : 0
            let hide = self.conducting
            self.canvas.isHidden = hide; self.header.isHidden = hide
            self.toolScroll.isHidden = hide || !self.stylesOpen
            self.toolScroll.frame = NSRect(x: 0, y: top, width: Toolbox.width, height: b.height - top)
            self.header.frame = NSRect(x: 0, y: 0, width: b.width, height: top)
            self.canvas.frame = NSRect(x: left, y: top, width: b.width - side - left, height: b.height - top)
            if let c = self.conductor, c.superview != nil { c.frame = b }
            self.tray.setFrameOrigin(hide ? NSPoint(x: b.width - Tray.size.width - 16, y: b.height - Tray.size.height - 120) : NSPoint(x: left + 16, y: b.height - Tray.size.height - 16))
            self.note.isHidden = hide || !self.noteOpen
            self.note.frame = NSRect(x: b.width - side, y: top, width: 300, height: b.height - top)
        }
        w.contentView = board
        canvas.night = night
        canvas.home = { [weak self] in self?.home }
        canvas.lost = { [weak self] in self?.findSound($0) }
        canvas.zoomed = { [weak self] in self?.showNumbers() }
        canvas.writing = { [weak self] in self?.clearSearch() }
        canvas.contextMenu = { MainMenu.idea() }
        canvas.arrowMenu = { MainMenu.arrow() }
        canvas.editArrow = { [weak self] _ in self?.labelArrow() }
        editor.changed = { [weak self] in self?.canvas.reload(); self?.canvas.selectionChanged(); self?.refresh(); self?.conductor?.reload(); self?.mirror() }
        editor.selected = { [weak self] in self?.canvas.selectionChanged(); self?.refresh() }
        editor.finishTyping = { [weak self] in self?.canvas.commit(); self?.note.commit() }
        canvas.reload()
        refresh()
        w.initialFirstResponder = canvas
        w.makeFirstResponder(canvas)
    }
    required init?(coder: NSCoder) { fatalError() }

    func settle() { if noteOpen { note.commitLink() }; editor.finishTyping() }
    func windowWillClose(_ n: Notification) {
        toolbox.stopPicking()
        conductor?.close()
        tray.close()
        players?.window.close()
        if let id = Player.shared.idea, editor.map.root.find(id) != nil { Player.shared.stop() }
    }
    func windowDidResignKey(_ n: Notification) { editor.finishTyping() }

    private var ideas = 0, dones = 0
    private func refresh() {
        let i = editor.current, root = i.id == editor.map.root.id
        remember(i.id)
        ideas = 0; dones = 0
        editor.map.root.walk { ideas += 1; if $0.done { dones += 1 } }
        lampKey.lit = i.lamp; veilKey.lit = editor.map.isVeiled(i.id); veilKey.isEnabled = !root; doneKey.lit = i.done; foldKey.lit = i.folded
        foldKey.isEnabled = !root && !i.children.isEmpty
        sidesKey.lit = editor.map.twoSided; noteKey.lit = noteOpen; nightKey.lit = canvas.night
        styleKey.lit = stylesOpen
        note.refresh()
        if stylesOpen { toolbox.rebuild() }
        showNumbers()
        if !header.search.stringValue.isEmpty { findHits() }
    }
    private func showNumbers() {
        let n = editor.chosen.count
        header.screen.cells = [n > 1 ? ("CHOISIES", "\(n)") : ("IDÉES", "\(ideas)"), ("FAITES", "\(dones)"), ("ZOOM", "\(Int((canvas.scale * 100).rounded()))%")]
    }

    // MARK: actions

    @objc func addChild() { canvas.addChild() }
    @objc func addSister() { canvas.addSibling(after: true) }
    @objc func editIdea() { canvas.edit() }
    /// Bascule toutes les idées choisies ensemble : si une seule est éteinte, on les allume toutes.
    private func flip(_ name: String, _ k: WritableKeyPath<Idea, Bool>) {
        let ids = Set(editor.chosen), on = !ids.allSatisfy { editor.map.root.find($0)?[keyPath: k] == true }
        editor.perform(name) { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i[keyPath: k] = on } } }
    }
    @objc func toggleLamp() { flip("Voyant", \.lamp) }
    @objc func toggleDone() { flip("Fait", \.done) }
    @objc func toggleFold() { canvas.toggleFold(editor.selection) }
    @objc func toggleSides() { editor.perform("Disposition") { $0.twoSided.toggle() }; canvas.fit() }
    @objc func fitMap() { canvas.fit() }
    @objc func zoomIn() { canvas.zoom(by: 1.25, animated: true) }
    @objc func zoomOut() { canvas.zoom(by: 0.8, animated: true) }
    @objc func toggleNight() { night.toggle(); canvas.night = night; refresh(); mirror() }
    @objc func toggleNote() {
        settle()
        noteOpen.toggle()
        window?.contentView?.needsLayout = true
        window?.contentView?.layoutSubtreeIfNeeded()
        refresh()
        if noteOpen { note.focus() } else { window?.makeFirstResponder(canvas) }
    }
    @objc func toggleStyles() {
        settle()
        stylesOpen.toggle()
        window?.contentView?.needsLayout = true
        window?.contentView?.layoutSubtreeIfNeeded()
        if !stylesOpen { toolbox.stopPicking() }
        refresh()
        window?.makeFirstResponder(canvas)
    }
    @objc func openLink() { canvas.follow(link: editor.current.link) }
    @objc func linkIdeas() { window?.makeFirstResponder(canvas); canvas.startLink() }
    @objc func toggleBold2() { toolbox.toggleBold() }
    @objc func biggerText() { toolbox.resize(by: 1) }
    @objc func smallerText() { toolbox.resize(by: -1) }
    @objc func clearLook() { toolbox.clear() }
    @objc func colorBranches() { toolbox.rainbow() }
    @objc func isolateBranch() { canvas.isolate(canvas.focus == nil ? editor.selection : nil) }
    @objc func copyAddress() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("#" + editor.selection.uuidString, forType: .string)
    }
    @objc func insertImage() {
        guard let window else { return }
        settle()
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image]
        p.allowsMultipleSelection = true
        p.beginSheetModal(for: window) { [weak self] r in if r == .OK { self?.canvas.insert(files: p.urls) } }
    }
    @objc func removeImage() {
        let ids = Set(editor.chosen)
        editor.perform("Retirer l'image") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.picture = nil } } }
    }
    // MARK: son, durée, conducteur

    @objc func insertSound() {
        guard let window else { return }
        settle()
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        p.allowsMultipleSelection = true
        p.beginSheetModal(for: window) { [weak self] r in if r == .OK { self?.canvas.insert(files: p.urls) } }
    }
    @objc func removeSound() {
        let ids = Set(editor.chosen)
        if let id = Player.shared.idea, ids.contains(id) { Player.shared.stop() }
        editor.perform("Retirer le son") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.sound = nil } } }
    }
    @objc func playSound() { canvas.listen(editor.selection) }
    @objc func setTime() {
        settle()
        let ids = Set(editor.chosen)
        ask("Durée prévue", "3 = trois minutes. Aussi : 3:20, 90s, 1h15. Vide pour l'enlever. Sur un parent, elle vaut pour toute la branche.", editor.current.seconds.map(Clock.text) ?? "") { [weak self] s in
            let v = Clock.parse(s)
            guard v != nil || s.isEmpty || s == "0" else { NSSound.beep(); return }
            self?.editor.perform("Changer la durée") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.seconds = v } } }
        }
    }
    /// Le fichier n'est plus là : on propose de montrer où il est passé.
    private func findSound(_ id: UUID) {
        guard let window, let s = editor.map.root.find(id)?.sound else { return }
        let a = NSAlert()
        a.messageText = "« \(s.name) » est introuvable"
        a.informativeText = "Il était ici :\n\(s.path)"
        a.addButton(withTitle: "Retrouver…"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { [weak self] r in
            guard r == .alertFirstButtonReturn else { return }
            DispatchQueue.main.async {
                let p = NSOpenPanel()
                p.allowedContentTypes = [.audio]
                p.beginSheetModal(for: window) { r in
                    guard r == .OK, let u = p.url, let new = Sounds.load(u) else { return }
                    self?.editor.perform("Retrouver le son") { $0.root.mutate(id) { $0.sound = new } }
                }
            }
        }
    }

    // MARK: jeu de rôle

    /// Les joueurs ne voient jamais une phrase en cours d'écriture : on attend qu'elle soit finie, et peut-être voilée.
    private func mirror() { if !editor.isTyping { players?.update(editor.map, night: canvas.night) } }

    private var here: UUID { conducting ? conductor!.step.idea.id : editor.selection }

    @objc func toggleVeil() {
        settle()
        let ids = conducting ? [here] : editor.map.tops(Set(editor.chosen)).map(\.id)
        guard !ids.isEmpty, ids != [editor.map.root.id] else { NSSound.beep(); return }
        let open = ids.allSatisfy(editor.map.isVeiled)
        editor.perform(open ? "Dévoiler" : "Voiler") { m in for id in ids { if open { m.unveil(id) } else { m.root.mutate(id) { $0.secret = true } } } }
    }

    @objc func rollDice() {
        settle()
        guard let i = editor.map.root.find(here) else { return }
        var g = SystemRandomNumberGenerator()
        guard let t = Throw.from(i, &g) else { NSSound.beep(); tray.say("Tout est déjà sorti (⌘K remet une idée en jeu)"); return }
        let name = t.target.flatMap { editor.map.root.find($0)?.text.components(separatedBy: .newlines).joined(separator: " ") } ?? ""
        tray.roll(t, name: name) { [weak self] in
            guard let self, let id = t.target, self.editor.map.root.find(id) != nil else { return }
            if self.conducting { self.conductor?.go(to: id) } else { self.canvas.go(to: id) }
        }
    }

    @objc func togglePlayers() {
        settle()
        if let p = players { p.window.close(); return }
        openPlayers()
    }
    @discardableResult
    private func openPlayers() -> Players {
        if let p = players { return p }
        let p = Players(beside: window)
        players = p
        p.closed = { [weak self] in self?.players = nil }
        p.update(editor.map, night: canvas.night)
        // Sans prendre le clavier au MJ.
        p.window.orderFront(nil)
        return p
    }

    @objc func showBig() {
        settle()
        let id = here
        if let p = players, p.shown == id { p.show(nil); return }
        guard editor.map.isVeiled(id) else { openPlayers().show(id); return }
        guard let window else { return }
        let a = NSAlert()
        a.messageText = "Cette idée est voilée"
        a.informativeText = "Pour la montrer aux joueurs, il faut la dévoiler, avec sa branche et les idées qui y mènent."
        a.addButton(withTitle: "Dévoiler et montrer"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { [weak self] r in
            guard r == .alertFirstButtonReturn, let self else { return }
            self.editor.perform("Dévoiler") { $0.unveil(id) }
            self.openPlayers().show(id)
        }
    }

    @objc func addGauge() {
        settle()
        let ids = Set(editor.chosen)
        ask("Ajouter une jauge", "Un nom et deux nombres. Un clic à droite de la jauge monte d'un cran, à gauche descend. Jusqu'à 12, elle se dessine en crans.", "PV : 10/10") { [weak self] s in
            guard let t = NotePanel.attributes(s).first, Gauge(t.value) != nil else { NSSound.beep(); return }
            self?.editor.perform("Ajouter une jauge") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.attributes.append(t) } } }
        }
    }

    @objc func toggleConductor() {
        guard let board = window?.contentView else { return }
        if let c = conductor, c.superview != nil {
            c.removeFromSuperview()
            board.needsLayout = true
            board.layoutSubtreeIfNeeded()
            airKey.lit = c.busy
            if canvas.layout[c.step.idea.id] != nil { editor.select(c.step.idea.id) }
            window?.makeFirstResponder(canvas)
            return
        }
        settle()
        let c = conductor ?? Conductor(editor: editor)
        conductor = c
        c.home = { [weak self] in self?.home }
        c.lost = { [weak self] in self?.findSound($0) }
        c.leave = { [weak self] in self?.toggleConductor() }
        c.game = { [weak self] k in
            switch k { case "d": self?.rollDice(); case "v": self?.toggleVeil(); default: self?.showBig() }
        }
        c.frame = board.bounds
        board.addSubview(c, positioned: .below, relativeTo: tray)
        board.needsLayout = true
        board.layoutSubtreeIfNeeded()
        c.open(branch: canvas.focus, from: editor.selection)
        window?.makeFirstResponder(c)
    }

    @objc func sortChildren() {
        let id = editor.selection
        editor.perform("Trier") { $0.root.mutate(id) { $0.children.sort { $0.text.localizedStandardCompare($1.text) == .orderedAscending } } }
    }
    /// Chaque ligne du texte devient une idée ; la première garde la branche.
    @objc func splitIdea() {
        let i = editor.current
        guard let p = editor.map.parent(of: i.id), let k = p.children.firstIndex(where: { $0.id == i.id }) else { return }
        let lines = i.text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard lines.count > 1 else { NSSound.beep(); return }
        editor.perform("Scinder") { m in
            m.root.mutate(i.id) { $0.text = lines[0] }
            for (n, l) in lines.dropFirst().enumerated() { m.insert(Idea(l), in: p.id, at: k + 1 + n, side: i.side) }
        }
    }
    /// Les idées choisies se fondent dans la première, enfants compris.
    @objc func joinIdeas() {
        let list = editor.map.tops(Set(editor.chosen))
        guard list.count > 1 else { NSSound.beep(); return }
        editor.perform("Fusionner", select: list[0].id) { m in
            for i in list.dropFirst() {
                m.root.remove(i.id)
                m.root.mutate(list[0].id) { t in
                    t.text += "\n" + i.text
                    if !i.note.isEmpty { t.note += (t.note.isEmpty ? "" : "\n\n") + i.note }
                    if !i.detail.isEmpty { t.detail += (t.detail.isEmpty ? "" : "\n") + i.detail }
                    t.attributes += i.attributes
                    t.icons += i.icons.filter { !t.icons.contains($0) }
                    if t.picture == nil { t.picture = i.picture }
                    if t.link.isEmpty { t.link = i.link }
                    if t.sound == nil { t.sound = i.sound }
                    if t.seconds == nil { t.seconds = i.seconds }
                    t.children += i.children
                }
                // Les flèches de l'idée absorbée suivent.
                for k in m.arrows.indices {
                    if m.arrows[k].from == i.id { m.arrows[k].from = list[0].id }
                    if m.arrows[k].to == i.id { m.arrows[k].to = list[0].id }
                }
            }
        }
    }
    @objc func branchToMap() {
        settle()
        var c = editor.map.clip([editor.current]).fresh()
        guard !c.ideas.isEmpty else { return }
        c.ideas[0].side = nil
        var m = MindMap(root: c.ideas[0])
        m.images = c.images; m.arrows = c.arrows; m.styles = c.styles
        _ = try? (NSDocumentController.shared as? Documents)?.add(m, changed: true)
    }

    // MARK: flèche choisie

    private func changeArrow(_ name: String, _ f: (inout Arrow) -> Void) {
        guard let id = canvas.arrow else { return }
        editor.perform(name) { m in if let k = m.arrows.firstIndex(where: { $0.id == id }) { f(&m.arrows[k]) } }
    }
    @objc func labelArrow() {
        guard let a = editor.map.arrows.first(where: { $0.id == canvas.arrow }) else { return }
        ask("Texte de la flèche", "", a.label) { [weak self] s in self?.changeArrow("Texte de la flèche") { $0.label = s } }
    }
    @objc func reverseArrow() { changeArrow("Inverser la flèche") { swap(&$0.from, &$0.to) } }
    @objc func bothArrow() { changeArrow("Double sens") { $0.both.toggle() } }
    @objc func colorArrow(_ s: NSMenuItem) { changeArrow("Couleur de la flèche") { $0.color = s.representedObject as? String } }
    @objc func deleteArrow() { if canvas.arrow != nil { canvas.delete(nil) } }

    // MARK: questions

    func ask(_ title: String, _ info: String, _ value: String, _ done: @escaping (String) -> Void) {
        guard let window else { return }
        let a = NSAlert(), f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        a.messageText = title; a.informativeText = info
        f.stringValue = value
        a.accessoryView = f
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        a.beginSheetModal(for: window) { r in if r == .alertFirstButtonReturn { done(f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) } }
    }

    @objc func replaceText() {
        guard let window else { return }
        settle()
        let a = NSAlert(), box = NSStackView(frame: NSRect(x: 0, y: 0, width: 280, height: 56))
        let f = NSTextField(string: header.search.stringValue), t = NSTextField(string: "")
        f.placeholderString = "Chercher"; t.placeholderString = "Remplacer par"
        box.orientation = .vertical; box.spacing = 8
        [f, t].forEach { box.addArrangedSubview($0); $0.widthAnchor.constraint(equalToConstant: 280).isActive = true }
        a.messageText = "Remplacer dans toute la carte"
        a.informativeText = "Textes, détails et notes. Une seule étape à annuler."
        a.accessoryView = box
        a.addButton(withTitle: "Remplacer"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        a.beginSheetModal(for: window) { [weak self] r in
            guard r == .alertFirstButtonReturn, !f.stringValue.isEmpty else { return }
            self?.editor.perform("Remplacer") { m in
                m.root.mutateAll { i, _ in
                    for k in [\Idea.text, \Idea.detail, \Idea.note] { i[keyPath: k] = i[keyPath: k].replacingOccurrences(of: f.stringValue, with: t.stringValue, options: .caseInsensitive) }
                }
            }
        }
    }

    // MARK: retour sur ses pas

    private var trail: [UUID] = [], place = -1
    private func remember(_ id: UUID) {
        guard !editor.isTyping, !(trail.indices.contains(place) && trail[place] == id) else { return }
        trail = Array(trail.prefix(place + 1).suffix(200)) + [id]
        place = trail.count - 1
    }
    private func travel(_ d: Int) {
        var k = place + d
        while trail.indices.contains(k), editor.map.root.find(trail[k]) == nil { k += d }
        guard trail.indices.contains(k) else { NSSound.beep(); return }
        place = k
        canvas.go(to: trail[k])
    }
    @objc func goBack() { travel(-1) }
    @objc func goForward() { travel(1) }
    private var topIDs: [UUID] { editor.map.tops(Set(editor.chosen)).map(\.id) }
    @objc func moveUp2() { let ids = topIDs; editor.perform("Monter") { m in for id in ids { guard m.shift(id, by: -1) else { break } } } }
    @objc func moveDown2() { let ids = topIDs; editor.perform("Descendre") { m in for id in ids.reversed() { guard m.shift(id, by: 1) else { break } } } }
    @objc func moveLeft2() { step(toward: -1) }
    @objc func moveRight2() { step(toward: 1) }
    private func step(toward x: CGFloat) {
        let id = editor.selection
        guard let n = canvas.layout[id], n.depth > 0 else { return }
        editor.perform("Déplacer la branche") { if n.side == x { $0.demote(id) } else { $0.promote(id) } }
    }
    @objc func duplicateIdea() {
        let list = editor.map.tops(Set(editor.chosen))
        guard let last = list.last, let p = editor.map.parent(of: last.id), let k = p.children.firstIndex(where: { $0.id == last.id }) else { return }
        let c = editor.map.clip(list).fresh()
        editor.perform("Dupliquer", select: c.ideas[0].id) { $0.paste(c, in: p.id, at: k + 1, side: p.children[k].side) }
    }
    /// 1 à 4 niveaux visibles, 0 = tout.
    @objc func showLevels(_ s: NSMenuItem) {
        editor.perform("Niveaux visibles") { $0.unfold(levels: s.tag == 0 ? 10000 : s.tag) }
        canvas.fit()
    }

    func validateMenuItem(_ m: NSMenuItem) -> Bool {
        let i = editor.current, root = i.id == editor.map.root.id
        // La carte est cachée par le conducteur : rien ne doit la modifier à l'aveugle.
        switch m.action {
        case #selector(toggleVeil):
            let v = editor.map.isVeiled(here)
            m.title = v ? "Dévoiler" : "Voiler"; m.state = v ? .on : .off
            return here != editor.map.root.id
        case #selector(togglePlayers): m.state = players == nil ? .off : .on; return true
        case #selector(showBig): m.state = players?.shown == here ? .on : .off; return true
        case #selector(rollDice): return true
        default: break
        }
        if conducting { m.state = m.action == #selector(toggleConductor) ? .on : .off; return m.action == #selector(toggleConductor) }
        switch m.action {
        case #selector(toggleConductor): m.state = .off
        case #selector(removeSound): return i.sound != nil
        case #selector(playSound): m.title = Player.shared.playing && Player.shared.idea == i.id ? "Arrêter le son" : "Écouter le son (⇧Espace)"; return i.sound != nil
        case #selector(toggleLamp): m.state = i.lamp ? .on : .off
        case #selector(toggleDone): m.state = i.done ? .on : .off
        case #selector(toggleNight): m.state = canvas.night ? .on : .off
        case #selector(toggleNote): m.state = noteOpen ? .on : .off
        case #selector(toggleSides): m.state = editor.map.twoSided ? .on : .off
        case #selector(toggleFold): m.title = i.folded ? "Déplier la branche" : "Replier la branche"; return !root && !i.children.isEmpty
        case #selector(toggleStyles): m.state = stylesOpen ? .on : .off
        case #selector(isolateBranch): m.title = canvas.focus == nil ? "Isoler la branche" : "Revenir à toute la carte"; return canvas.focus != nil || !root
        case #selector(toggleFilter): m.state = filtering ? .on : .off
        case #selector(bothArrow): m.state = editor.map.arrows.first { $0.id == canvas.arrow }?.both == true ? .on : .off
        case #selector(removeImage): return i.picture != nil
        case #selector(sortChildren): return i.children.count > 1
        case #selector(joinIdeas): return editor.chosen.count > 1
        case #selector(splitIdea): return !root && i.text.contains("\n")
        case #selector(goBack): return place > 0
        case #selector(goForward): return place + 1 < trail.count
        case #selector(openLink): return !i.link.isEmpty
        case #selector(moveUp2), #selector(moveDown2), #selector(moveLeft2), #selector(moveRight2):
            // Pendant la frappe, ⌘ + flèches appartient au texte.
            return !root && window?.firstResponder === canvas
        case #selector(duplicateIdea): return !root
        default: break
        }
        return true
    }

    // MARK: recherche

    private var found: [UUID] = [], at = -1, asked = ""

    @objc func startSearch() { window?.makeFirstResponder(header.search) }

    /// Vrai : ce qui ne répond pas disparaît. Faux : il est seulement estompé.
    private var filtering = false
    @objc func toggleFilter() {
        filtering.toggle()
        findHits()
        if filtering, header.search.stringValue.isEmpty { startSearch() }
    }
    /// Ajoute un critère « #… » à la recherche.
    @objc func addToken(_ s: NSMenuItem) {
        guard let t = s.representedObject as? String else { return }
        header.search.stringValue = (header.search.stringValue + " " + t).trimmingCharacters(in: .whitespaces)
        findHits()
    }

    /// Du texte, des critères « #fait », « #voyant », « #note »…, ou le nom d'un tampon ou d'un style.
    static func matcher(_ q: String) -> (Idea) -> Bool {
        let o: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let words = q.split(separator: " ").map(String.init)
        let tokens = words.filter { $0.hasPrefix("#") && $0.count > 1 }.map { String($0.dropFirst()).folding(options: o, locale: nil).lowercased() }
        let text = words.filter { !$0.hasPrefix("#") }.joined(separator: " ")
        return { i in
            for t in tokens {
                let ok: Bool
                switch t {
                case "fait": ok = i.done
                case "afaire": ok = !i.done
                case "voyant": ok = i.lamp
                case "note": ok = !i.note.isEmpty
                case "lien": ok = !i.link.isEmpty
                case "image": ok = i.picture != nil
                case "voile": ok = i.secret
                case "son": ok = i.sound != nil
                case "duree": ok = i.time != nil
                case "tampon": ok = !i.icons.isEmpty
                default: ok = (i.icons.map(Stamps.label) + i.icons + [i.style ?? ""]).contains { $0.replacingOccurrences(of: " ", with: "").range(of: t, options: o) != nil }
                }
                if !ok { return false }
            }
            if text.isEmpty { return true }
            let all = [i.text, i.detail, i.note, i.link] + i.attributes.flatMap { [$0.name, $0.value] }
            return all.joined(separator: "\n").range(of: text, options: o) != nil
        }
    }

    private func findHits() {
        let q = header.search.stringValue.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { found = []; asked = ""; canvas.hits = nil; canvas.filter = nil; return }
        found = []
        let match = Self.matcher(q)
        editor.map.root.walk { if match($0) { found.append($0.id) } }
        if q != asked { asked = q; at = -1 }
        guard !filtering else { canvas.hits = nil; canvas.filter = Set(found); return }
        canvas.filter = nil
        // Une branche repliée qui contient une réponse reste allumée.
        var show = Set(found)
        for id in found {
            if let hiddenIn = editor.map.root.path(to: id)?.first(where: { editor.map.root.find($0)?.folded == true }) { show.insert(hiddenIn) }
        }
        canvas.hits = show
    }

    func controlTextDidChange(_ n: Notification) { findHits() }

    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { next(); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { endSearch(); return true }
        if s == #selector(NSResponder.insertTab(_:)) || s == #selector(NSResponder.moveDown(_:)) { window?.makeFirstResponder(canvas); return true }
        return false
    }

    private func next() {
        guard !found.isEmpty else { NSSound.beep(); return }
        at = (at + 1) % found.count
        let id = found[at]
        canvas.go(to: id)
    }

    private func clearSearch() {
        guard !header.search.stringValue.isEmpty else { return }
        header.search.stringValue = ""
        findHits()
    }

    private func endSearch() {
        clearSearch()
        window?.makeFirstResponder(canvas)
    }

    // MARK: export

    @objc func export(_ s: NSMenuItem) {
        guard let window, let ext = s.representedObject as? String else { return }
        settle()
        let p = NSSavePanel()
        p.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
        p.nameFieldStringValue = (document as? NSDocument).map { ($0.displayName as NSString).deletingPathExtension } ?? "Carte"
        p.canCreateDirectories = true
        // Une carte à secrets sort d'office en version joueurs.
        let n = editor.map.secrets, safe = NSButton(checkboxWithTitle: "Version joueurs : sans les idées voilées (\(n)), les notes ni les sons", target: nil, action: nil)
        safe.state = n > 0 ? .on : .off
        if n > 0 {
            let box = NSView(frame: NSRect(x: 0, y: 0, width: safe.fittingSize.width + 40, height: 44))
            safe.frame = NSRect(x: 20, y: 11, width: safe.fittingSize.width, height: 22)
            box.addSubview(safe)
            p.accessoryView = box
        }
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let url = p.url, let self else { return }
            do { try Self.write(safe.state == .on ? self.editor.map.forPlayers : self.editor.map, ext: ext, night: self.canvas.night, to: url) } catch { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }

    static func write(_ map: MindMap, ext: String, night: Bool, to url: URL) throws {
        let d: Data?
        switch ext {
        case "pdf": d = Renderer.forExport(map, night: night).pdf()
        case "png": d = Renderer.forExport(map, night: night).png()
        case "md": d = Data(Formats.markdown(map.root).utf8)
        case "opml": d = Data(Formats.opml(map.root).utf8)
        case "mm":
            // Freeplane garde les images à part : un dossier voisin les reçoit.
            let name = url.deletingPathExtension().lastPathComponent + "_images"
            if !map.images.isEmpty {
                let dir = url.deletingLastPathComponent().appendingPathComponent(name)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                for (id, data) in map.images { try data.write(to: dir.appendingPathComponent(id + "." + Pictures.ext(data)), options: .atomic) }
            }
            d = Data(Formats.freeplane(map, folder: name).utf8)
        case "html": d = Data(Formats.html(map).utf8)
        case "txt": d = Data(Formats.plain(map.root).utf8)
        default: d = try JSONEncoder().encode(Waves.filled(map))
        }
        guard let d else { throw CocoaError(.fileWriteUnknown) }
        try d.write(to: url, options: .atomic)
    }
}
