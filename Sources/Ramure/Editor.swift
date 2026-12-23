import AppKit

/// L'état d'un document ouvert : la carte, l'idée choisie, et de quoi annuler.
final class Editor {
    private(set) var map = MindMap(root: Idea("Idée centrale"))
    private(set) var selection: UUID
    weak var undo: UndoManager?
    /// Prévient le document qu'une saisie en cours le modifie, ou qu'elle est abandonnée.
    var touched: (NSDocument.ChangeType) -> Void = { _ in }
    var changed: () -> Void = {}
    var selected: () -> Void = {}
    /// Range la saisie en cours (texte ou note) avant toute autre action.
    var finishTyping: () -> Void = {}

    private var base: (map: MindMap, selection: UUID)?
    private var marked = false

    init() { selection = map.root.id }

    var current: Idea { map.root.find(selection) ?? map.root }
    var isTyping: Bool { base != nil }

    func load(_ m: MindMap) {
        base = nil; marked = false
        map = m
        selection = m.root.id
        changed()
    }

    func select(_ id: UUID) {
        guard id != selection else { return }
        finishTyping()
        guard map.root.find(id) != nil else { return }
        selection = id
        selected()
    }

    /// Une modification = une étape annulable.
    func perform(_ name: String, select: UUID? = nil, _ body: (inout MindMap) -> Void) {
        finishTyping()
        var next = map
        body(&next)
        guard next != map else { return }
        swap(next, select ?? selection, name)
    }

    private func swap(_ next: MindMap, _ sel: UUID, _ name: String) {
        let old = map, oldSel = selection
        undo?.registerUndo(withTarget: self) { $0.finishTyping(); $0.swap(old, oldSel, name) }
        undo?.setActionName(name)
        map = next
        selection = visible(sel)
        changed()
    }

    /// Si l'idée est cachée ou partie, la première encore visible au-dessus.
    private func visible(_ id: UUID) -> UUID {
        guard let path = map.root.path(to: id) else { return map.root.id }
        return path.dropLast().first { map.root.find($0)?.folded == true } ?? id
    }

    // MARK: saisie : beaucoup de frappes, une seule étape annulable

    func beginTyping() { if base == nil { base = (map, selection); marked = false } }

    func type(select: UUID? = nil, _ body: (inout MindMap) -> Void) {
        beginTyping()
        body(&map)
        if let select { selection = select }
        if !marked { marked = true; touched(.changeDone) }
        changed()
    }

    func endTyping(_ name: String, keep: Bool = true) {
        guard let b = base else { return }
        base = nil
        if marked { touched(.changeUndone) }
        let typed = map, sel = selection
        (map, selection) = b
        if keep, typed != b.map { swap(typed, sel, name) } else { changed() }
    }
}
