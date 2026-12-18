import Foundation

struct ExplorerNavigation {
    struct Row: Identifiable {
        let item: DiskItem
        let depth: Int
        var expanded = false
        var inheritsDeletion = false
        var id: DiskItem.ID { item.id }
        var expandable: Bool { item.children?.isEmpty == false }
    }

    enum SortColumn { case bytes, files }

    // Keep only explicit marks and their ancestry, even when a branch is collapsed.
    private struct Mark {
        let bytes: Int64
        let ancestors: [DiskItem.ID]
    }

    private var marks: [DiskItem.ID: Mark] = [:]
    var hasMarks: Bool { !marks.isEmpty }
    var simulatedBytes: Int64 {
        marks.values.reduce(0) { total, mark in
            mark.ancestors.contains { marks[$0] != nil } ? total : total + mark.bytes
        }
    }

    func isMarked(_ row: Row) -> Bool {
        row.inheritsDeletion || marks[row.id] != nil
    }

    enum DeletionAction { case mark, unmark, inherited }

    func deletionAction(for ids: Set<DiskItem.ID>) -> DeletionAction {
        var action = DeletionAction.inherited
        for row in rows where ids.contains(row.id) && !row.inheritsDeletion {
            if marks[row.id] == nil { return .mark }
            action = .unmark
        }
        return action
    }

    mutating func apply(_ action: DeletionAction, to ids: Set<DiskItem.ID>) {
        guard action != .inherited else { return }
        if action == .unmark {
            // Keep individual marks covered by a folder outside the selection.
            let removable = ids.filter { id in
                guard let mark = marks[id] else { return false }
                return !mark.ancestors.contains { marks[$0] != nil && !ids.contains($0) }
            }
            for id in removable { marks.removeValue(forKey: id) }
        } else {
            Self.visitPaths(in: rows, for: ids) { row, parents in
                guard !row.inheritsDeletion else { return }
                marks[row.id] = Mark(bytes: row.item.bytes, ancestors: parents.map(\.id))
            }
        }
        updateInheritedMarks()
    }

    mutating func clearMarks() {
        marks.removeAll()
        updateInheritedMarks()
    }

    private mutating func updateInheritedMarks() {
        var markedDepth: Int?
        for index in rows.indices {
            let depth = rows[index].depth
            if let ancestor = markedDepth, depth <= ancestor { markedDepth = nil }
            rows[index].inheritsDeletion = markedDepth != nil
            if markedDepth == nil && marks[rows[index].id] != nil { markedDepth = depth }
        }
    }

    private let roots: [DiskItem]
    private(set) var column: SortColumn = .bytes
    private(set) var descending = true
    private(set) var rows: [Row]
    var selection: Set<DiskItem.ID>
    var singleSelection: DiskItem.ID? { selection.count == 1 ? selection.first : nil }

    init(items: [DiskItem]) {
        roots = items
        rows = items.map { Row(item: $0, depth: 0) }
        selection = Set(items.prefix(1).map(\.id))
    }

    // The scanner already orders siblings by size descending, then name.
    private func ordered(_ items: [DiskItem]) -> [DiskItem] {
        switch column {
        case .bytes:
            return descending ? items : items.sorted { $0.bytes < $1.bytes }
        case .files:
            return items.sorted { lhs, rhs in
                // Files display a dash, so keep them after folders in both directions.
                guard lhs.children != nil else { return false }
                guard rhs.children != nil else { return true }
                return descending ? lhs.fileCount > rhs.fileCount : lhs.fileCount < rhs.fileCount
            }
        }
    }

    mutating func sort(by next: SortColumn) {
        descending = column == next ? !descending : true
        column = next
        let expanded = Set(rows.lazy.filter(\.expanded).map(\.id))
        var visible: [Row] = []
        visible.reserveCapacity(rows.count)

        func appendRows(_ items: [DiskItem], depth: Int) {
            for item in ordered(items) {
                let open = expanded.contains(item.id)
                visible.append(Row(item: item, depth: depth, expanded: open))
                if open, let children = item.children {
                    appendRows(children, depth: depth + 1)
                }
            }
        }
        appendRows(roots, depth: 0)
        rows = visible
        if hasMarks { updateInheritedMarks() }
    }

    // Visible rows are in preorder. Track the current branch once per batch.
    private static func visitPaths(in rows: [Row], for ids: Set<DiskItem.ID>,
                                   visit: (Row, [DiskItem]) -> Void) {
        var parents: [DiskItem] = []
        var remaining = ids.count
        for row in rows {
            parents.removeLast(parents.count - row.depth)
            if ids.contains(row.id) {
                visit(row, parents)
                remaining -= 1
                if remaining == 0 { break }
            }
            if row.expanded { parents.append(row.item) }
        }
    }

    func urls(for ids: Set<DiskItem.ID>, under root: URL) -> [URL] {
        var urls: [URL] = []
        Self.visitPaths(in: rows, for: ids) { row, parents in
            let directory = parents.reduce(root) { $0.appendingPathComponent($1.name, isDirectory: true) }
            urls.append(directory.appendingPathComponent(row.item.name, isDirectory: row.item.children != nil))
        }
        return urls
    }

    mutating func toggle(_ id: DiskItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].expandable else { return }
        selection = [id]
        let depth = rows[index].depth
        if rows[index].expanded {
            let end = rows[(index + 1)...].firstIndex { $0.depth <= depth } ?? rows.endIndex
            rows.removeSubrange((index + 1)..<end)
        } else if let children = rows[index].item.children {
            let inherited = isMarked(rows[index])
            rows.insert(contentsOf: ordered(children).map {
                Row(item: $0, depth: depth + 1, inheritsDeletion: inherited)
            }, at: index + 1)
        }
        rows[index].expanded.toggle()
    }

    mutating func moveRight() {
        guard let id = singleSelection, let index = rows.firstIndex(where: { $0.id == id }) else { return }
        if rows[index].expanded {
            selection = [rows[index + 1].id]
        } else {
            toggle(rows[index].id)
        }
    }

    mutating func moveLeft() {
        guard let id = singleSelection, let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let row = rows[index]
        if row.expanded {
            toggle(row.id)
        } else if let parent = rows[..<index].last(where: { $0.depth < row.depth }) {
            selection = [parent.id]
        }
    }
}
