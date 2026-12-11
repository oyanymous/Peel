import Foundation

public enum ConflictPolicy: String, CaseIterable, Codable, Sendable {
    /// `Movie.m4a` exists → write `Movie 2.m4a`.
    case addNumber
    case replace
    case skip
}

public enum OutputLocation: Codable, Hashable, Sendable {
    case sameFolder
    case folder(URL)
}

public struct OutputOptions: Codable, Hashable, Sendable {
    public var location: OutputLocation
    public var conflictPolicy: ConflictPolicy
    /// Used when the chosen folder is missing or read-only (a locked volume, a deleted folder).
    /// Created on first use.
    public var fallbackFolder: URL?

    public init(location: OutputLocation = .sameFolder, conflictPolicy: ConflictPolicy = .addNumber,
                fallbackFolder: URL? = nil) {
        self.location = location
        self.conflictPolicy = conflictPolicy
        self.fallbackFolder = fallbackFolder
    }

    public static let `default` = OutputOptions()
}

public enum OutputNaming {
    /// Where to write the audio for `input`, or `nil` when it should be skipped.
    ///
    /// - Parameter reserved: standardized paths that other running jobs are about to write.
    /// - Parameter exists: file existence check, replaceable for tests.
    /// - Parameter isUsableFolder: whether a folder exists and is writable, replaceable for tests.
    public static func destination(
        for input: URL,
        container: OutputContainer,
        options: OutputOptions,
        reserved: Set<String> = [],
        exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) },
        isUsableFolder: (URL) -> Bool = isUsableFolder
    ) -> URL? {
        let folder = outputFolder(for: input, options: options, isUsableFolder: isUsableFolder)
        let base = input.deletingPathExtension().lastPathComponent
        let ext = container.fileExtension
        func candidate(_ n: Int) -> URL {
            folder.appendingPathComponent(n == 1 ? "\(base).\(ext)" : "\(base) \(n).\(ext)")
        }
        let inputPath = input.standardizedFileURL.path
        // Never overwrite the source or another job's output, whatever the policy.
        func isProtected(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            return path == inputPath || reserved.contains(path)
        }

        let first = candidate(1)
        if !isProtected(first) && !exists(first) { return first }

        switch options.conflictPolicy {
        case .skip:
            return nil
        case .replace where !isProtected(first):
            return first
        case .replace, .addNumber:
            var n = 2
            while isProtected(candidate(n)) || exists(candidate(n)) { n += 1 }
            return candidate(n)
        }
    }

    /// The folder the audio for `input` goes to: the chosen one, or the fallback if that can't be written.
    public static func outputFolder(
        for input: URL,
        options: OutputOptions,
        isUsableFolder: (URL) -> Bool = isUsableFolder
    ) -> URL {
        let chosen: URL = switch options.location {
        case .sameFolder: input.deletingLastPathComponent()
        case .folder(let url): url
        }
        if let fallback = options.fallbackFolder, !isUsableFolder(chosen) {
            return fallback
        }
        return chosen
    }

    /// An existing, writable folder.
    public static func isUsableFolder(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
            && isFolder.boolValue
            && FileManager.default.isWritableFile(atPath: url.path)
    }

    /// A hidden file next to `destination` to encode into, renamed once ffmpeg succeeds.
    public static func temporaryURL(for destination: URL) -> URL {
        let token = UUID().uuidString.prefix(8)
        return destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).peel-\(token)")
    }
}
