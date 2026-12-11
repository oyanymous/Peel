import Foundation

struct ProcessResult: Sendable {
    var status: Int32
    var stdout: Data
    var stderr: String
}

/// Lets the cancellation handler reach the process from another thread.
private final class ProcessHandle: @unchecked Sendable {
    let process = Process()

    func terminate() {
        if process.isRunning { process.terminate() }
    }
}

enum ProcessRunner {
    /// Runs `executable` to completion, handing each stdout line to `onLine` as it arrives.
    /// Cancelling the calling task terminates the process and throws `CancellationError`.
    static func run(
        _ executable: URL,
        _ arguments: [String],
        onLine: (String) async -> Void = { _ in }
    ) async throws -> ProcessResult {
        let handle = ProcessHandle()
        let process = handle.process
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice

        // Set before launch, so a fast exit cannot be missed.
        let exit = AsyncStream<Int32> { continuation in
            process.terminationHandler = { finished in
                continuation.yield(finished.terminationStatus)
                continuation.finish()
            }
        }

        return try await withTaskCancellationHandler {
            let (stdoutPipe, stderrPipe) = try launch(process)
            if Task.isCancelled { handle.terminate() }

            async let stderrData = collect(chunks(of: stderrPipe.fileHandleForReading))
            var stdout = Data()
            var pending = Data()
            for await chunk in chunks(of: stdoutPipe.fileHandleForReading) {
                stdout.append(chunk)
                pending.append(chunk)
                while let newline = pending.firstIndex(of: 0x0A) {
                    await onLine(line(pending[pending.startIndex..<newline]))
                    pending.removeSubrange(pending.startIndex...newline)
                }
            }
            if !pending.isEmpty { await onLine(line(pending)) }

            var status: Int32 = -1
            for await code in exit { status = code }
            let stderr = String(decoding: await stderrData, as: UTF8.self)

            try Task.checkCancellation()
            return ProcessResult(status: status, stdout: stdout, stderr: stderr)
        } onCancel: {
            handle.terminate()
        }
    }

    /// Creates the output pipes and starts `process`.
    private static func launch(_ process: Process) throws -> (stdout: Pipe, stderr: Pipe) {
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        return (stdout, stderr)
    }

    /// Everything read from `handle` until end of file, as it arrives.
    ///
    /// Uses `readabilityHandler` (a dispatch source) rather than `FileHandle.bytes`, whose
    /// blocking reads hold a thread each: a few long, quiet processes would starve the rest.
    private static func chunks(of handle: FileHandle) -> AsyncStream<Data> {
        AsyncStream { continuation in
            handle.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    continuation.finish()
                } else {
                    continuation.yield(data)
                }
            }
        }
    }

    private static func collect(_ stream: AsyncStream<Data>) async -> Data {
        var data = Data()
        for await chunk in stream { data.append(chunk) }
        return data
    }

    private static func line(_ bytes: Data) -> String {
        var text = String(decoding: bytes, as: UTF8.self)
        if text.hasSuffix("\r") { text.removeLast() }
        return text
    }
}
