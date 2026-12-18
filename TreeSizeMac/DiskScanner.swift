import Foundation
import os

nonisolated struct ScanExclusions: Sendable {
    let skipCloudStorage: Bool
    private let paths: Set<String>
    private let names: Set<String>

    init(skipCloudStorage: Bool = true, paths: [String] = []) {
        self.skipCloudStorage = skipCloudStorage
        self.paths = Set(paths.map(Self.key))
        names = Set(paths.map { ($0 as NSString).lastPathComponent })
    }

    // The macOS enumerator may expand /var, /tmp and /etc to /private/…
    // Avoid resolving symlinks on potentially unresponsive providers.
    private static func key(_ path: String) -> String {
        for prefix in ["/private/var", "/private/tmp", "/private/etc"] {
            if path == prefix || path.hasPrefix(prefix + "/") {
                return String(path.dropFirst("/private".count))
            }
        }
        return path
    }

    func reason(for url: URL, name: String, parent: String?) -> String? {
        if skipCloudStorage && name == "CloudStorage" && parent == "Library" {
            return "cloudStorage"
        }
        // Avoid constructing full paths for unrelated directories.
        return names.contains(name) && paths.contains(Self.key(url.path)) ? "custom" : nil
    }
}

// Sampled by the UI independently of the worker's throttled progress callbacks.
nonisolated final class ScanLocation: Sendable {
    private let folder = OSAllocatedUnfairLock<URL?>(initialState: nil)
    var current: URL? { folder.withLock { $0 } }
    func enter(_ url: URL) { folder.withLock { $0 = url } }
}

nonisolated final class DiskItem: Identifiable, Sendable {
    let name: String
    let bytes: Int64
    let children: [DiskItem]?
    let shared: Bool
    let fileCount: Int

    init(name: String, bytes: Int64, shared: Bool = false) {
        self.name = name
        self.bytes = bytes
        self.children = nil
        self.shared = shared
        self.fileCount = 1
    }

    init(name: String, bytes: Int64, children: [DiskItem], fileCount: Int) {
        self.name = name
        self.bytes = bytes
        self.children = children
        self.shared = false
        self.fileCount = fileCount
    }
}

nonisolated struct ScanProgress: Sendable {
    var files = 0
    var folders = 0
    var bytes: Int64 = 0
    var estimates = 0
}

nonisolated struct ReadFailure: Sendable {
    let path: String
    let reason: String
}

nonisolated struct ScanResult: Sendable {
    let root: DiskItem
    let totals: ScanProgress
    let duration: Duration
    let failures: [ReadFailure]
    let skippedFolders: [URL]
}

