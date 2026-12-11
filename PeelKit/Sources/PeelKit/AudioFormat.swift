import Foundation

/// The audio formats Peel can produce.
public enum AudioFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case m4a, mp3, wav, flac, alac, opus, aiff
    /// Copy the source audio track as it is, without re-encoding.
    case original

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .m4a: "M4A (AAC)"
        case .mp3: "MP3"
        case .wav: "WAV"
        case .flac: "FLAC"
        case .alac: "ALAC"
        case .opus: "Opus"
        case .aiff: "AIFF"
        case .original: "Original"
        }
    }

    public var isLossless: Bool {
        switch self {
        case .wav, .flac, .alac, .aiff: true
        case .m4a, .mp3, .opus, .original: false
        }
    }

    /// The container this format is written to, or `nil` for `.original`,
    /// whose container depends on the source codec.
    public var container: OutputContainer? {
        switch self {
        case .m4a, .alac: .m4a
        case .mp3: .mp3
        case .wav: .wav
        case .flac: .flac
        case .opus: .opus
        case .aiff: .aiff
        case .original: nil
        }
    }
}

public enum Quality: String, CaseIterable, Codable, Sendable, Identifiable {
    case small, good, best

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .small: "Small"
        case .good: "Good"
        case .best: "Best"
        }
    }
}

/// A file type Peel writes: its extension, the ffmpeg muxer that writes it,
/// and whether it can hold cover art.
public struct OutputContainer: Hashable, Sendable {
    public let fileExtension: String
    public let muxer: String
    public let supportsArtwork: Bool

    public init(fileExtension: String, muxer: String, supportsArtwork: Bool = false) {
        self.fileExtension = fileExtension
        self.muxer = muxer
        self.supportsArtwork = supportsArtwork
    }

    public static let m4a = OutputContainer(fileExtension: "m4a", muxer: "ipod", supportsArtwork: true)
    public static let mp3 = OutputContainer(fileExtension: "mp3", muxer: "mp3", supportsArtwork: true)
    public static let flac = OutputContainer(fileExtension: "flac", muxer: "flac", supportsArtwork: true)
    public static let wav = OutputContainer(fileExtension: "wav", muxer: "wav")
    public static let aiff = OutputContainer(fileExtension: "aiff", muxer: "aiff")
    public static let opus = OutputContainer(fileExtension: "opus", muxer: "opus")
    public static let ogg = OutputContainer(fileExtension: "ogg", muxer: "ogg")
    public static let ac3 = OutputContainer(fileExtension: "ac3", muxer: "ac3")
    public static let eac3 = OutputContainer(fileExtension: "eac3", muxer: "eac3")
    public static let dts = OutputContainer(fileExtension: "dts", muxer: "dts")
    /// Matroska audio: accepts almost any codec, used when nothing better fits.
    public static let mka = OutputContainer(fileExtension: "mka", muxer: "matroska")

    private static let wavPCM: Set<String> = ["pcm_u8", "pcm_s16le", "pcm_s24le", "pcm_s32le", "pcm_f32le", "pcm_f64le"]
    private static let aiffPCM: Set<String> = ["pcm_s8", "pcm_s16be", "pcm_s24be", "pcm_s32be", "pcm_f32be", "pcm_f64be"]

    /// The best container for copying an audio stream of `codec` (an ffprobe `codec_name`) without re-encoding.
    public static func forCopying(codec: String) -> OutputContainer {
        switch codec {
        case "aac", "alac": .m4a
        case "mp3": .mp3
        case "flac": .flac
        case "opus": .opus
        case "vorbis": .ogg
        case "ac3": .ac3
        case "eac3": .eac3
        case "dts": .dts
        case _ where wavPCM.contains(codec): .wav
        case _ where aiffPCM.contains(codec): .aiff
        default: .mka
        }
    }
}
