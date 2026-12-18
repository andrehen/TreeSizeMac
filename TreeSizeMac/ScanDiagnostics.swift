import Foundation
import os
import Darwin

nonisolated final class ScanDiagnostics: Sendable {
    static func start(_ root: URL, id: UUID) -> ScanDiagnostics? {
        #if DEBUG
        return ScanDiagnostics(root, id: id)
        #else
        return nil
        #endif
    }

    private struct State {
        var operation = "scheduled"
        var url: URL
        var since = ContinuousClock.now
        var totals = ScanProgress()
        var errors = 0
        var cancellation: ContinuousClock.Instant?
        var mainReply = ContinuousClock.now
        var pending = false
        var finished = false
    }

    private let state: OSAllocatedUnfairLock<State>
    private let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "scan.watchdog"))
    private let emit: @Sendable (String) -> Void
    private let started = ContinuousClock.now

    init(_ root: URL, id: UUID, output: @escaping @Sendable (String) -> Void = { ScanLog.write($0) }) {
        state = OSAllocatedUnfairLock(initialState: State(url: root))
        emit = { output("[\(id)] \($0)") }
        emit("START root=\(root.path.debugDescription)")
        timer.schedule(deadline: .now() + .seconds(5), repeating: .seconds(5))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
    }

    // Keep filesystem access and formatting out of the worker's critical section.
    func begin(_ operation: String, _ url: URL) {
        state.withLock {
            $0.operation = operation
            $0.url = url
            $0.since = .now
        }
    }

    func update(_ totals: ScanProgress, errors: Int) {
        state.withLock {
            $0.totals = totals
            $0.errors = errors
        }
    }

    var operation: String { state.withLock { $0.operation } }

    func skippedFolder(_ url: URL, reason: String) {
        emit("SKIPPED reason=\(reason) path=\(url.path.debugDescription)")
    }

    func cancelRequested() {
        state.withLock {
            guard !$0.finished else { return }
            $0.cancellation = .now
            emit("CANCEL_REQUESTED")
        }
    }

    func finish(_ outcome: String) {
        timer.cancel()
        let snapshot = state.withLock {
            $0.finished = true
            return $0
        }
        emit("WORKER_EXIT \(outcome) \(summary(snapshot))")
    }

    private func tick() {
        let snapshot = state.withLock { value in
            if !value.pending {
                value.pending = true
                DispatchQueue.main.async { [weak self] in
                    self?.state.withLock {
                        $0.mainReply = .now
                        $0.pending = false
                    }
                }
            }
            return value
        }
        guard !snapshot.finished else { return }
        let now = ContinuousClock.now
        let wait = snapshot.since.duration(to: now).components.seconds
        let main = snapshot.mainReply.duration(to: now).components.seconds
        var event = wait >= 10 ? "STALLED" : "PROGRESS"
        if let cancellation = snapshot.cancellation {
            event += " cancelPending=\(cancellation.duration(to: now).components.seconds)s"
        }
        let key = snapshot.operation == "nextObject" ? "lastKnown" : "path"
        let line = "\(event) op=\(snapshot.operation) wait=\(wait)s mainReplyAge=\(main)s " +
            "\(summary(snapshot)) \(key)=\(snapshot.url.path.debugDescription)"
        state.withLock { if !$0.finished { emit(line) } }
    }

    private func summary(_ value: State) -> String {
        let seconds = started.duration(to: .now).components.seconds
        let totals = value.totals
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return "elapsed=\(seconds)s files=\(totals.files) folders=\(totals.folders) " +
            "errors=\(value.errors) avgFilesPerSec=\(totals.files / max(1, Int(seconds))) " +
            "peakRSSMiB=\(usage.ru_maxrss / 1048576)"
    }
}

nonisolated private enum ScanLog {
    static let logger = Logger(subsystem: "com.home.andrehen.TreeSizeMac", category: "Scan")
    static let queue = DispatchQueue(label: "scan.log")

    static func write(_ message: String) {
        let date = Date()
        queue.async {
            logger.notice("\(message, privacy: .private)")
            do {
                let fm = FileManager.default
                let directory = URL.libraryDirectory.appending(path: "Logs/TreeSizeMac")
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appending(path: "scan.log")
                let data = Data("\(date.ISO8601Format()) \(message)\n".utf8)
                if fm.fileExists(atPath: file.path) {
                    let handle = try FileHandle(forWritingTo: file)
                    defer { try? handle.close() }
                    if try handle.seekToEnd() < 2 * 1024 * 1024 {
                        try handle.write(contentsOf: data)
                        return
                    }
                    let previous = directory.appending(path: "scan.previous.log")
                    if fm.fileExists(atPath: previous.path) { try fm.removeItem(at: previous) }
                    try fm.moveItem(at: file, to: previous)
                }
                try data.write(to: file, options: .withoutOverwriting)
            } catch {
                logger.error("Falha ao gravar diagnóstico: \(error.localizedDescription)")
            }
        }
    }
}
