import AppKit

/// L'état d'un document ouvert : la carte, l'idée choisie, et de quoi annuler.
final class Editor {
    private(set) var map = MindMap(root: Idea("Idée centrale"))
    private(set) var selection: UUID
    /// Les autres idées choisies avec elle, dans l'ordre des clics.
    private(set) var others: [UUID] = []
    var chosen: [UUID] { others.filter { $0 != selection && map.root.find($0) != nil } + [selection] }
    weak var undo: UndoManager?
    /// Prévient le document qu'une saisie en cours le modifie, ou qu'elle est abandonnée.
    var touched: (NSDocument.ChangeType) -> Void = { _ in }
    var changed: () -> Void = {}
    var selected: () -> Void = {}
    /// Range la saisie en cours (texte ou note) avant toute autre action.
    var finishTyping: () -> Void = {}

    private var base: (map: MindMap, selection: UUID, others: [UUID])?
    private var marked = false

    init() { selection = map.root.id }

    var current: Idea { map.root.find(selection) ?? map.root }
    var isTyping: Bool { base != nil }

    func load(_ m: MindMap) {
        base = nil; marked = false
        map = m
        selection = m.root.id
        others = []
        changed()
    }

    func select(_ id: UUID) {
        guard id != selection || !others.isEmpty else { return }
        finishTyping()
        guard map.root.find(id) != nil else { return }
        selection = id
        others = []
        selected()
    }

    /// Ajoute une idée au choix, ou l'en retire.
    func toggle(_ id: UUID) {
        finishTyping()
        var c = chosen
        if let k = c.firstIndex(of: id) { guard c.count > 1 else { return }; c.remove(at: k) } else { c.append(id) }
        choose(c)
    }

    func choose(_ ids: [UUID]) {
        guard let last = ids.last else { return }
        finishTyping()
        selection = last
        others = Array(ids.dropLast())
        selected()
    }

    /// Une modification = une étape annulable.
    func perform(_ name: String, select: UUID? = nil, _ body: (inout MindMap) -> Void) {
        finishTyping()
        var next = map
        body(&next)
        next.prune()
        guard next != map else { return }
        swap(next, select ?? selection, select == nil ? others : [], name)
    }

    private func swap(_ next: MindMap, _ sel: UUID, _ also: [UUID], _ name: String) {
        let old = map, oldSel = selection, oldAlso = others
        undo?.registerUndo(withTarget: self) { $0.finishTyping(); $0.swap(old, oldSel, oldAlso, name) }
        undo?.setActionName(name)
        map = next
        selection = visible(sel)
        others = also.filter { map.root.find($0) != nil && visible($0) == $0 }
        changed()
    }

    /// Si l'idée est cachée ou partie, la première encore visible au-dessus.
    private func visible(_ id: UUID) -> UUID {
        guard let path = map.root.path(to: id) else { return map.root.id }
        return path.dropLast().first { map.root.find($0)?.folded == true } ?? id
    }

    // MARK: saisie : beaucoup de frappes, une seule étape annulable

    func beginTyping() { if base == nil { base = (map, selection, others); marked = false } }

    func type(select: UUID? = nil, _ body: (inout MindMap) -> Void) {
        beginTyping()
        body(&map)
        if let select { selection = select; others = [] }
        if !marked { marked = true; touched(.changeDone) }
        changed()
    }

    func endTyping(_ name: String, keep: Bool = true) {
        guard let b = base else { return }
        base = nil
        if marked { touched(.changeUndone) }
        let typed = map, sel = selection, also = others
        (map, selection, others) = b
        if keep, typed != b.map { swap(typed, sel, also, name) } else { changed() }
    }
}
