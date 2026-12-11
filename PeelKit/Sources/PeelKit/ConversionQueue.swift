import Foundation

public struct ConversionJob: Identifiable, Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case queued
        case running(progress: Double)
        case done
        case failed(String)
        case skipped
        case cancelled

        public var isFinished: Bool {
            switch self {
            case .queued, .running: false
            case .done, .failed, .skipped, .cancelled: true
            }
        }
    }

    public let id: UUID
    public let input: URL
    public let preset: Preset
    public let options: OutputOptions
    /// Known once the job has started.
    public internal(set) var output: URL?
    public internal(set) var state: State

    /// True when the audio went to `options.fallbackFolder` because the chosen folder couldn't be written.
    public var usedFallbackFolder: Bool {
        guard let fallback = options.fallbackFolder, let output else { return false }
        return output.deletingLastPathComponent().standardizedFileURL == fallback.standardizedFileURL
            && OutputNaming.outputFolder(for: input, options: options, isUsableFolder: { _ in true })
                .standardizedFileURL != fallback.standardizedFileURL
    }
}

/// Runs conversions, a few at a time, and publishes their state.
public actor ConversionQueue {
    public let ffmpeg: FFmpeg
    public let maxConcurrent: Int
    public private(set) var jobs: [ConversionJob] = []

    private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Outputs that running jobs are about to write, so two jobs never pick the same name.
    private var reserved: Set<String> = []
    private var observers: [UUID: AsyncStream<[ConversionJob]>.Continuation] = [:]
    private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    public init(ffmpeg: FFmpeg,
                maxConcurrent: Int = max(1, ProcessInfo.processInfo.activeProcessorCount / 2)) {
        self.ffmpeg = ffmpeg
        self.maxConcurrent = max(1, maxConcurrent)
    }

    // MARK: Public API

    @discardableResult
    public func enqueue(_ inputs: [URL], preset: Preset, options: OutputOptions = .default) -> [UUID] {
        let new = inputs.map {
            ConversionJob(id: UUID(), input: $0, preset: preset, options: options, output: nil, state: .queued)
        }
        jobs += new
        publish()
        pump()
        return new.map(\.id)
    }

    public func cancel(_ id: UUID) {
        if let task = tasks[id] {
            task.cancel()
        } else if let job = job(id), job.state == .queued {
            update(id) { $0.state = .cancelled }
            resumeIdleWaitersIfNeeded()
        }
    }

    public func cancelAll() {
        for job in jobs where !job.state.isFinished { cancel(job.id) }
    }

    /// Removes one job from the list, if it has finished.
    public func remove(_ id: UUID) {
        guard job(id)?.state.isFinished == true else { return }
        jobs.removeAll { $0.id == id }
        publish()
    }

    public func removeFinished() {
        jobs.removeAll { $0.state.isFinished }
        publish()
    }

    public func job(_ id: UUID) -> ConversionJob? {
        jobs.first { $0.id == id }
    }

    /// A stream of the full job list: the current list first, then every change.
    public func updates() -> AsyncStream<[ConversionJob]> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: [ConversionJob].self, bufferingPolicy: .bufferingNewest(1))
        let key = UUID()
        observers[key] = continuation
        continuation.yield(jobs)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(key) }
        }
        return stream
    }

    public var isIdle: Bool {
        tasks.isEmpty && !jobs.contains { $0.state == .queued }
    }

    /// Returns once nothing is queued or running.
    public func waitUntilIdle() async {
        if isIdle { return }
        await withCheckedContinuation { idleWaiters.append($0) }
    }

    // MARK: Scheduling

    private func pump() {
        while tasks.count < maxConcurrent,
              let next = jobs.first(where: { $0.state == .queued && tasks[$0.id] == nil }) {
            let id = next.id
            update(id) { $0.state = .running(progress: 0) }
            tasks[id] = Task { await self.execute(id) }
        }
    }

    private func execute(_ id: UUID) async {
        guard let job = job(id) else { return }
        do {
            let media = try await ffmpeg.probe(job.input)
            try Task.checkCancellation()
            let plan = try ConversionPlan(input: job.input, media: media, preset: job.preset)

            guard let destination = OutputNaming.destination(
                for: job.input, container: plan.container, options: job.options, reserved: reserved)
            else {
                finish(id, .skipped)
                return
            }
            let reservation = destination.standardizedFileURL.path
            reserved.insert(reservation)
            defer { reserved.remove(reservation) }
            update(id) { $0.output = destination }
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

            let temporary = OutputNaming.temporaryURL(for: destination)
            do {
                try await ffmpeg.run(plan, output: temporary) { fraction in
                    await self.setProgress(id, fraction)
                }
                try Task.checkCancellation()
                try Self.moveIntoPlace(temporary, destination, policy: job.options.conflictPolicy)
            } catch {
                try? FileManager.default.removeItem(at: temporary)
                throw error
            }
            finish(id, .done)
        } catch is CancellationError {
            finish(id, .cancelled)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            finish(id, .failed(message))
        }
    }

    private static func moveIntoPlace(_ temporary: URL, _ destination: URL, policy: ConflictPolicy) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            // The file appeared while we were encoding.
            guard policy == .replace else {
                throw PeelError.outputExists(destination.lastPathComponent)
            }
            _ = try fm.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try fm.moveItem(at: temporary, to: destination)
        }
    }

    private func setProgress(_ id: UUID, _ fraction: Double) {
        guard case .running = job(id)?.state else { return }
        update(id) { $0.state = .running(progress: fraction) }
    }

    private func finish(_ id: UUID, _ state: ConversionJob.State) {
        update(id) { $0.state = state }
        tasks[id] = nil
        pump()
        resumeIdleWaitersIfNeeded()
    }

    // MARK: State

    private func update(_ id: UUID, _ change: (inout ConversionJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
        publish()
    }

    private func publish() {
        for continuation in observers.values { continuation.yield(jobs) }
    }

    private func removeObserver(_ key: UUID) {
        observers[key] = nil
    }

    private func resumeIdleWaitersIfNeeded() {
        guard isIdle else { return }
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
}
