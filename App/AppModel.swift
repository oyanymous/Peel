import AppKit
import Observation
import PeelKit
import UniformTypeIdentifiers

/// The app's state: settings, the job list, and the actions the UI calls.
@MainActor @Observable
final class AppModel {
    // MARK: Settings (saved to UserDefaults)

    var format: AudioFormat { didSet { defaults.set(format.rawValue, forKey: Key.format) } }
    var quality: Quality { didSet { defaults.set(quality.rawValue, forKey: Key.quality) } }
    var keepMetadata: Bool { didSet { defaults.set(keepMetadata, forKey: Key.keepMetadata) } }
    var conflictPolicy: ConflictPolicy { didSet { defaults.set(conflictPolicy.rawValue, forKey: Key.conflictPolicy) } }
    /// `nil` saves next to the video.
    var outputFolder: URL? { didSet { defaults.set(outputFolder?.path, forKey: Key.outputFolder) } }
    var notifyWhenDone: Bool { didSet { defaults.set(notifyWhenDone, forKey: Key.notifyWhenDone) } }

    // MARK: State

    private(set) var jobs: [ConversionJob] = []
    /// Shown instead of the drop zone when Peel cannot work at all.
    let setupError: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let queue: ConversionQueue?
    @ObservationIgnored private let notifier = Notifier()
    /// Jobs whose outcome has not been announced in a notification yet.
    @ObservationIgnored private var unannounced: Set<UUID> = []
    @ObservationIgnored private var scheduledRemovals: Set<UUID> = []

    var preset: Preset { Preset(format: format, quality: quality, keepMetadata: keepMetadata) }

    var outputOptions: OutputOptions {
        OutputOptions(location: outputFolder.map { .folder($0) } ?? .sameFolder,
                      conflictPolicy: conflictPolicy,
                      fallbackFolder: Self.fallbackFolder)
    }

    /// Where audio goes when the chosen folder is read-only or gone.
    static let fallbackFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Music/Peel", isDirectory: true)

    /// Average progress of unfinished jobs, or `nil` when nothing is running.
    var overallProgress: Double? {
        let active = jobs.filter { !$0.state.isFinished }
        guard !active.isEmpty else { return nil }
        let total = active.reduce(0.0) { sum, job in
            if case .running(let progress) = job.state { return sum + progress }
            return sum
        }
        return total / Double(active.count)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        format = defaults.string(forKey: Key.format).flatMap(AudioFormat.init) ?? .m4a
        quality = defaults.string(forKey: Key.quality).flatMap(Quality.init) ?? .good
        keepMetadata = defaults.object(forKey: Key.keepMetadata) as? Bool ?? true
        conflictPolicy = defaults.string(forKey: Key.conflictPolicy).flatMap(ConflictPolicy.init) ?? .addNumber
        outputFolder = defaults.string(forKey: Key.outputFolder).map { URL(fileURLWithPath: $0, isDirectory: true) }
        notifyWhenDone = defaults.object(forKey: Key.notifyWhenDone) as? Bool ?? true

        // Release builds use only the bundled LGPL ffmpeg; debug builds may fall back to Homebrew's.
        #if DEBUG
        let tools = FFmpegTools.locate(includeHomebrew: true)
        #else
        let tools = FFmpegTools.locate(includeHomebrew: false)
        #endif
        if let tools {
            let queue = ConversionQueue(ffmpeg: FFmpeg(tools: tools))
            self.queue = queue
            setupError = nil
            Task { [weak self] in
                for await jobs in await queue.updates() {
                    self?.apply(jobs)
                }
            }
        } else {
            queue = nil
            setupError = "ffmpeg is missing"
        }
    }

    // MARK: Actions

    /// Converts every video or audio file in `urls`. Folders contribute the files directly inside them.
    func convert(_ urls: [URL]) {
        let inputs = Self.convertibleFiles(in: urls)
        guard let queue, !inputs.isEmpty else { return }
        if notifyWhenDone { notifier.requestAuthorization() }
        let preset = preset, options = outputOptions
        Task {
            let ids = await queue.enqueue(inputs, preset: preset, options: options)
            unannounced.formUnion(ids)
            announceIfFinished()
        }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = Self.convertibleTypes
        panel.prompt = "Convert"
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            MainActor.assumeIsolated { self?.convert(urls) }
        }
    }

    func cancel(_ job: ConversionJob) {
        guard let queue else { return }
        Task { await queue.cancel(job.id) }
    }

    func dismiss(_ job: ConversionJob) {
        guard let queue else { return }
        Task { await queue.remove(job.id) }
    }

    var hasActiveJobs: Bool { jobs.contains { !$0.state.isFinished } }

    /// Stops every job and waits until their partial files are deleted.
    func cancelAllAndWait() async {
        guard let queue else { return }
        await queue.cancelAll()
        await queue.waitUntilIdle()
    }

    func reveal(_ job: ConversionJob) {
        guard let output = job.output, FileManager.default.fileExists(atPath: output.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([output])
    }

    // MARK: Updates

    private func apply(_ jobs: [ConversionJob]) {
        self.jobs = jobs
        for job in jobs where job.state.isFinished && !scheduledRemovals.contains(job.id) {
            // Failures stay until dismissed; everything else fades out.
            if case .failed = job.state { continue }
            scheduledRemovals.insert(job.id)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                await self?.queue?.remove(job.id)
                self?.scheduledRemovals.remove(job.id)
            }
        }
        announceIfFinished()
    }

    /// Posts one notification once every job of a batch has finished.
    private func announceIfFinished() {
        guard !unannounced.isEmpty else { return }
        let batch = jobs.filter { unannounced.contains($0.id) }
        guard batch.allSatisfy(\.state.isFinished) else { return }
        unannounced.removeAll()
        if notifyWhenDone { notifier.announce(batch) }
    }

    // MARK: File types

    /// Containers macOS has no type for, or does not mark as audiovisual.
    private static let extraExtensions: Set<String> = [
        "mkv", "webm", "flv", "f4v", "avi", "wmv", "asf", "ts", "mts", "m2ts", "vob",
        "ogv", "3gp", "3g2", "mxf", "rm", "rmvb", "divx",
    ]

    static var convertibleTypes: [UTType] {
        [.audiovisualContent, .folder] + extraExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    static func isConvertible(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if extraExtensions.contains(ext) { return true }
        return UTType(filenameExtension: ext)?.conforms(to: .audiovisualContent) == true
    }

    static func convertibleFiles(in urls: [URL]) -> [URL] {
        let fm = FileManager.default
        return urls.flatMap { url -> [URL] in
            guard url.isFileURL else { return [] }
            var isFolder: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isFolder) else { return [] }
            if isFolder.boolValue {
                let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                            options: [.skipsHiddenFiles])) ?? []
                return children.filter(isConvertible).sorted { $0.lastPathComponent < $1.lastPathComponent }
            }
            return isConvertible(url) ? [url] : []
        }
    }

    private enum Key {
        static let format = "format"
        static let quality = "quality"
        static let keepMetadata = "keepMetadata"
        static let conflictPolicy = "conflictPolicy"
        static let outputFolder = "outputFolder"
        static let notifyWhenDone = "notifyWhenDone"
    }
}
