import Foundation
import Testing
@testable import PeelKit

/// The tools under test: `$PEEL_FFMPEG_DIR`, else Homebrew.
private let tools = FFmpegTools.locate()

/// Fixtures need lavfi and a video encoder, which Peel's minimal build leaves out,
/// so they are made with a full ffmpeg (Homebrew) when one is installed.
private let fixtureFFmpeg: URL? = {
    for path in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
    where FileManager.default.isExecutableFile(atPath: path) {
        return URL(fileURLWithPath: path)
    }
    return tools?.ffmpeg
}()

private let canRun = tools != nil && fixtureFFmpeg != nil

/// A temporary folder of short (2 s) test videos.
struct Fixtures {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PeelKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    func contents() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private static let video = ["-f", "lavfi", "-i", "testsrc=duration=2:size=160x120:rate=10"]
    private static func tone(_ hz: Int, channels: String = "stereo") -> [String] {
        ["-f", "lavfi", "-i", "sine=frequency=\(hz):duration=2:sample_rate=48000,aformat=channel_layouts=\(channels)"]
    }

    /// Runs the fixture ffmpeg with `args` and returns the output file.
    func make(_ name: String, _ args: [String]) async throws -> URL {
        let output = folder.appendingPathComponent(name)
        let result = try await ProcessRunner.run(
            fixtureFFmpeg!, ["-hide_banner", "-loglevel", "error", "-y"] + args + [output.path])
        guard result.status == 0 else {
            throw PeelError.conversionFailed("fixture \(name): \(result.stderr)")
        }
        return output
    }

    func mp4(_ name: String = "Clip.mp4") async throws -> URL {
        try await make(name, Self.video + Self.tone(440)
            + ["-map", "0:v", "-map", "1:a", "-c:v", "mpeg4", "-c:a", "aac", "-shortest"])
    }

    func movPCM() async throws -> URL {
        try await make("Camera.mov", Self.video + Self.tone(440)
            + ["-map", "0:v", "-map", "1:a", "-c:v", "mpeg4", "-c:a", "pcm_s16le", "-shortest"])
    }

    func mkvOpus() async throws -> URL {
        try await make("Stream.mkv", Self.video + Self.tone(440)
            + ["-map", "0:v", "-map", "1:a", "-c:v", "mpeg4", "-c:a", "libopus", "-shortest"])
    }

    func surround() async throws -> URL {
        try await make("Surround.mp4", Self.video + Self.tone(440, channels: "5.1")
            + ["-map", "0:v", "-map", "1:a", "-c:v", "mpeg4", "-c:a", "aac", "-shortest"])
    }

    func silent() async throws -> URL {
        try await make("Silent.mp4", Self.video + ["-c:v", "mpeg4"])
    }

    /// Two audio tracks; the second (MP3) is the default.
    func twoTracks() async throws -> URL {
        try await make("Dub.mkv", Self.video + Self.tone(440) + Self.tone(880)
            + ["-map", "0:v", "-map", "1:a", "-map", "2:a", "-c:v", "mpeg4",
               "-c:a:0", "aac", "-c:a:1", "libmp3lame",
               "-disposition:a:0", "0", "-disposition:a:1", "default", "-shortest"])
    }

    /// An MP4 with a title tag and embedded cover art.
    func withArtwork() async throws -> URL {
        let cover = try await make("cover.jpg", ["-f", "lavfi", "-i", "color=c=red:size=64x64", "-frames:v", "1"])
        let clip = try await mp4("Plain.mp4")
        let result = try await make("Album.mp4", ["-i", clip.path, "-i", cover.path,
            "-map", "0", "-map", "1", "-c", "copy", "-disposition:v:1", "attached_pic",
            "-metadata", "title=Peel Test"])
        try FileManager.default.removeItem(at: cover)
        try FileManager.default.removeItem(at: clip)
        return result
    }
}

private func expectedCodec(_ format: AudioFormat) -> String {
    switch format {
    case .m4a, .original: "aac"
    case .mp3: "mp3"
    case .wav: "pcm_s16le"
    case .flac: "flac"
    case .alac: "alac"
    case .opus: "opus"
    case .aiff: "pcm_s16be"
    }
}

