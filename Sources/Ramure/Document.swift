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
    private var deck: Deck!, fight: Combat?, journal = Journal(), openDice = false
    private var freeKey, veilKey, deckKey, airKey, linkKey, styleKey, patchKey, childKey, sisterKey, braceKey, lampKey, doneKey, foldKey, sidesKey, noteKey, nightKey, fitKey: KeyCap!

    private final class Board: NSView {
        var arrange: (NSRect) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override func layout() { super.layout(); arrange(bounds) }
    }

    private var noteOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "note") }
        set { UserDefaults.standard.set(newValue, forKey: "note") }
    }
    /// Touches de jeu, de patch et d'antenne en façade. Sans elles, tout reste dans les menus.
    private var extras: Bool {
        get { UserDefaults.standard.bool(forKey: "touches") }
        set { UserDefaults.standard.set(newValue, forKey: "touches") }
    }
    private var deckOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "mj") }
        set { UserDefaults.standard.set(newValue, forKey: "mj") }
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
        braceKey = KeyCap("curlybraces", "RÉUNIR", "Réunir les idées choisies sous une accolade et écrire leur résumé (⇧⌘J)", self, #selector(summarize))
        styleKey = KeyCap("paintpalette.fill", "STYLES", "Couleurs, formes et tampons (⌘T)", self, #selector(toggleStyles))
        veilKey = KeyCap("eye.slash.fill", "VOILE", "Cacher la branche aux joueurs et aux exports, ou la dévoiler (⌘E)", self, #selector(toggleVeil))
        deckKey = KeyCap("dice.fill", "MJ", "Écran du MJ : dés, pile ou face, combat, vue des joueurs, journal (⌥⌘R)", self, #selector(toggleDeck))
        foldKey = KeyCap("rectangle.compress.vertical", "REPLIER", "Replier ou déplier la branche (Espace)", self, #selector(toggleFold))
        sidesKey = KeyCap("arrow.left.and.right", "2 CÔTÉS", "Branches des deux côtés, ou toutes à droite", self, #selector(toggleSides))
        fitKey = KeyCap("viewfinder", "CADRER", "Voir toute la carte (⌘0)", self, #selector(fitMap))
        noteKey = KeyCap("note.text", "NOTE", "Ouvrir la fiche : note et lien (⌘I)", self, #selector(toggleNote))
        nightKey = KeyCap("moon.fill", "NUIT", "Papier noir ou ivoire", self, #selector(toggleNight))
        airKey = KeyCap("dot.radiowaves.left.and.right", "ANTENNE", "Conducteur : dérouler la carte en grand, au chronomètre (⌥⌘P)", self, #selector(toggleConductor))
        freeKey = KeyCap("hand.draw.fill", "LIBRE", "Pose libre : une idée glissée reste où on la lâche (⌥⌘L). Sans cette touche : ⇧ pendant le glisser", self, #selector(toggleLoose))
        patchKey = KeyCap("cable.connector", "PATCH", "Mode patch : tirer des câbles audio, CV, gate et MIDI entre les prises (⌥⌘C)", self, #selector(togglePatch))
        header = Header(groups: [[childKey, sisterKey, linkKey, braceKey], [lampKey, doneKey, foldKey], [freeKey, sidesKey, fitKey], [styleKey, noteKey, nightKey], [veilKey, deckKey, patchKey, airKey]])
        header.search.delegate = self
        header.search.searchMenuTemplate = MainMenu.search(self)
        toolScroll.documentView = toolbox
        toolScroll.hasVerticalScroller = true
        toolScroll.autohidesScrollers = true
        toolScroll.backgroundColor = Theme.panel
        toolbox.ask = { [weak self] in self?.ask($0, $1, $2, $3) }

        deck = Deck(self)
        deck.cast = { [weak self] d, e in var g = SystemRandomNumberGenerator(); self?.cast(.free(d, edge: e, &g)) }
        deck.coin = { [weak self] in self?.flipCoin() }
        deck.pick = { [weak self] in self?.canvas.go(to: $0) }
        deck.score = { [weak self] in self?.askScore($0) }
        deck.life = { [weak self] in self?.askLife($0) }

        let board = Board()
        [canvas, note, toolScroll, header, deck, tray].forEach { board.addSubview($0) }
        board.arrange = { [weak self] b in
            guard let self else { return }
            let top: CGFloat = 60, side: CGFloat = self.noteOpen ? 300 : 0, left: CGFloat = self.stylesOpen ? Toolbox.width : 0
            let hide = self.conducting
            self.canvas.isHidden = hide; self.header.isHidden = hide
            self.toolScroll.isHidden = hide || !self.stylesOpen
            let low: CGFloat = self.deckOpen && !hide ? Deck.height : 0, floor = b.height - low
            self.deck.isHidden = low == 0
            self.deck.frame = NSRect(x: 0, y: floor, width: b.width, height: Deck.height)
            self.toolScroll.frame = NSRect(x: 0, y: top, width: Toolbox.width, height: floor - top)
            self.header.frame = NSRect(x: 0, y: 0, width: b.width, height: top)
            self.canvas.frame = NSRect(x: left, y: top, width: b.width - side - left, height: floor - top)
            if let c = self.conductor, c.superview != nil { c.frame = b }
            self.tray.setFrameOrigin(hide ? NSPoint(x: b.width - Tray.size.width - 16, y: b.height - Tray.size.height - 120) : NSPoint(x: left + 16, y: floor - Tray.size.height - 16))
            self.note.isHidden = hide || !self.noteOpen
            self.note.frame = NSRect(x: b.width - side, y: top, width: 300, height: floor - top)
        }
        w.contentView = board
        canvas.night = night
        canvas.home = { [weak self] in self?.home }
        canvas.lost = { [weak self] in self?.findSound($0) }
        canvas.openCard = { [weak self] in self?.showCard($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(canonRead), name: Vault.ready, object: nil)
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

    private var ideas = 0, dones = 0, linked = 0, off = 0
    @objc private func canonRead() { refresh() }
    private func refresh() {
        let i = editor.current, root = i.id == editor.map.root.id
        remember(i.id)
        ideas = 0; dones = 0; linked = 0; off = 0
        editor.map.root.walk { ideas += 1; if $0.done { dones += 1 }; if let s = Vault.state($0) { linked += 1; if s.off { off += 1 } } }
        patchKey.lit = canvas.patching; freeKey.lit = canvas.loose
        if veilKey.isHidden == extras { [veilKey, deckKey, patchKey, airKey].forEach { $0.isHidden = !extras }; header.needsLayout = true }
        lampKey.lit = i.lamp; veilKey.lit = editor.map.isVeiled(i.id); veilKey.isEnabled = !root; doneKey.lit = i.done; foldKey.lit = i.folded
        foldKey.isEnabled = !root && !i.children.isEmpty
        sidesKey.lit = editor.map.twoSided; noteKey.lit = noteOpen; nightKey.lit = canvas.night
        styleKey.lit = stylesOpen
        showDeck()
        note.refresh()
        if stylesOpen { toolbox.rebuild() }
        showNumbers()
        if !header.search.stringValue.isEmpty { findHits() }
    }
    private func showNumbers() {
        let n = editor.chosen.count
        header.screen.cells = [n > 1 ? ("CHOISIES", "\(n)") : ("IDÉES", "\(ideas)"), ("FAITES", "\(dones)"), ("ZOOM", "\(Int((canvas.scale * 100).rounded()))%")]
            + (linked == 0 ? [] : [("CANON", Vault.library == nil ? "—" : off == 0 ? "OK" : "≠ \(off)")])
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
        if !stylesOpen { toolbox.stopPicking(); toolbox.whole = false }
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
    // MARK: pose libre

    @objc func toggleLoose() { settle(); canvas.loose.toggle(); refresh(); window?.makeFirstResponder(canvas) }
    /// Les idées choisies reprennent leur place dans la file.
    @objc func putBack() {
        let ids = Set(editor.chosen)
        editor.perform("Remettre en place") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.spot = nil } } }
    }
    @objc func putAllBack() {
        editor.perform("Tout remettre en place") { m in m.root.mutateAll { i, _ in i.spot = nil } }
        canvas.fit()
    }
    @objc func toggleExtras() {
        extras.toggle()
        for d in NSDocumentController.shared.documents { (d.windowControllers.first as? MapWindow)?.refresh() }
    }

    // MARK: canon

    /// Le dossier des fiches, demandé la première fois.
    private func withLibrary(_ go: @escaping (Library) -> Void) {
        settle()
        if let l = Vault.library, !l.cards.isEmpty { go(l); return }
        chooseVault { if let l = Vault.library { go(l) } }
    }
    @objc func pickVault() { chooseVault {} }
    private func chooseVault(_ then: @escaping () -> Void) {
        guard let window else { return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false
        p.directoryURL = Vault.root ?? FileManager.default.homeDirectoryForCurrentUser
        p.message = "Choisis le dossier de tes fiches (Markdown). Ramure les lit, sans jamais les modifier."
        p.prompt = "Choisir"
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let u = p.url else { return }
            Vault.root = u
            Vault.reload {
                if Vault.library?.cards.isEmpty != false { self?.tell("Aucune fiche ici", "Ce dossier ne contient pas de fichier Markdown lisible.") } else { then() }
            }
        }
    }
    @objc func rereadCanon() { Vault.reload() }

    private func tell(_ t: String, _ s: String) {
        guard let window else { return }
        let a = NSAlert()
        a.messageText = t; a.informativeText = s
        a.beginSheetModal(for: window)
    }

    @objc func linkCanon() {
        let id = editor.selection
        withLibrary { [weak self] l in
            // Laisse le panneau précédent se refermer.
            DispatchQueue.main.async {
                guard let self, let window = self.window, let i = self.editor.map.root.find(id) else { return }
                let a = NSAlert(), box = CardPicker(l, i.canon.flatMap { l.card($0)?.name } ?? i.text.components(separatedBy: .newlines)[0])
                a.messageText = "Lier au canon"
                a.informativeText = "La fiche dont parle « \(i.text.prefix(60)) »."
                a.accessoryView = box
                a.addButton(withTitle: "Lier"); a.addButton(withTitle: "Annuler")
                a.window.initialFirstResponder = box.field
                a.beginSheetModal(for: window) { r in
                    guard r == .alertFirstButtonReturn, let c = box.chosen else { return }
                    self.editor.perform("Lier au canon") { $0.root.mutate(id) { $0.canon = c.link } }
                }
            }
        }
    }

    /// Lie d'un coup les idées de la branche dont le texte est exactement le nom ou l'alias d'une seule fiche.
    @objc func matchCanon() {
        let top = editor.selection
        withLibrary { [weak self] l in
            guard let self else { return }
            var n = 0
            self.editor.perform("Reconnaître le canon") { m in
                m.root.mutate(top) { b in b.mutateAll { i, _ in if i.canon == nil, let c = l.named(i.text) { i.canon = c.link; n += 1 } } }
            }
            DispatchQueue.main.async {
                self.tell(n == 0 ? "Aucune idée reconnue" : "\(n) idée\(n > 1 ? "s liées" : " liée") au canon",
                          "Seules les idées qui portent exactement le nom d'une fiche, ou l'un de ses alias, sont liées.")
            }
        }
    }

    @objc func unlinkCanon() {
        let ids = Set(editor.chosen)
        editor.perform("Délier du canon") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.canon = nil } } }
    }
    @objc func showCanon() { showCard(editor.selection) }

    /// Ce que dit la fiche, et ce qui diverge.
    private func showCard(_ id: UUID) {
        settle()
        guard let window, let i = editor.map.root.find(id), let l = i.canon else { return }
        guard let lib = Vault.library, let s = lib.state(i) else { withLibrary { [weak self] _ in DispatchQueue.main.async { self?.showCard(id) } }; return }
        let a = NSAlert(), out = NSMutableAttributedString(), card = lib.card(l)
        func put(_ t: String, _ c: NSColor = .labelColor, bold: Bool = false) { out.append(NSAttributedString(string: t + "\n", attributes: [.font: Theme.mono(11, bold: bold), .foregroundColor: c])) }
        if let c = card { put([c.kind, c.status, c.path].filter { !$0.isEmpty }.joined(separator: "  ·  "), .secondaryLabelColor); if !c.definition.isEmpty { put(c.definition) }; put("") }
        a.messageText = card?.name ?? "Fiche introuvable"
        switch s {
        case .ok: a.informativeText = "Conforme : la fiche n'a pas bougé depuis ta dernière lecture."
        case .draft(let t): a.informativeText = "La fiche n'est pas canonique : statut « \(t) »."
        case .changed: a.informativeText = "La fiche a changé depuis ta dernière lecture."
        case .clash: a.informativeText = "Cette idée contredit la fiche. Le canon tranche."
        case .missing: a.informativeText = "Elle n'est plus dans le dossier du canon :\n\(l.path)"
        case .unknown: break
        }
        if case .clash(let k) = s { k.forEach { put("≠ " + $0, .systemRed, bold: true) }; put("") }
        let moved = card.map { $0.mark != l.mark } ?? false
        if let c = card, moved {
            if let d = Library.difference(l, c) {
                put("Ce qui a changé", bold: true)
                d.forEach { put(($0.gone ? "− " : "+ ") + $0.line, $0.gone ? .systemRed : .systemGreen) }
            } else { put("Ramure n'a pas gardé l'ancien texte : relis la fiche.") }
        }
        if out.length > 0 {
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: moved ? 280 : 110)), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 545, height: 100))
            text.isEditable = false; text.drawsBackground = false
            text.textContainerInset = NSSize(width: 6, height: 6)
            text.isVerticallyResizable = true; text.autoresizingMask = .width
            text.textStorage?.setAttributedString(out)
            scroll.documentView = text; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .bezelBorder; scroll.drawsBackground = false
            a.accessoryView = scroll
        }
        var acts: [() -> Void] = []
        func button(_ t: String, _ f: @escaping () -> Void) { a.addButton(withTitle: t); acts.append(f) }
        button("Fermer") {}
        if let c = card {
            if moved { button("J'ai relu") { [weak self] in self?.editor.perform("Relire la fiche") { $0.root.mutate(id) { $0.canon = c.link } } } }
            button("Ouvrir la fiche") { NSWorkspace.shared.open(c.url) }
        } else { button("Lier à une autre…") { [weak self] in self?.canvas.go(to: id); DispatchQueue.main.async { self?.linkCanon() } } }
        a.beginSheetModal(for: window) { r in
            let k = r.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if acts.indices.contains(k) { acts[k]() }
        }
    }

    // MARK: patch

    @objc func togglePatch() { settle(); canvas.patching.toggle(); refresh(); window?.makeFirstResponder(canvas) }
    @objc func setSignal(_ s: NSMenuItem) { canvas.signal = (s.representedObject as? String).flatMap(Signal.init) }
    /// Change la nature d'une flèche choisie ; sans signal, elle redevient une simple flèche.
    @objc func cableKind(_ s: NSMenuItem) {
        let k = (s.representedObject as? String).flatMap(Signal.init)
        changeArrow("Changer de câble") { $0.kind = k; if k == nil { $0.plug = nil; $0.socket = nil } }
    }
    @objc func addModule(_ s: NSMenuItem) {
        settle()
        let m = Patch.modules[s.tag], into = editor.selection
        var i = Idea(m.name)
        Patch.set(&i, ins: m.ins, outs: m.outs)
        editor.perform("Ajouter un module", select: i.id) { $0.insert(i, in: into) }
    }
    @objc func editJacks() {
        guard let window else { return }
        settle()
        let ids = Set(editor.chosen), now = Patch.jacks(editor.current), a = NSAlert(), box = NSStackView(frame: NSRect(x: 0, y: 0, width: 320, height: 56))
        let i = NSTextField(string: now.filter { !$0.out }.map(\.name).joined(separator: ", ")), o = NSTextField(string: now.filter(\.out).map(\.name).joined(separator: ", "))
        i.placeholderString = "Entrées : IN, CUTOFF CV"; o.placeholderString = "Sorties : OUT"
        box.orientation = .vertical; box.spacing = 8
        [i, o].forEach { box.addArrangedSubview($0); $0.widthAnchor.constraint(equalToConstant: 320).isActive = true }
        a.messageText = "Prises du module"
        a.informativeText = "Les entrées, puis les sorties, séparées par des virgules."
        a.accessoryView = box
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = i
        a.beginSheetModal(for: window) { [weak self] r in
            guard r == .alertFirstButtonReturn else { return }
            self?.editor.perform("Changer les prises") { m in m.root.mutateAll { k, _ in if ids.contains(k.id) { Patch.set(&k, ins: i.stringValue, outs: o.stringValue) } } }
        }
    }
    @objc func patchSheet() {
        guard let window else { return }
        settle()
        let s = Patch.sheet(editor.map)
        guard !s.isEmpty else { tell("Aucun câble", "En mode patch (⌥⌘C), tire un câble d'une prise à une autre."); return }
        let a = NSAlert(), scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 260)), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 505, height: 100))
        text.isEditable = false; text.font = Theme.mono(11); text.string = s
        text.textContainerInset = NSSize(width: 6, height: 6); text.isVerticallyResizable = true; text.autoresizingMask = .width
        scroll.documentView = text; scroll.hasVerticalScroller = true; scroll.borderType = .bezelBorder
        a.messageText = "Feuille de patch"
        a.informativeText = "De quoi rebrancher de zéro."
        a.accessoryView = scroll
        a.addButton(withTitle: "Fermer"); a.addButton(withTitle: "Copier")
        a.beginSheetModal(for: window) { r in
            guard r == .alertSecondButtonReturn else { return }
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        }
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
        if open { write("Dévoilé : " + ids.map(title).joined(separator: ", ")) }
    }

    @objc func rollDice() {
        settle()
        guard let i = editor.map.root.find(here) else { return }
        var g = SystemRandomNumberGenerator()
        let many = conducting || editor.chosen.count < 2 ? nil : editor.chosen.compactMap { editor.map.root.find($0) }
        guard let t = many.map({ Throw.among($0, &g) }) ?? Throw.from(i, &g) else { NSSound.beep(); tray.say("Tout est déjà sorti (⌘K remet une idée en jeu)"); return }
        cast(t)
    }

    /// Lance pour de bon : la piste, la carte, le journal, et les joueurs si les dés sont publics.
    private func cast(_ t: Throw) {
        guard !tray.rolling else { return }
        let name = t.target.flatMap { editor.map.root.find($0)?.text.components(separatedBy: .newlines).joined(separator: " ") } ?? ""
        tray.roll(t, name: name) { [weak self] in
            guard let self else { return }
            self.write(t.line(name))
            guard let id = t.target, self.editor.map.root.find(id) != nil else { return }
            if self.conducting { self.conductor?.go(to: id) } else { self.canvas.go(to: id) }
        }
        // Devant les joueurs, le nom d'une idée voilée reste caché ; seul le résultat se voit.
        if openDice { players?.roll(t, name: t.target.map(editor.map.isVeiled) == false ? name : "") }
    }

    /// Pile ou face entre deux idées choisies, ou entre les deux enfants encore en jeu ; sinon une simple pièce.
    @objc func flipCoin() {
        settle()
        var g = SystemRandomNumberGenerator()
        cast(.flip(rivals(), &g))
    }
    private func rivals() -> [Idea] {
        if !conducting, editor.chosen.count == 2 { return editor.chosen.compactMap { editor.map.root.find($0) } }
        let kids = editor.map.root.find(here)?.children.filter { !$0.done && $0.gathers.isEmpty } ?? []
        return kids.count == 2 ? kids : []
    }

    @objc func rollFormula() {
        settle()
        ask("Lancer des dés", "Un nombre de dés, leurs faces, un bonus : 2d6+3, d20, d%.", "2d6") { [weak self] s in
            guard let d = Dice.find(s) else { NSSound.beep(); return }
            var g = SystemRandomNumberGenerator()
            self?.cast(.free(d, edge: 0, &g))
        }
    }

    // MARK: écran du MJ

    private func write(_ s: String) { journal.add(s); showDeck() }
    private func title(_ id: UUID) -> String { editor.map.root.find(id)?.text.components(separatedBy: .newlines).joined(separator: " ") ?? "" }

    private func showDeck() {
        if fight != nil {
            fight!.keep { editor.map.root.find($0) != nil }
            if fight!.order.isEmpty { fight = nil }
        }
        deckKey.lit = deckOpen
        deck.openKey.lit = openDice; deck.screenKey.lit = players != nil
        deck.bigKey.lit = players?.shown == editor.selection; deck.curtainKey.lit = players?.curtain == true
        deck.curtainKey.isEnabled = players != nil
        deck.update(fight, editor.map, journal)
    }

    @objc func toggleDeck() {
        settle()
        deckOpen.toggle()
        window?.contentView?.needsLayout = true
        window?.contentView?.layoutSubtreeIfNeeded()
        refresh()
        window?.makeFirstResponder(canvas)
    }
    @objc func toggleOpenDice() { openDice.toggle(); showDeck() }
    @objc func toggleCurtain() {
        guard let p = players else { NSSound.beep(); return }
        p.curtain.toggle()
        showDeck()
    }

    /// Les idées choisies, ou les enfants de celle-ci, entrent en combat ; celles qui y sont déjà n'en bougent pas.
    @objc func enterCombat() {
        settle()
        let i = editor.current, list = editor.chosen.count > 1 ? editor.chosen.compactMap { editor.map.root.find($0) } : i.children.isEmpty ? [i] : i.children.filter { !$0.done }
        var f = fight ?? Combat(), g = SystemRandomNumberGenerator()
        let before = f.order.count
        f.enter(list, &g)
        guard f.order.count > before, f.order.count > 1 else { NSSound.beep(); tray.say("Un combat se joue au moins à deux"); return }
        fight = f
        write(before == 0 ? "Combat : " + f.order.map { "\(title($0.id)) \($0.score)" }.joined(separator: ", ") : "\(f.order.count - before) de plus au combat")
    }
    @objc func nextTurn() {
        guard var f = fight else { NSSound.beep(); return }
        let r = f.round
        guard f.next(up: { id in editor.map.root.find(id).map { !Combat.isDown($0) } ?? false }) else { NSSound.beep(); tray.say("Plus personne n'est debout"); return }
        fight = f
        if f.round != r { write("Tour \(f.round)") } else { showDeck() }
        if let id = f.now { canvas.go(to: id) }
    }
    @objc func endCombat() {
        guard let f = fight else { return }
        fight = nil
        write("Fin du combat, tour \(f.round)")
    }
    private func askScore(_ id: UUID) {
        settle()
        ask("Initiative de « \(title(id)) »", "Le résultat annoncé à la table.", fight?.order.first { $0.id == id }.map { "\($0.score)" } ?? "") { [weak self] s in
            guard let n = Int(s) else { NSSound.beep(); return }
            self?.fight?.set(id, n); self?.showDeck()
        }
    }
    private func askLife(_ id: UUID) {
        settle()
        guard let i = editor.map.root.find(id), let k = Combat.life(i) else { return }
        ask("\(i.attributes[k].name) de « \(title(id)) » : \(i.attributes[k].value)", "-5 en retire cinq, +3 en rend trois, 8 fixe à huit.", "-") { [weak self] s in
            guard let self, let v = Gauge(i.attributes[k].value)?.told(s) else { NSSound.beep(); return }
            self.editor.perform("Jauge") { $0.root.mutate(id) { if $0.attributes.indices.contains(k) { $0.attributes[k].value = v } } }
            self.write("\(self.title(id)) : \(i.attributes[k].name) \(v)")
        }
    }

    /// Le journal devient la note d'une idée voilée, sous le centre.
    @objc func keepJournal() {
        settle()
        guard !journal.lines.isEmpty else { NSSound.beep(); return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "d MMMM, HH:mm"
        var i = Idea("Journal du " + f.string(from: Date()))
        i.note = journal.text; i.secret = true
        journal.clear()
        editor.perform("Ranger le journal") { $0.insert(i, in: $0.root.id) }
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
        p.closed = { [weak self] in self?.players = nil; self?.showDeck() }
        p.update(editor.map, night: canvas.night)
        // Sans prendre le clavier au MJ.
        p.window.orderFront(nil)
        showDeck()
        return p
    }

    @objc func showBig() {
        settle()
        let id = here
        if let p = players, p.shown == id, !p.curtain { p.show(nil); showDeck(); return }
        guard editor.map.isVeiled(id) else { present(id); return }
        guard let window else { return }
        let a = NSAlert()
        a.messageText = "Cette idée est voilée"
        a.informativeText = "Pour la montrer aux joueurs, il faut la dévoiler, avec sa branche et les idées qui y mènent."
        a.addButton(withTitle: "Dévoiler et montrer"); a.addButton(withTitle: "Annuler")
        a.beginSheetModal(for: window) { [weak self] r in
            guard r == .alertFirstButtonReturn, let self else { return }
            self.editor.perform("Dévoiler") { $0.unveil(id) }
            self.present(id)
        }
    }
    private func present(_ id: UUID) {
        let p = openPlayers()
        p.curtain = false
        p.show(id)
        write("Montré : " + title(id))
    }

    @objc func addGauge() {
        settle()
        let ids = Set(editor.chosen)
        ask("Ajouter une jauge", "Un nom et deux nombres. Un clic à droite de la jauge monte d'un cran, à gauche descend. Une étoile devant le nom (*PV) la cache aux joueurs.", "PV : 10/10") { [weak self] s in
            guard let t = NotePanel.attributes(s).first, Gauge(t.value) != nil else { NSSound.beep(); return }
            self?.editor.perform("Ajouter une jauge") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.attributes.append(t) } } }
        }
    }

    /// La carte racontée en plein écran ; si une branche est isolée, elle seule.
    @objc func tellStory() {
        guard teller == nil, let screen = window?.screen ?? NSScreen.main else { return }
        settle()
        // Une branche voilée ne se raconte pas : on prend alors toute la carte.
        let map = canvas.focus.map { editor.map.isVeiled($0) } == true ? editor.map : canvas.shownMap()
        let t = Teller(Story(map, night: canvas.night), on: screen)
        t.closed = { [weak self] in
            self?.teller = nil
            guard let self, NSApp.isActive else { return }
            if NSApp.keyWindow == nil { self.window?.makeKeyAndOrderFront(nil) }
        }
        teller = t
        t.open()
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
            switch k { case "d": self?.rollDice(); case "p": self?.flipCoin(); case "n": self?.toggleCurtain(); case "v": self?.toggleVeil(); default: self?.showBig() }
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
        editor.perform("Trier") { $0.root.mutate(id) { $0.sortChildren() } }
    }
    @objc func summarize() { settle(); canvas.summarize() }
    /// Le résumé redevient une idée comme les autres, à la suite.
    @objc func dropBrace() {
        let ids = Set(editor.chosen)
        editor.perform("Défaire l'accolade") { m in m.root.mutateAll { i, _ in if ids.contains(i.id) { i.gathers = [] } } }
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
                    if t.canon == nil { t.canon = i.canon }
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
        m.images = c.images; m.arrows = c.arrows; m.styles = c.styles; m.levels = editor.map.levels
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
    @objc func moveUp2() { let ids = editor.map.grouped(topIDs); editor.perform("Monter") { m in for id in ids { guard m.shift(id, by: -1) else { break } } } }
    @objc func moveDown2() { let ids = editor.map.grouped(topIDs); editor.perform("Descendre") { m in for id in ids.reversed() { guard m.shift(id, by: 1) else { break } } } }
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

    private var teller: Teller?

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
        case #selector(rollDice), #selector(flipCoin), #selector(rollFormula): return true
        case #selector(toggleOpenDice): m.state = openDice ? .on : .off; return true
        case #selector(toggleCurtain): m.state = players?.curtain == true ? .on : .off; return players != nil
        default: break
        }
        if conducting { m.state = m.action == #selector(toggleConductor) ? .on : .off; return m.action == #selector(toggleConductor) }
        switch m.action {
        case #selector(toggleConductor): m.state = .off
        case #selector(toggleLoose): m.state = canvas.loose ? .on : .off
        case #selector(toggleExtras): m.state = extras ? .on : .off
        case #selector(putBack): return editor.chosen.contains { editor.map.root.find($0)?.spot != nil }
        case #selector(putAllBack): var any = false; editor.map.root.walk { if $0.spot != nil { any = true } }; return any
        case #selector(toggleDeck): m.state = deckOpen ? .on : .off
        case #selector(nextTurn), #selector(endCombat): return fight != nil
        case #selector(keepJournal): return !journal.lines.isEmpty
        case #selector(togglePatch): m.state = canvas.patching ? .on : .off
        case #selector(setSignal(_:)): m.state = canvas.signal?.rawValue == m.representedObject as? String ? .on : .off
        case #selector(cableKind(_:)): m.state = editor.map.arrows.first { $0.id == canvas.arrow }?.kind?.rawValue == m.representedObject as? String ? .on : .off
        case #selector(showCanon), #selector(unlinkCanon): return i.canon != nil
        case #selector(rereadCanon): return Vault.root != nil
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
        case #selector(reverseArrow): return editor.map.arrows.first { $0.id == canvas.arrow }?.kind == nil
        case #selector(bothArrow) where editor.map.arrows.first { $0.id == canvas.arrow }?.kind != nil: m.state = .off; return false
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
        case #selector(summarize): return !root
        case #selector(dropBrace): return editor.chosen.contains { editor.map.root.find($0)?.gathers.isEmpty == false }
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
                case "canon": ok = i.canon != nil
                case "divergence": ok = Vault.state(i)?.off == true
                case "module": ok = !Patch.jacks(i).isEmpty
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

    // MARK: modèle

    @objc func saveModel() {
        settle()
        let map = editor.map, first = Models.clean(map.root.text) ?? ""
        ask("Enregistrer comme modèle", "Il apparaîtra dans Fichier → Nouvelle carte d'après un modèle… Cette carte-ci n'en dépend pas.", first) { [weak self] s in
            guard let self, let name = Models.clean(s) else { NSSound.beep(); return }
            let write = { do { try Models.save(map, as: name) } catch { NSAlert(error: error).runModal() } }
            guard FileManager.default.fileExists(atPath: Models.url(name).path), let w = self.window else { write(); return }
            let a = NSAlert()
            a.messageText = "Remplacer le modèle « \(name) » ?"
            a.informativeText = "L'ancien sera perdu."
            a.addButton(withTitle: "Remplacer"); a.addButton(withTitle: "Annuler")
            DispatchQueue.main.async { a.beginSheetModal(for: w) { if $0 == .alertFirstButtonReturn { write() } } }
        }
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
            let map = safe.state == .on ? self.editor.map.forPlayers : self.editor.map, night = self.canvas.night
            if ext == "gif" {
                // Le panneau d'enregistrement doit être parti avant qu'une autre feuille n'arrive.
                p.orderOut(nil)
                guard let g = Grow(map, night: night) else { NSAlert(error: CocoaError(.fileWriteUnknown)).beginSheetModal(for: window); return }
                GrowSheet.run(g, over: window) { d in
                    do { try d?.write(to: url, options: .atomic) } catch { NSAlert(error: error).beginSheetModal(for: window) }
                }
                return
            }
            do { try Self.write(map, ext: ext, night: night, to: url) } catch { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }

    static func write(_ map: MindMap, ext: String, night: Bool, to url: URL) throws {
        let d: Data?
        switch ext {
        case "pdf": d = Renderer.forExport(map, night: night).pdf()
        case "png": d = Renderer.forExport(map, night: night).png()
        case "gif": d = Grow.data(map, night: night)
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
