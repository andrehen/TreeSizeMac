// swiftc -O TreeSizeMac/DiskScanner.swift TreeSizeMac/ScanDiagnostics.swift Tests/ScannerTests.swift -o /tmp/scan-tests && /tmp/scan-tests
import Foundation
import os

@main
struct ScannerTests {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("A/B")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = nested.appendingPathComponent("large")
        try Data(repeating: 1, count: 131072).write(to: file)
        try fm.linkItem(at: file, to: nested.appendingPathComponent("alias"))
        try Data([1]).write(to: root.appendingPathComponent(".hidden"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("loop"), withDestinationURL: root)
        let empty = root.appendingPathComponent("empty")
        try fm.createDirectory(at: empty, withIntermediateDirectories: false)
        let started = ContinuousClock.now
        let scan = try DiskScanner.scan(root) { _ in }
        precondition(scan.duration > .zero && scan.duration <= started.duration(to: .now))
        let items = scan.root.children!
        let size = try file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize!
        precondition(scan.totals.files == 4 && scan.totals.folders == 3 && scan.failures.isEmpty)
        precondition(scan.root.fileCount == scan.totals.files)
        precondition(items.first?.fileCount == 2)
        precondition(items.first?.children?.first?.fileCount == 2)
        precondition(items.contains { $0.name == "empty" && $0.fileCount == 0 })
        precondition(items.first?.name == "A" && items.first?.bytes == Int64(size))
        precondition(items.first?.children?.first?.children?.last?.shared == true)
        precondition(items.contains { $0.name == ".hidden" && $0.bytes > 0 })
        precondition(items.contains { $0.name == "empty" && $0.children?.isEmpty == true })
        precondition(items.contains { $0.name == "loop" && $0.children == nil })
        precondition(items.map(\.bytes) == items.map(\.bytes).sorted(by: >))
        precondition(items.reduce(0) { $0 + $1.bytes } == scan.totals.bytes)
        do {
            _ = try DiskScanner.scan(root.appendingPathComponent("missing")) { _ in }
            fatalError("Missing directory accepted")
        } catch {}
        do {
            _ = try await Task.detached {
                try DiskScanner.scan(root) { _ in withUnsafeCurrentTask { $0?.cancel() } }
            }.value
            fatalError("Cancellation ignored")
        } catch is CancellationError {}
        if geteuid() != 0 {
            let blocked = root.appendingPathComponent("sem acesso")
            try fm.createDirectory(at: blocked, withIntermediateDirectories: false)
            try Data([1]).write(to: blocked.appendingPathComponent("hidden"))
            try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: blocked.path)
            defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: blocked.path) }
            let partial = try DiskScanner.scan(root) { _ in }
            precondition(partial.failures.count == 1)
            let reported = partial.failures[0].path
            precondition(reported == blocked.path || reported == "/private" + blocked.path)
            precondition(partial.failures[0].reason?.isEmpty == false)
            precondition(partial.totals.files == scan.totals.files)
        }
        try testCloudStorage(in: root)
        print("Scanner tests passed")
    }

    private static func testCloudStorage(in root: URL) throws {
        let home = root.appendingPathComponent("Users/test")
        let library = home.appendingPathComponent("Library")
        let cloud = library.appendingPathComponent("CloudStorage")
        let dropbox = cloud.appendingPathComponent("Dropbox")
        for folder in [dropbox, library.appendingPathComponent("Mobile Documents"),
                       home.appendingPathComponent("CloudStorage")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1]).write(to: folder.appendingPathComponent("file"))
        }

        let lines = OSAllocatedUnfairLock(initialState: [String]())
        let diagnostics = ScanDiagnostics(home, id: UUID()) { line in
            lines.withLock { $0.append(line) }
        }
        let partial = try DiskScanner.scan(home, diagnostics: diagnostics) { _ in }
        diagnostics.finish("completed")
        let paths = partial.skippedFolders.map { $0.resolvingSymlinksInPath().path }
        precondition(paths == [cloud.resolvingSymlinksInPath().path])
        precondition(lines.withLock { $0.contains { $0.contains("SKIPPED reason=cloudStorage") && $0.contains(paths[0]) } })
        precondition(partial.failures.isEmpty && partial.totals.files == 2 && partial.totals.folders == 3)
        let children = partial.root.children?.first { $0.name == "Library" }?.children
        precondition(children?.map(\.name) == ["Mobile Documents"])

        let full = try DiskScanner.scan(home, exclusions: ScanExclusions(skipCloudStorage: false)) { _ in }
        precondition(full.skippedFolders.isEmpty && full.totals.files == 3 && full.totals.folders == 5)
        for selected in [cloud, dropbox] {
            let direct = try DiskScanner.scan(selected) { _ in }
            precondition(direct.skippedFolders.isEmpty && direct.totals.files == 1)
            precondition(full.root.bytes == partial.root.bytes + direct.root.bytes)
        }
        let other = home.appendingPathComponent("Backups/Dropbox")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data([1]).write(to: other.appendingPathComponent("other"))
        let custom = ScanExclusions(skipCloudStorage: false, paths: [dropbox.resolvingSymlinksInPath().path])
        let tracker = ScanLocation()
        let filtered = try DiskScanner.scan(home, exclusions: custom, location: tracker) { _ in
            precondition(tracker.current != nil)
        }
        precondition(filtered.skippedFolders.map { $0.resolvingSymlinksInPath().path } == [dropbox.resolvingSymlinksInPath().path])
        precondition(filtered.failures.isEmpty && filtered.totals.files == 3)
        let explicit = try DiskScanner.scan(dropbox, exclusions: custom) { _ in }
        precondition(explicit.skippedFolders.isEmpty && explicit.totals.files == 1)
        let fromLibrary = try DiskScanner.scan(library) { _ in }
        precondition(fromLibrary.skippedFolders.count == 1 && fromLibrary.totals.files == 1)
    }
}
