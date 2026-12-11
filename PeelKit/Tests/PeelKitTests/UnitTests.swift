import Foundation
import Testing
@testable import PeelKit

private let input = URL(fileURLWithPath: "/Videos/Movie.mov")

private func media(audio codec: String = "aac", channels: Int = 2, artwork: Bool = false) -> MediaInfo {
    var streams = [
        MediaInfo.Stream(index: 0, codecType: "video", codecName: "h264", isDefault: true),
        MediaInfo.Stream(index: 1, codecType: "audio", codecName: codec, channels: channels, isDefault: true),
    ]
    if artwork {
        streams.append(.init(index: 2, codecType: "video", codecName: "mjpeg", isAttachedPicture: true))
    }
    return MediaInfo(duration: 10, streams: streams)
}

@Suite struct PresetTests {
    @Test(arguments: [
        (AudioFormat.m4a, "aac"), (.mp3, "libmp3lame"), (.wav, "pcm_s16le"), (.flac, "flac"),
        (.alac, "alac"), (.opus, "libopus"), (.aiff, "pcm_s16be"), (.original, "copy"),
    ])
    func encoderPerFormat(format: AudioFormat, encoder: String) throws {
        let plan = try ConversionPlan(input: input, media: media(), preset: Preset(format: format))
        let args = plan.arguments(output: URL(fileURLWithPath: "/out/x"))
        let codecIndex = try #require(args.firstIndex(of: "-c:a"))
        #expect(args[codecIndex + 1] == encoder)
        #expect(args.contains("-map") && args.contains("0:1"))
        #expect(!args.contains("0:0"), "the video stream must never be mapped")
        #expect(Array(args.suffix(3)) == ["-f", plan.container.muxer, "/out/x"])
    }

    @Test func qualityChangesBitrate() {
        let small = Preset(format: .m4a, quality: .small).codecArguments
        let best = Preset(format: .m4a, quality: .best).codecArguments
        #expect(small.contains("128k"))
        #expect(best.contains("320k"))
        #expect(Preset(format: .wav, quality: .best).codecArguments.contains("pcm_s24le"))
    }

    @Test func mp3DownmixesSurround() throws {
        let surround = try ConversionPlan(input: input, media: media(channels: 6), preset: Preset(format: .mp3))
        #expect(surround.arguments(output: input).contains("-ac"))
        let stereo = try ConversionPlan(input: input, media: media(channels: 2), preset: Preset(format: .mp3))
        #expect(!stereo.arguments(output: input).contains("-ac"))
    }

    @Test func artworkOnlyWhenWantedAndSupported() throws {
        let m4a = try ConversionPlan(input: input, media: media(artwork: true), preset: Preset(format: .m4a))
        #expect(m4a.artworkStreamIndex == 2)
        #expect(m4a.arguments(output: input).contains("attached_pic"))

        let wav = try ConversionPlan(input: input, media: media(artwork: true), preset: Preset(format: .wav))
        #expect(wav.artworkStreamIndex == nil)

        let noTags = try ConversionPlan(input: input, media: media(artwork: true),
                                        preset: Preset(format: .m4a, keepMetadata: false))
        #expect(noTags.artworkStreamIndex == nil)
        #expect(noTags.arguments(output: input).contains("-map_metadata"))
    }

    @Test func noAudioThrows() {
        let silent = MediaInfo(duration: 3, streams: [.init(index: 0, codecType: "video", codecName: "h264")])
        #expect(throws: PeelError.noAudioTrack) {
            try ConversionPlan(input: input, media: silent, preset: .default)
        }
    }

    @Test(arguments: [
        ("aac", "m4a"), ("alac", "m4a"), ("mp3", "mp3"), ("opus", "opus"), ("vorbis", "ogg"),
        ("flac", "flac"), ("pcm_s16le", "wav"), ("pcm_s24be", "aiff"), ("ac3", "ac3"),
        ("eac3", "eac3"), ("wmav2", "mka"), ("pcm_bluray", "mka"),
    ])
    func originalPicksContainer(codec: String, ext: String) {
        #expect(OutputContainer.forCopying(codec: codec).fileExtension == ext)
    }
}

@Suite struct MediaInfoTests {
    @Test func decodesFFprobeJSON() throws {
        let json = """
        {"streams":[
          {"index":0,"codec_name":"h264","codec_type":"video","disposition":{"default":1,"attached_pic":0}},
          {"index":1,"codec_name":"aac","codec_type":"audio","channels":2,"disposition":{"default":0,"attached_pic":0}},
          {"index":2,"codec_name":"mp3","codec_type":"audio","channels":1,"disposition":{"default":1,"attached_pic":0}},
          {"index":3,"codec_name":"mjpeg","codec_type":"video","disposition":{"default":0,"attached_pic":1}}
        ],"format":{"duration":"12.480000"}}
        """
        let info = try MediaInfo(ffprobeJSON: Data(json.utf8))
        #expect(info.duration == 12.48)
        #expect(info.audioStreams.count == 2)
        #expect(info.preferredAudioStream?.index == 2)
        #expect(info.attachedPicture?.index == 3)
    }

    @Test func fallsBackToStreamDuration() throws {
        let json = #"{"streams":[{"index":0,"codec_type":"audio","codec_name":"aac","duration":"4.5"}],"format":{}}"#
        #expect(try MediaInfo(ffprobeJSON: Data(json.utf8)).duration == 4.5)
    }
}

