import Foundation
import os

@main
struct DiagnosticsTests {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: root.appendingPathComponent("sample"))
        let lines = OSAllocatedUnfairLock(initialState: [String]())
        let stalled = DispatchSemaphore(value: 0)
        let diagnostics = ScanDiagnostics(root, id: UUID()) { line in
            lines.withLock { $0.append(line) }
            if line.contains("STALLED") { stalled.signal() }
        }
        let worker = Task.detached {
            try DiskScanner.scan(root, diagnostics: diagnostics) { _ in
                // Simulate a synchronous call that ignores cooperative cancellation.
                diagnostics.begin("simulatedWait", root)
                diagnostics.cancelRequested()
                withUnsafeCurrentTask { $0?.cancel() }
                precondition(stalled.wait(timeout: .now() + 20) == .success)
            }
        }
        do {
            _ = try await worker.value
            fatalError("Cancellation ignored")
        } catch is CancellationError {
            diagnostics.finish("cancelled")
        }
        let events = lines.withLock { $0 }
        precondition(events.first?.contains("START") == true)
        precondition(events.contains { $0.contains("STALLED cancelPending=") && $0.contains("op=simulatedWait") })
        precondition(events.last?.contains("WORKER_EXIT cancelled") == true)
        print("Diagnostics tests passed")
    }
}
