import Foundation

struct ExplorerNavigation {
    struct Row: Identifiable {
        let item: DiskItem
        let depth: Int
        var expanded = false
        var id: DiskItem.ID { item.id }
        var expandable: Bool { item.children?.isEmpty == false }
    }

    enum SortColumn { case bytes, files }

    private let roots: [DiskItem]
    private(set) var column: SortColumn = .bytes
    private(set) var descending = true
    private(set) var rows: [Row]
    var selection: DiskItem.ID?

    init(items: [DiskItem]) {
        roots = items
        rows = items.map { Row(item: $0, depth: 0) }
        selection = items.first?.id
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
    }

    // Resolve paths only on demand so large scans don't store a URL per item.
    func url(for id: DiskItem.ID, under root: URL) -> URL? {
        guard var index = rows.firstIndex(where: { $0.id == id }) else { return nil }
        var path = [rows[index].item]
        while rows[index].depth > 0 {
            let depth = rows[index].depth
            guard let parent = rows[..<index].lastIndex(where: { $0.depth < depth }) else { return nil }
            path.append(rows[parent].item)
            index = parent
        }
        return path.reversed().reduce(root) { url, item in
            url.appendingPathComponent(item.name, isDirectory: item.children != nil)
        }
    }

    mutating func toggle(_ id: DiskItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].expandable else { return }
        selection = id
        let depth = rows[index].depth
        if rows[index].expanded {
            let end = rows[(index + 1)...].firstIndex { $0.depth <= depth } ?? rows.endIndex
            rows.removeSubrange((index + 1)..<end)
        } else if let children = rows[index].item.children {
            rows.insert(contentsOf: ordered(children).map { Row(item: $0, depth: depth + 1) }, at: index + 1)
        }
        rows[index].expanded.toggle()
    }

    mutating func moveRight() {
        guard let index = rows.firstIndex(where: { $0.id == selection }) else { return }
        if rows[index].expanded {
            selection = rows[index + 1].id
        } else {
            toggle(rows[index].id)
        }
    }

    mutating func moveLeft() {
        guard let index = rows.firstIndex(where: { $0.id == selection }) else { return }
        let row = rows[index]
        if row.expanded {
            toggle(row.id)
        } else if let parent = rows[..<index].last(where: { $0.depth < row.depth }) {
            selection = parent.id
        }
    }
}