/// Converts `inputs` and waits until the queue is done.
private func convert(_ inputs: [URL], _ preset: Preset, _ options: OutputOptions = .default)
    async throws -> [ConversionJob] {
    let queue = ConversionQueue(ffmpeg: FFmpeg(tools: tools!))
    let ids = await queue.enqueue(inputs, preset: preset, options: options)
    await queue.waitUntilIdle()
    var jobs: [ConversionJob] = []
    for id in ids { jobs.append(try #require(await queue.job(id))) }
    return jobs
}

@Suite(.enabled(if: canRun, "needs ffmpeg and ffprobe"))
struct IntegrationTests {
    let ffmpeg = FFmpeg(tools: tools!)

    @Test(arguments: AudioFormat.allCases)
    func convertsMP4ToEveryFormat(format: AudioFormat) async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4()

        let job = try #require(try await convert([input], Preset(format: format)).first)

        #expect(job.state == .done)
        let output = try #require(job.output)
        let ext = format.container?.fileExtension ?? "m4a"
        #expect(output.lastPathComponent == "Clip.\(ext)")
        let info = try await ffmpeg.probe(output)
        #expect(info.streams.count == 1, "audio only, no video")
        #expect(info.preferredAudioStream?.codecName == expectedCodec(format))
        #expect(abs((info.duration ?? 0) - 2) < 0.25)
        #expect(Set(try fixtures.contents()) == ["Clip.\(ext)", "Clip.mp4"], "no partial files left")
    }

    @Test(arguments: [Quality.small, .best])
    func qualityLevelsWork(quality: Quality) async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4()
        for format in [AudioFormat.mp3, .m4a, .opus, .flac, .wav] {
            let job = try #require(try await convert([input], Preset(format: format, quality: quality),
                                                     .init(conflictPolicy: .replace)).first)
            #expect(job.state == .done, "\(format) \(quality)")
        }
    }

    @Test func originalCopiesPCMToWAV() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let job = try #require(try await convert([try await fixtures.movPCM()], Preset(format: .original)).first)
        #expect(job.state == .done)
        #expect(job.output?.lastPathComponent == "Camera.wav")
        #expect(try await ffmpeg.probe(job.output!).preferredAudioStream?.codecName == "pcm_s16le")
    }

    @Test func originalCopiesOpusFromMatroska() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let job = try #require(try await convert([try await fixtures.mkvOpus()], Preset(format: .original)).first)
        #expect(job.state == .done)
        #expect(job.output?.lastPathComponent == "Stream.opus")
        #expect(try await ffmpeg.probe(job.output!).preferredAudioStream?.codecName == "opus")
    }

    @Test func picksTheDefaultTrack() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let job = try #require(try await convert([try await fixtures.twoTracks()], Preset(format: .original)).first)
        #expect(job.state == .done)
        #expect(job.output?.lastPathComponent == "Dub.mp3")
    }

    @Test func surroundToMP3IsStereo() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let job = try #require(try await convert([try await fixtures.surround()], Preset(format: .mp3)).first)
        #expect(job.state == .done)
        #expect(try await ffmpeg.probe(job.output!).preferredAudioStream?.channels == 2)
    }

    @Test func keepsTitleAndArtwork() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.withArtwork()
        for format in [AudioFormat.m4a, .mp3, .flac] {
            let job = try #require(try await convert([input], Preset(format: format)).first)
            #expect(job.state == .done, "\(format)")
            let output = try #require(job.output)
            let info = try await ffmpeg.probe(output)
            #expect(info.attachedPicture != nil, "\(format) keeps cover art")
            #expect(info.streams.filter { $0.codecType == "video" && !$0.isAttachedPicture }.isEmpty)
            let tags = try await ProcessRunner.run(tools!.ffprobe, [
                "-v", "error", "-show_entries", "format_tags=title", "-of", "default=nw=1:nk=1", output.path])
            #expect(String(decoding: tags.stdout, as: UTF8.self).contains("Peel Test"), "\(format) keeps title")
        }
    }

    @Test func noAudioFailsClearly() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let job = try #require(try await convert([try await fixtures.silent()], .default).first)
        #expect(job.state == .failed("No audio track"))
        #expect(try fixtures.contents() == ["Silent.mp4"])
    }

    @Test func unreadableFileFails() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let junk = fixtures.folder.appendingPathComponent("junk.mov")
        try Data("not a video".utf8).write(to: junk)
        let job = try #require(try await convert([junk], .default).first)
        guard case .failed(let message) = job.state else {
            Issue.record("expected failure, got \(job.state)"); return
        }
        #expect(message.hasPrefix("Can't read this file"))
    }

    @Test func unicodeAndSpacesInNames() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4("Café – été 1 (final).mp4")
        let job = try #require(try await convert([input], .default).first)
        #expect(job.state == .done)
        #expect(job.output?.lastPathComponent == "Café – été 1 (final).m4a")
    }

    @Test func conflictPolicies() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4()
        _ = try await convert([input], .default)
        let numbered = try #require(try await convert([input], .default).first)
        #expect(numbered.output?.lastPathComponent == "Clip 2.m4a")
        let skipped = try #require(try await convert([input], .default, .init(conflictPolicy: .skip)).first)
        #expect(skipped.state == .skipped)
        let replaced = try #require(try await convert([input], .default, .init(conflictPolicy: .replace)).first)
        #expect(replaced.state == .done)
        #expect(replaced.output?.lastPathComponent == "Clip.m4a")
        #expect(try fixtures.contents() == ["Clip 2.m4a", "Clip.m4a", "Clip.mp4"])
    }

    @Test func sameNamedInputsGetDistinctOutputs() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let a = try await fixtures.mp4("Talk.mp4")
        let b = try await fixtures.movPCM()
        let renamed = fixtures.folder.appendingPathComponent("Talk.mov")
        try FileManager.default.moveItem(at: b, to: renamed)

        let jobs = try await convert([a, renamed], .default)
        #expect(jobs.allSatisfy { $0.state == .done })
        #expect(Set(jobs.compactMap { $0.output?.lastPathComponent }) == ["Talk.m4a", "Talk 2.m4a"])
    }

    @Test func customOutputFolder() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4()
        let music = fixtures.folder.appendingPathComponent("Music", isDirectory: true)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        let job = try #require(try await convert([input], .default, .init(location: .folder(music))).first)
        #expect(job.output?.deletingLastPathComponent().lastPathComponent == "Music")
        #expect(FileManager.default.fileExists(atPath: job.output!.path))
    }

    @Test func readOnlyFolderUsesFallback() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let locked = fixtures.folder.appendingPathComponent("Locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        let input = try await fixtures.mp4()
        let video = locked.appendingPathComponent("Clip.mp4")
        try FileManager.default.moveItem(at: input, to: video)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let fallback = fixtures.folder.appendingPathComponent("Music/Peel", isDirectory: true)
        let job = try #require(try await convert([video], .default, .init(fallbackFolder: fallback)).first)

        #expect(job.state == .done)
        #expect(job.output == fallback.appendingPathComponent("Clip.m4a"))
        #expect(job.usedFallbackFolder)
        #expect(FileManager.default.fileExists(atPath: fallback.appendingPathComponent("Clip.m4a").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: locked.path) == ["Clip.mp4"])
    }

    @Test func writableFolderDoesNotUseFallback() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let fallback = fixtures.folder.appendingPathComponent("Music/Peel", isDirectory: true)
        let job = try #require(try await convert([try await fixtures.mp4()], .default,
                                                 .init(fallbackFolder: fallback)).first)
        #expect(job.output?.deletingLastPathComponent().lastPathComponent == fixtures.folder.lastPathComponent)
        #expect(!job.usedFallbackFolder)
        #expect(!FileManager.default.fileExists(atPath: fallback.path), "fallback is only created when used")
    }

    @Test func progressMovesForwardToOne() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4()
        let plan = try ConversionPlan(input: input, media: try await ffmpeg.probe(input), preset: .default)
        let recorder = ProgressRecorder()
        try await ffmpeg.run(plan, output: fixtures.folder.appendingPathComponent("out.m4a")) {
            await recorder.record($0)
        }
        let values = await recorder.values
        #expect(values.last == 1)
        #expect(values == values.sorted())
    }

    @Test func cancellingRemovesPartialFiles() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let inputs = [try await fixtures.mp4("A.mp4"), try await fixtures.mp4("B.mp4"), try await fixtures.mp4("C.mp4")]
        let queue = ConversionQueue(ffmpeg: ffmpeg, maxConcurrent: 1)
        let ids = await queue.enqueue(inputs, preset: Preset(format: .flac))
        await queue.cancelAll()
        await queue.waitUntilIdle()

        for id in ids { #expect(await queue.job(id)?.state == .cancelled) }
        #expect(try fixtures.contents() == ["A.mp4", "B.mp4", "C.mp4"])

        await queue.remove(ids[0])
        #expect(await queue.jobs.map(\.id) == Array(ids.dropFirst()))
    }

    @Test func removeIgnoresUnfinishedJobs() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let queue = ConversionQueue(ffmpeg: ffmpeg)
        let id = try #require(await queue.enqueue([try await fixtures.mp4()], preset: .default).first)
        await queue.remove(id)
        #expect(await queue.job(id) != nil, "a running job stays")
        await queue.waitUntilIdle()
        await queue.remove(id)
        #expect(await queue.job(id) == nil)
    }

    @Test func publishesUpdates() async throws {
        let fixtures = try Fixtures(); defer { fixtures.remove() }
        let input = try await fixtures.mp4()
        let queue = ConversionQueue(ffmpeg: ffmpeg)
        let updates = await queue.updates()
        await queue.enqueue([input], preset: .default)

        var sawFinished = false
        for await jobs in updates {
            if jobs.first?.state == .done { sawFinished = true; break }
        }
        #expect(sawFinished)
        #expect(await queue.isIdle)
    }
}

private actor ProgressRecorder {
    var values: [Double] = []
    func record(_ value: Double) { values.append(value) }
}
