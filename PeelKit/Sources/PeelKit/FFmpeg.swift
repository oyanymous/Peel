import Foundation

/// Paths to the ffmpeg and ffprobe executables.
public struct FFmpegTools: Sendable, Equatable {
    public let ffmpeg: URL
    public let ffprobe: URL

    public init(ffmpeg: URL, ffprobe: URL) {
        self.ffmpeg = ffmpeg
        self.ffprobe = ffprobe
    }

    /// Finds the tools, in order: `$PEEL_FFMPEG_DIR`, the app bundle's
    /// `Contents/Helpers`, then Homebrew if `includeHomebrew` (for development only:
    /// Homebrew's ffmpeg is a GPL build, and release builds must use the bundled one).
    public static func locate(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        includeHomebrew: Bool = true
    ) -> FFmpegTools? {
        var folders: [URL] = []
        if let dir = environment["PEEL_FFMPEG_DIR"] {
            folders.append(URL(fileURLWithPath: dir, isDirectory: true))
        }
        folders.append(bundle.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true))
        if includeHomebrew {
            folders.append(URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true))
            folders.append(URL(fileURLWithPath: "/usr/local/bin", isDirectory: true))
        }

        let fm = FileManager.default
        for folder in folders {
            let ffmpeg = folder.appendingPathComponent("ffmpeg")
            let ffprobe = folder.appendingPathComponent("ffprobe")
            if fm.isExecutableFile(atPath: ffmpeg.path), fm.isExecutableFile(atPath: ffprobe.path) {
                return FFmpegTools(ffmpeg: ffmpeg, ffprobe: ffprobe)
            }
        }
        return nil
    }
}

/// Turns ffmpeg `-progress` lines into a 0…1 fraction that only moves forward.
public struct ProgressParser: Sendable {
    public let duration: Double?
    private var last: Double = 0

    public init(duration: Double?) {
        self.duration = duration
    }

    /// Returns a new fraction when `line` moves progress forward, else `nil`.
    public mutating func consume(_ line: String) -> Double? {
        if line == "progress=end" {
            guard last < 1 else { return nil }
            last = 1
            return 1
        }
        // `out_time_ms` is also microseconds (an old ffmpeg quirk); read only one of the two.
        guard line.hasPrefix("out_time_us="), let duration, duration > 0,
              let micros = Double(line.dropFirst("out_time_us=".count)) else { return nil }
        let fraction = min(max(micros / 1_000_000 / duration, 0), 1)
        // Keep the last step for `progress=end`, so 100% means "finished".
        let capped = min(fraction, 0.99)
        guard capped > last else { return nil }
        last = capped
        return capped
    }
}

/// Runs ffprobe and ffmpeg.
public struct FFmpeg: Sendable {
    public let tools: FFmpegTools

    public init(tools: FFmpegTools) {
        self.tools = tools
    }

    public func probe(_ url: URL) async throws -> MediaInfo {
        let result = try await ProcessRunner.run(tools.ffprobe, [
            "-v", "error", "-print_format", "json", "-show_format", "-show_streams", url.path,
        ])
        guard result.status == 0 else {
            throw PeelError.unreadable(Self.lastLine(of: result.stderr))
        }
        do {
            return try MediaInfo(ffprobeJSON: result.stdout)
        } catch {
            throw PeelError.unreadable("")
        }
    }

    /// Encodes `plan` into `output`, reporting progress from 0 to 1.
    public func run(
        _ plan: ConversionPlan,
        output: URL,
        progress: @Sendable (Double) async -> Void = { _ in }
    ) async throws {
        var parser = ProgressParser(duration: plan.duration)
        let result = try await ProcessRunner.run(tools.ffmpeg, plan.arguments(output: output)) { line in
            if let fraction = parser.consume(line) { await progress(fraction) }
        }
        guard result.status == 0 else {
            throw PeelError.conversionFailed(Self.lastLine(of: result.stderr))
        }
    }

    static func lastLine(of text: String) -> String {
        text.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
}
