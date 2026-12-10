import Foundation

/// Un passo annullabile.
protocol HistoryAction: AnyObject {
    func undo()
    func redo()
}

/// Annulla / ripeti (porting di History.java).
final class History {
    private var undoList: [HistoryAction] = [], redoList: [HistoryAction] = []
    private static let max = 300

    func push(_ a: HistoryAction) {
        undoList.append(a)
        if undoList.count > History.max { undoList.removeFirst() }
        redoList.removeAll()
    }

    var canUndo: Bool { !undoList.isEmpty }
    var canRedo: Bool { !redoList.isEmpty }

    func clear() { undoList.removeAll(); redoList.removeAll() }

    @discardableResult func undo() -> Bool {
        guard let a = undoList.popLast() else { return false }
        a.undo()
        redoList.append(a)
        return true
    }

    @discardableResult func redo() -> Bool {
        guard let a = redoList.popLast() else { return false }
        a.redo()
        undoList.append(a)
        return true
    }

    /// Tutti gli elementi (anche le copie salvate) che la cronologia tiene per una pagina, ognuno una volta sola.
    func collectItems(_ p: Page) -> [Item] {
        var seen = Set<ObjectIdentifier>(), out: [Item] = []
        func add(_ list: [Item]) {
            for it in list where seen.insert(ObjectIdentifier(it)).inserted { out.append(it) }
        }
        func collect(_ a: HistoryAction) {
            if let pi = a as? PageItems, pi.page === p { add(pi.before); add(pi.after) }
            else if let m = a as? Modify, m.page === p { add(m.items); add(m.before); add(m.after) }
            else if let g = a as? Group { g.list.forEach(collect) }
        }
        undoList.forEach(collect)
        redoList.forEach(collect)
        return out
    }

    /// Sostituisce la lista degli elementi di una pagina.
    final class PageItems: HistoryAction {
        let page: Page
        let before: [Item], after: [Item]
        init(_ p: Page, before: [Item], after: [Item]) { page = p; self.before = before; self.after = after }
        func undo() { page.items = before; page.touch() }
        func redo() { page.items = after; page.touch() }
    }

    /// Modifica sul posto (sposta, ridimensiona, colore, testo).
    final class Modify: HistoryAction {
        let page: Page
        let items: [Item], before: [Item], after: [Item]
        init(_ p: Page, items: [Item], before: [Item], after: [Item]) {
            page = p; self.items = items; self.before = before; self.after = after
        }
        func undo() { for i in items.indices { items[i].restore(from: before[i]) }; page.touch() }
        func redo() { for i in items.indices { items[i].restore(from: after[i]) }; page.touch() }
    }

    /// Aggiunta / rimozione / spostamento di pagine.
    final class Pages: HistoryAction {
        let note: Note
        let before: [Page], after: [Page]
        let onChange: () -> Void
        init(_ note: Note, before: [Page], after: [Page], onChange: @escaping () -> Void) {
            self.note = note; self.before = before; self.after = after; self.onChange = onChange
        }
        func undo() { note.pages = before; note.pageCount = before.count; onChange() }
        func redo() { note.pages = after; note.pageCount = after.count; onChange() }
    }

    final class Group: HistoryAction {
        private(set) var list: [HistoryAction] = []
        func add(_ a: HistoryAction) { list.append(a) }
        var isEmpty: Bool { list.isEmpty }
        func undo() { for a in list.reversed() { a.undo() } }
        func redo() { for a in list { a.redo() } }
    }
}
