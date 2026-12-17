// swiftc TreeSizeMac/{DiskScanner,ExplorerNavigation}.swift Tests/ExplorerNavigationTests.swift -o /tmp/nav-tests && /tmp/nav-tests
@main
struct ExplorerNavigationTests {
    static func main() {
        let file = DiskItem(name: "file", bytes: 1)
        let nested = DiskItem(name: "nested", bytes: 1, children: [file])
        let empty = DiskItem(name: "empty", bytes: 0, children: [])
        let folder = DiskItem(name: "folder", bytes: 1, children: [nested, empty])
        let sibling = DiskItem(name: "sibling", bytes: 0)
        var nav = ExplorerNavigation(items: [folder, sibling])
        precondition(nav.selection == folder.id)
        nav.moveLeft()
        precondition(nav.selection == folder.id)
        nav.moveRight()
        precondition(nav.rows.map(\.id) == [folder.id, nested.id, empty.id, sibling.id])
        nav.moveRight()
        precondition(nav.selection == nested.id)
        nav.moveRight()
        nav.moveRight()
        nav.moveRight()
        precondition(nav.selection == file.id && nav.rows.map(\.depth) == [0, 1, 2, 1, 0])
        nav.moveLeft()
        precondition(nav.selection == nested.id)
        nav.moveLeft()
        precondition(nav.selection == nested.id && nav.rows.count == 4)
        nav.selection = empty.id
        nav.moveRight()
        precondition(nav.selection == empty.id && !nav.rows[2].expanded)
        nav.moveLeft()
        precondition(nav.selection == folder.id)
        nav.toggle(nested.id)
        nav.toggle(folder.id)
        precondition(nav.selection == folder.id && nav.rows.map(\.id) == [folder.id, sibling.id])
        print("Explorer navigation tests passed")
    }
}