@Suite struct ProgressParserTests {
    @Test func reportsForwardProgressThenEnd() {
        var parser = ProgressParser(duration: 10)
        #expect(parser.consume("frame=0") == nil)
        #expect(parser.consume("out_time_us=2500000") == 0.25)
        #expect(parser.consume("out_time_ms=2500000") == nil, "only out_time_us is read")
        #expect(parser.consume("out_time_us=1000000") == nil, "never goes backwards")
        #expect(parser.consume("out_time_us=N/A") == nil)
        #expect(parser.consume("out_time_us=99000000") == 0.99, "held below 1 until the end")
        #expect(parser.consume("progress=continue") == nil)
        #expect(parser.consume("progress=end") == 1)
        #expect(parser.consume("progress=end") == nil)
    }

    @Test func unknownDurationOnlyReportsEnd() {
        var parser = ProgressParser(duration: nil)
        #expect(parser.consume("out_time_us=5000000") == nil)
        #expect(parser.consume("progress=end") == 1)
    }
}

@Suite struct OutputNamingTests {
    let video = URL(fileURLWithPath: "/Videos/Trip.2024.mov")

    func destination(_ options: OutputOptions = .default, existing: Set<String> = [],
                     reserved: Set<String> = [], input: URL? = nil, container: OutputContainer = .m4a) -> String? {
        OutputNaming.destination(for: input ?? video, container: container, options: options,
                                 reserved: reserved, exists: { existing.contains($0.path) })?.path
    }

    @Test func sameFolderKeepsDotsInName() {
        #expect(destination() == "/Videos/Trip.2024.m4a")
    }

    @Test func customFolder() {
        let options = OutputOptions(location: .folder(URL(fileURLWithPath: "/Music")))
        #expect(destination(options) == "/Music/Trip.2024.m4a")
    }

    @Test func addNumberFindsFreeName() {
        let existing: Set = ["/Videos/Trip.2024.m4a", "/Videos/Trip.2024 2.m4a"]
        #expect(destination(existing: existing) == "/Videos/Trip.2024 3.m4a")
    }

    @Test func replaceAndSkip() {
        let existing: Set = ["/Videos/Trip.2024.m4a"]
        #expect(destination(.init(conflictPolicy: .replace), existing: existing) == "/Videos/Trip.2024.m4a")
        #expect(destination(.init(conflictPolicy: .skip), existing: existing) == nil)
    }

    @Test func neverOverwritesTheSourceOrAnotherJob() {
        let song = URL(fileURLWithPath: "/Music/Song.mp3")
        #expect(destination(.init(conflictPolicy: .replace), existing: [song.path], input: song, container: .mp3)
                == "/Music/Song 2.mp3")
        #expect(destination(.init(conflictPolicy: .replace), reserved: ["/Videos/Trip.2024.m4a"])
                == "/Videos/Trip.2024 2.m4a")
    }

    @Test func fallsBackWhenFolderUnusable() {
        let fallback = URL(fileURLWithPath: "/Users/me/Music/Peel")
        let options = OutputOptions(fallbackFolder: fallback)
        func destination(usable: Bool) -> String? {
            OutputNaming.destination(for: video, container: .m4a, options: options,
                                     exists: { _ in false }, isUsableFolder: { _ in usable })?.path
        }
        #expect(destination(usable: true) == "/Videos/Trip.2024.m4a")
        #expect(destination(usable: false) == "/Users/me/Music/Peel/Trip.2024.m4a")

        let custom = OutputOptions(location: .folder(URL(fileURLWithPath: "/Volumes/Gone")), fallbackFolder: fallback)
        #expect(OutputNaming.outputFolder(for: video, options: custom, isUsableFolder: { $0.path != "/Volumes/Gone" })
                == fallback)
    }

    @Test func noFallbackKeepsChosenFolder() {
        let path = OutputNaming.destination(for: video, container: .m4a, options: .default,
                                            exists: { _ in false }, isUsableFolder: { _ in false })?.path
        #expect(path == "/Videos/Trip.2024.m4a")
    }

    @Test func temporaryFileIsHiddenSibling() {
        let temp = OutputNaming.temporaryURL(for: URL(fileURLWithPath: "/Videos/Trip.m4a"))
        #expect(temp.deletingLastPathComponent().path == "/Videos")
        #expect(temp.lastPathComponent.hasPrefix(".Trip.m4a.peel-"))
    }
}

@Suite struct ProcessRunnerTests {
    @Test func capturesOutputAndStatus() async throws {
        let result = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sh"),
                                                 ["-c", "echo one; echo two; echo oops >&2; exit 3"])
        #expect(result.status == 3)
        #expect(String(decoding: result.stdout, as: UTF8.self) == "one\ntwo\n")
        #expect(result.stderr == "oops\n")
    }

    /// Short processes must not wait for long, quiet ones running at the same time
    /// (which happened when each pipe read blocked a shared thread).
    @Test func concurrentProcessesDoNotShareOutput() async throws {
        let sleeper = Task {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<8 {
                    group.addTask { _ = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["5"]) }
                }
                try await group.waitForAll()
            }
        }
        defer { sleeper.cancel() }
        let start = Date()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<40 {
                group.addTask { _ = try await ProcessRunner.run(URL(fileURLWithPath: "/bin/echo"), ["hi"]) }
            }
            try await group.waitForAll()
        }
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test func cancellationTerminatesTheProcess() async throws {
        let start = Date()
        let task = Task {
            try await ProcessRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["30"])
        }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(Date().timeIntervalSince(start) < 5)
    }
}
