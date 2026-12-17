// swiftc TreeSizeMac/{DiskScanner,ExplorerNavigation}.swift Tests/ExplorerNavigationTests.swift -o /tmp/nav-tests && /tmp/nav-tests
import Foundation

@main
struct ExplorerNavigationTests {
    static func main() {
        let file = DiskItem(name: "ação #1.txt", bytes: 1)
        let nested = DiskItem(name: "nested", bytes: 1, children: [file], fileCount: 1)
        let empty = DiskItem(name: "empty", bytes: 0, children: [], fileCount: 0)
        let folder = DiskItem(name: "folder", bytes: 1, children: [nested, empty], fileCount: 1)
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
        let root = URL(fileURLWithPath: "/Volumes/Test", isDirectory: true)
        precondition(nav.url(for: file.id, under: root)?.path == "/Volumes/Test/folder/nested/ação #1.txt")
        precondition(nav.url(for: empty.id, under: root)?.path == "/Volumes/Test/folder/empty")
        precondition(nav.url(for: sibling.id, under: root)?.path == "/Volumes/Test/sibling")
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
