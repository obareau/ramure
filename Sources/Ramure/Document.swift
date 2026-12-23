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
        return try e.encode(editor.map)
    }

    override func read(from data: Data, ofType: String) throws {
        do { editor.load(try JSONDecoder().decode(MindMap.self, from: data)) }
        catch { throw Formats.Failure.unreadable("ce n'est pas une carte Ramure valide") }
    }

    // Une phrase en cours d'écriture fait partie de la carte : on la range avant d'enregistrer ou de fermer.
    override func save(_ sender: Any?) { controller?.settle(); super.save(sender) }
    override func saveAs(_ sender: Any?) { controller?.settle(); super.saveAs(sender) }
    override func canClose(withDelegate d: Any, shouldClose s: Selector?, contextInfo c: UnsafeMutableRawPointer?) {
        controller?.settle()
        super.canClose(withDelegate: d, shouldClose: s, contextInfo: c)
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
            let got = try Formats.read(try Data(contentsOf: url), ext: url.pathExtension, name: url.deletingPathExtension().lastPathComponent)
            let doc = try add(MindMap(root: got.root), changed: true)
            noteNewRecentDocumentURL(url)
            done(doc, false, nil)
            if got.ignored > 0, let w = doc.windowControllers.first?.window {
                let a = NSAlert()
                a.messageText = "Carte importée, sauf \(got.ignored) élément\(got.ignored > 1 ? "s" : "")"
                a.informativeText = "Ramure ne sait pas encore reprendre les flèches entre idées ni les images. Le fichier d'origine n'est pas modifié."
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
    private var childKey, sisterKey, lampKey, doneKey, foldKey, sidesKey, noteKey, nightKey, fitKey: KeyCap!

    private final class Board: NSView {
        var arrange: (NSRect) -> Void = { _ in }
        override var isFlipped: Bool { true }
        override func layout() { super.layout(); arrange(bounds) }
    }

    private var noteOpen: Bool {
        get { UserDefaults.standard.bool(forKey: "note") }
        set { UserDefaults.standard.set(newValue, forKey: "note") }
    }
    private var night: Bool {
        get { UserDefaults.standard.bool(forKey: "nuit") }
        set { UserDefaults.standard.set(newValue, forKey: "nuit") }
    }

    init(editor: Editor) {
        self.editor = editor
        canvas = Canvas(editor: editor)
        note = NotePanel(editor: editor)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init(window: w)
        w.minSize = NSSize(width: 900, height: 520)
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
        foldKey = KeyCap("rectangle.compress.vertical", "REPLIER", "Replier ou déplier la branche (Espace)", self, #selector(toggleFold))
        sidesKey = KeyCap("arrow.left.and.right", "2 CÔTÉS", "Branches des deux côtés, ou toutes à droite", self, #selector(toggleSides))
        fitKey = KeyCap("viewfinder", "CADRER", "Voir toute la carte (⌘0)", self, #selector(fitMap))
        noteKey = KeyCap("note.text", "NOTE", "Ouvrir la fiche : note et lien (⌘I)", self, #selector(toggleNote))
        nightKey = KeyCap("moon.fill", "NUIT", "Papier noir ou ivoire", self, #selector(toggleNight))
        header = Header(groups: [[childKey, sisterKey], [lampKey, doneKey, foldKey], [sidesKey, fitKey], [noteKey, nightKey]])
        header.search.delegate = self

        let board = Board()
        [canvas, note, header].forEach { board.addSubview($0) }
        board.arrange = { [weak self] b in
            guard let self else { return }
            let top: CGFloat = 60, side: CGFloat = self.noteOpen ? 300 : 0
            self.header.frame = NSRect(x: 0, y: 0, width: b.width, height: top)
            self.canvas.frame = NSRect(x: 0, y: top, width: b.width - side, height: b.height - top)
            self.note.isHidden = !self.noteOpen
            self.note.frame = NSRect(x: b.width - side, y: top, width: 300, height: b.height - top)
        }
        w.contentView = board
        canvas.night = night
        canvas.zoomed = { [weak self] in self?.showNumbers() }
        canvas.writing = { [weak self] in self?.clearSearch() }
        canvas.contextMenu = { MainMenu.idea() }
        editor.changed = { [weak self] in self?.canvas.reload(); self?.canvas.selectionChanged(); self?.refresh() }
        editor.selected = { [weak self] in self?.canvas.selectionChanged(); self?.refresh() }
        editor.finishTyping = { [weak self] in self?.canvas.commit(); self?.note.commit() }
        canvas.reload()
        refresh()
        w.initialFirstResponder = canvas
        w.makeFirstResponder(canvas)
    }
    required init?(coder: NSCoder) { fatalError() }

    func settle() { if noteOpen { note.commitLink() }; editor.finishTyping() }
    func windowDidResignKey(_ n: Notification) { editor.finishTyping() }

    private var ideas = 0, dones = 0
    private func refresh() {
        let i = editor.current, root = i.id == editor.map.root.id
        ideas = 0; dones = 0
        editor.map.root.walk { ideas += 1; if $0.done { dones += 1 } }
        lampKey.lit = i.lamp; doneKey.lit = i.done; foldKey.lit = i.folded
        foldKey.isEnabled = !root && !i.children.isEmpty
        sidesKey.lit = editor.map.twoSided; noteKey.lit = noteOpen; nightKey.lit = canvas.night
        note.refresh()
        showNumbers()
        if !header.search.stringValue.isEmpty { findHits() }
    }
    private func showNumbers() {
        header.screen.cells = [("IDÉES", "\(ideas)"), ("FAITES", "\(dones)"), ("ZOOM", "\(Int((canvas.scale * 100).rounded()))%")]
    }

    // MARK: actions

    @objc func addChild() { canvas.addChild() }
    @objc func addSister() { canvas.addSibling(after: true) }
    @objc func editIdea() { canvas.edit() }
    @objc func toggleLamp() { let id = editor.selection; editor.perform("Voyant") { $0.root.mutate(id) { $0.lamp.toggle() } } }
    @objc func toggleDone() { let id = editor.selection; editor.perform("Fait") { $0.root.mutate(id) { $0.done.toggle() } } }
    @objc func toggleFold() { canvas.toggleFold(editor.selection) }
    @objc func toggleSides() { editor.perform("Disposition") { $0.twoSided.toggle() }; canvas.fit() }
    @objc func fitMap() { canvas.fit() }
    @objc func zoomIn() { canvas.zoom(by: 1.25, animated: true) }
    @objc func zoomOut() { canvas.zoom(by: 0.8, animated: true) }
    @objc func toggleNight() { night.toggle(); canvas.night = night; refresh() }
    @objc func toggleNote() {
        settle()
        noteOpen.toggle()
        window?.contentView?.needsLayout = true
        window?.contentView?.layoutSubtreeIfNeeded()
        refresh()
        if noteOpen { note.focus() } else { window?.makeFirstResponder(canvas) }
    }
    @objc func openLink() { Canvas.open(editor.current.link) }
    @objc func moveUp2() { let id = editor.selection; editor.perform("Monter") { $0.shift(id, by: -1) } }
    @objc func moveDown2() { let id = editor.selection; editor.perform("Descendre") { $0.shift(id, by: 1) } }
    @objc func moveLeft2() { step(toward: -1) }
    @objc func moveRight2() { step(toward: 1) }
    private func step(toward x: CGFloat) {
        let id = editor.selection
        guard let n = canvas.layout[id], n.depth > 0 else { return }
        editor.perform("Déplacer la branche") { if n.side == x { $0.demote(id) } else { $0.promote(id) } }
    }
    @objc func duplicateIdea() {
        let i = editor.current.fresh(), id = editor.selection
        guard let p = editor.map.parent(of: id), let k = p.children.firstIndex(where: { $0.id == id }) else { return }
        editor.perform("Dupliquer la branche", select: i.id) { $0.insert(i, in: p.id, at: k + 1, side: p.children[k].side) }
    }
    /// 1 à 4 niveaux visibles, 0 = tout.
    @objc func showLevels(_ s: NSMenuItem) {
        editor.perform("Niveaux visibles") { $0.unfold(levels: s.tag == 0 ? 10000 : s.tag) }
        canvas.fit()
    }

    func validateMenuItem(_ m: NSMenuItem) -> Bool {
        let i = editor.current, root = i.id == editor.map.root.id
        switch m.action {
        case #selector(toggleLamp): m.state = i.lamp ? .on : .off
        case #selector(toggleDone): m.state = i.done ? .on : .off
        case #selector(toggleNight): m.state = canvas.night ? .on : .off
        case #selector(toggleNote): m.state = noteOpen ? .on : .off
        case #selector(toggleSides): m.state = editor.map.twoSided ? .on : .off
        case #selector(toggleFold): m.title = i.folded ? "Déplier la branche" : "Replier la branche"; return !root && !i.children.isEmpty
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

    private func findHits() {
        let q = header.search.stringValue.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { found = []; asked = ""; canvas.hits = nil; return }
        found = []
        editor.map.root.walk {
            if ($0.text + "\n" + $0.note + "\n" + $0.link).range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil { found.append($0.id) }
        }
        if q != asked { asked = q; at = -1 }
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
        if canvas.layout[id] == nil { editor.perform("Déplier", select: id) { $0.reveal(id) } } else { editor.select(id) }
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
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let url = p.url, let self else { return }
            do { try Self.write(self.editor.map, ext: ext, night: self.canvas.night, to: url) } catch { NSAlert(error: error).beginSheetModal(for: window) }
        }
    }

    static func write(_ map: MindMap, ext: String, night: Bool, to url: URL) throws {
        let d: Data?
        switch ext {
        case "pdf": d = Renderer.forExport(map, night: night).pdf()
        case "png": d = Renderer.forExport(map, night: night).png()
        case "md": d = Data(Formats.markdown(map.root).utf8)
        case "opml": d = Data(Formats.opml(map.root).utf8)
        case "mm": d = Data(Formats.freeplane(map).utf8)
        default: d = try JSONEncoder().encode(map)
        }
        guard let d else { throw CocoaError(.fileWriteUnknown) }
        try d.write(to: url, options: .atomic)
    }
}
