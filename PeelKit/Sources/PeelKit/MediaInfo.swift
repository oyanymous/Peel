import Foundation

/// What ffprobe reports about an input file.
public struct MediaInfo: Sendable, Equatable {
    public struct Stream: Sendable, Equatable {
        public var index: Int
        public var codecType: String
        public var codecName: String
        public var channels: Int?
        public var isDefault: Bool
        public var isAttachedPicture: Bool

        public init(index: Int, codecType: String, codecName: String, channels: Int? = nil,
                    isDefault: Bool = false, isAttachedPicture: Bool = false) {
            self.index = index
            self.codecType = codecType
            self.codecName = codecName
            self.channels = channels
            self.isDefault = isDefault
            self.isAttachedPicture = isAttachedPicture
        }
    }

    /// Duration in seconds, if known.
    public var duration: Double?
    public var streams: [Stream]

    public init(duration: Double?, streams: [Stream]) {
        self.duration = duration
        self.streams = streams
    }

    public var audioStreams: [Stream] { streams.filter { $0.codecType == "audio" } }

    /// The track to extract: the one marked default, else the first.
    public var preferredAudioStream: Stream? {
        audioStreams.first(where: \.isDefault) ?? audioStreams.first
    }

    /// Embedded cover art, if any. Never the video itself.
    public var attachedPicture: Stream? {
        streams.first { $0.codecType == "video" && $0.isAttachedPicture }
    }
}

extension MediaInfo {
    /// Parses the output of `ffprobe -print_format json -show_format -show_streams`.
    public init(ffprobeJSON data: Data) throws {
        let probe = try JSONDecoder().decode(Probe.self, from: data)
        let streams = (probe.streams ?? []).map { s in
            Stream(index: s.index,
                   codecType: s.codec_type ?? "unknown",
                   codecName: s.codec_name ?? "unknown",
                   channels: s.channels,
                   isDefault: s.disposition?.default == 1,
                   isAttachedPicture: s.disposition?.attached_pic == 1)
        }
        let formatDuration = probe.format?.duration.flatMap(Double.init)
        let streamDuration = probe.streams?.compactMap { $0.duration.flatMap(Double.init) }.max()
        self.init(duration: formatDuration ?? streamDuration, streams: streams)
    }

    private struct Probe: Decodable {
        struct Disposition: Decodable {
            var `default`: Int?
            var attached_pic: Int?
        }
        struct ProbeStream: Decodable {
            var index: Int
            var codec_type: String?
            var codec_name: String?
            var channels: Int?
            var duration: String?
            var disposition: Disposition?
        }
        struct Format: Decodable {
            var duration: String?
        }
        var streams: [ProbeStream]?
        var format: Format?
    }
}
