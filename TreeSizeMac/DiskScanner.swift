import Foundation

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
    let skippedCloudFolders: [URL]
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
        _ url: URL, includeCloudStorage: Bool = false,
        diagnostics: ScanDiagnostics? = nil, progress: (ScanProgress) -> Void
    ) throws -> ScanResult {
        try Task.checkCancellation()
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
        var skippedCloudFolders: [URL] = []
        var totals = ScanProgress()
        var nextUpdate = ContinuousClock.now
        // Depth-first enumeration lets us finalize each directory exactly once.
        var lastKnown = url
        defer { diagnostics?.update(totals, errors: errors.failures.count) }
        while !Task.isCancelled {
            let done = try autoreleasepool {
                diagnostics?.begin("nextObject", lastKnown)
                guard let entry = entries.nextObject() as? URL else { return true }
                lastKnown = entry
                while stack.count > entries.level {
                    var folder = stack.removeLast()
                    diagnostics?.begin("folder.finish", folder.url)
                    try stack[stack.count - 1].append(folder.finish())
                }
                do {
                    diagnostics?.begin("resourceValues", entry)
                    let values = try entry.resourceValues(forKeys: keys)
                    if values.isDirectory == true && values.isSymbolicLink != true {
                        let name = entry.lastPathComponent
                        // Only filter descendants. An explicitly selected root is always scanned.
                        if !includeCloudStorage, name == "CloudStorage", stack.last?.name == "Library" {
                            diagnostics?.begin("skipDescendants", entry)
                            entries.skipDescendants()
                            skippedCloudFolders.append(entry)
                            diagnostics?.skippedCloudFolder(entry)
                            return false
                        }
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
            diagnostics?.begin("folder.finish", folder.url)
            try stack[stack.count - 1].append(folder.finish())
        }
        diagnostics?.begin("folder.finish", url)
        let root = try stack[0].finish()
        diagnostics?.begin("cleanup", url)
        return ScanResult(root: root, totals: totals, duration: started.duration(to: .now),
                          failures: errors.failures, skippedCloudFolders: skippedCloudFolders)
    }
}