nonisolated final class DiskScanner {
    private struct Folder {
        let url: URL
        let name: String
        var bytes: Int64 = 0
        var fileCount = 0
        var children: [DiskItem] = []

        mutating func append(_ item: DiskItem) {
            children.append(item)
            bytes += item.bytes
            fileCount += item.fileCount
        }

        mutating func finish() throws -> DiskItem {
            try children.sort {
                try Task.checkCancellation()
                return $0.bytes == $1.bytes ? $0.name < $1.name : $0.bytes > $1.bytes
            }
            return DiskItem(name: name, bytes: bytes, children: children, fileCount: fileCount)
        }
    }

    private final class ReadErrors {
        var failures: [ReadFailure] = []
        var rootError: Error?
    }

    static func scan(
        _ url: URL, exclusions: ScanExclusions = ScanExclusions(), location: ScanLocation? = nil,
        diagnostics: ScanDiagnostics? = nil, progress: (ScanProgress) -> Void
    ) throws -> ScanResult {
        try Task.checkCancellation()
        location?.enter(url)
        let started = ContinuousClock.now
        diagnostics?.begin("securityScope", url)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // Ask the directory enumerator to fetch metadata in batches, including package contents.
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey,
            .fileAllocatedSizeKey, .fileSizeKey, .linkCountKey
        ]
        let errors = ReadErrors()
        diagnostics?.begin("enumerator", url)
        guard let entries = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [],
            errorHandler: { failed, error in
                if failed.path == url.path { errors.rootError = error }
                errors.failures.append(ReadFailure(path: failed.path, reason: error.localizedDescription))
                return !Task.isCancelled
            }
        ) else { throw CocoaError(.fileReadUnknown) }

        var stack = [Folder(url: url, name: url.lastPathComponent)]
        var links = Set<AnyHashable>()
        var skippedFolders: [URL] = []
        var totals = ScanProgress()
        var nextUpdate = ContinuousClock.now
        // Depth-first enumeration lets us finalize each directory exactly once.
        var lastKnown = url
        defer { diagnostics?.update(totals, errors: errors.failures.count) }
        while !Task.isCancelled {
            let done = try autoreleasepool {
                diagnostics?.begin("nextObject", lastKnown)
                guard let entry = entries.nextObject() as? URL else { return true }
                try Task.checkCancellation()
                lastKnown = entry
                while stack.count > entries.level {
                    var folder = stack.removeLast()
                    diagnostics?.begin("folder.finish", folder.url)
                    try stack[stack.count - 1].append(folder.finish())
                    location?.enter(stack[stack.count - 1].url)
                }
                do {
                    diagnostics?.begin("resourceValues", entry)
                    let values = try entry.resourceValues(forKeys: keys)
                    if values.isDirectory == true && values.isSymbolicLink != true {
                        let name = entry.lastPathComponent
                        // Only filter descendants. An explicitly selected root is always scanned.
                        if let reason = exclusions.reason(for: entry, name: name, parent: stack.last?.name) {
                            diagnostics?.begin("skipDescendants", entry)
                            entries.skipDescendants()
                            skippedFolders.append(entry)
                            diagnostics?.skippedFolder(entry, reason: reason)
                            return false
                        }
                        location?.enter(entry)
                        totals.folders += 1
                        stack.append(Folder(url: entry, name: name))
                    } else {
                        let allocated = values.totalFileAllocatedSize ?? values.fileAllocatedSize
                        guard let size = allocated ?? values.fileSize else {
                            errors.failures.append(ReadFailure(path: entry.path, reason: "Tamanho indisponível."))
                            return false
                        }
                        var duplicate = false
                        if (values.linkCount ?? 1) > 1 {
                            diagnostics?.begin("fileResourceIdentifier", entry)
                            if let id = try? entry.resourceValues(forKeys: [.fileResourceIdentifierKey])
                                .fileResourceIdentifier as? AnyHashable {
                                duplicate = !links.insert(id).inserted
                            } else {
                                totals.estimates += 1
                            }
                        }
                        if allocated == nil { totals.estimates += 1 }
                        let bytes = duplicate ? 0 : Int64(size)
                        totals.files += 1
                        totals.bytes += bytes
                        stack[stack.count - 1].append(
                            DiskItem(name: entry.lastPathComponent, bytes: bytes, shared: duplicate)
                        )
                    }
                } catch {
                    diagnostics?.begin("skipDescendants", entry)
                    entries.skipDescendants()
                    errors.failures.append(ReadFailure(path: entry.path, reason: error.localizedDescription))
                }
                return false
            }
            if done { break }
            if ContinuousClock.now >= nextUpdate {
                diagnostics?.update(totals, errors: errors.failures.count)
                progress(totals)
                nextUpdate = .now + .milliseconds(150)
            }
        }
        try Task.checkCancellation()
        if let error = errors.rootError { throw error }
        while stack.count > 1 {
            var folder = stack.removeLast()
            location?.enter(folder.url)
            diagnostics?.begin("folder.finish", folder.url)
            try stack[stack.count - 1].append(folder.finish())
        }
        location?.enter(url)
        diagnostics?.begin("folder.finish", url)
        let root = try stack[0].finish()
        diagnostics?.begin("cleanup", url)
        return ScanResult(root: root, totals: totals, duration: started.duration(to: .now),
                          failures: errors.failures, skippedFolders: skippedFolders)
    }
}
