import Foundation

/// The user's choice of what to produce.
public struct Preset: Codable, Hashable, Sendable {
    public var format: AudioFormat
    public var quality: Quality
    /// Copy title, artist and similar tags, and cover art when the format can hold it.
    public var keepMetadata: Bool

    public init(format: AudioFormat, quality: Quality = .good, keepMetadata: Bool = true) {
        self.format = format
        self.quality = quality
        self.keepMetadata = keepMetadata
    }

    public static let `default` = Preset(format: .m4a)

    /// ffmpeg encoder arguments for this format and quality.
    var codecArguments: [String] {
        switch format {
        case .m4a:
            ["-c:a", "aac", "-b:a", pick("128k", "256k", "320k")]
        case .mp3:
            ["-c:a", "libmp3lame"] + pick(["-q:a", "5"], ["-q:a", "2"], ["-b:a", "320k"])
        case .opus:
            ["-c:a", "libopus", "-b:a", pick("64k", "128k", "192k")]
        case .flac:
            // Lossless either way: "small" only spends more time compressing.
            ["-c:a", "flac", "-compression_level", pick("8", "5", "5")]
        case .alac:
            ["-c:a", "alac"]
        case .wav:
            ["-c:a", pick("pcm_s16le", "pcm_s16le", "pcm_s24le")]
        case .aiff:
            ["-c:a", pick("pcm_s16be", "pcm_s16be", "pcm_s24be")]
        case .original:
            ["-c:a", "copy"]
        }
    }

    private func pick<T>(_ small: T, _ good: T, _ best: T) -> T {
        switch quality {
        case .small: small
        case .good: good
        case .best: best
        }
    }
}

/// Everything needed to run one conversion, decided from the probed input.
public struct ConversionPlan: Sendable, Equatable {
    public let input: URL
    public let preset: Preset
    public let audioStream: MediaInfo.Stream
    /// Cover art stream to carry over, if any.
    public let artworkStreamIndex: Int?
    public let container: OutputContainer
    public let duration: Double?

    public init(input: URL, media: MediaInfo, preset: Preset) throws {
        guard let audio = media.preferredAudioStream else { throw PeelError.noAudioTrack }
        let container = preset.format.container ?? .forCopying(codec: audio.codecName)
        self.input = input
        self.preset = preset
        self.audioStream = audio
        self.container = container
        self.duration = media.duration
        if preset.keepMetadata, container.supportsArtwork, let art = media.attachedPicture {
            self.artworkStreamIndex = art.index
        } else {
            self.artworkStreamIndex = nil
        }
    }

    /// The full ffmpeg argument list. `output` may have any name: the muxer is given explicitly.
    public func arguments(output: URL) -> [String] {
        var args = ["-hide_banner", "-nostdin", "-loglevel", "error", "-y",
                    "-i", input.path,
                    "-map", "0:\(audioStream.index)"]
        if let artworkStreamIndex {
            args += ["-map", "0:\(artworkStreamIndex)"]
        }
        args += preset.codecArguments
        if preset.format == .mp3, let channels = audioStream.channels, channels > 2 {
            args += ["-ac", "2"]  // LAME encodes at most two channels.
        }
        if artworkStreamIndex != nil {
            args += ["-c:v", "copy", "-disposition:v:0", "attached_pic"]
        }
        if preset.keepMetadata {
            args += ["-map_metadata", "0"]
        } else {
            args += ["-map_metadata", "-1", "-map_chapters", "-1"]
        }
        if container == .mp3 {
            args += ["-id3v2_version", "3"]
        }
        args += ["-progress", "pipe:1", "-nostats",
                 "-f", container.muxer, output.path]
        return args
    }
}

public enum PeelError: Error, LocalizedError, Equatable, Sendable {
    case ffmpegNotFound
    case unreadable(String)
    case noAudioTrack
    case conversionFailed(String)
    case outputExists(String)

    public var errorDescription: String? {
        switch self {
        case .ffmpegNotFound: "ffmpeg is missing"
        case .unreadable(let detail): detail.isEmpty ? "Can't read this file" : "Can't read this file: \(detail)"
        case .noAudioTrack: "No audio track"
        case .conversionFailed(let detail): detail.isEmpty ? "Conversion failed" : detail
        case .outputExists(let name): "“\(name)” already exists"
        }
    }
}
