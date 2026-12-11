# Peel — Plan

*Working name. Peel the audio off any video.*

A small macOS menu bar utility that turns video files into audio files. It uses Swift, SwiftUI and a bundled `ffmpeg`. Like Rectangle, it stays out of the way: no Dock icon, one tiny popover, a short Settings window, and it works from Finder without opening the app at all.

---

## 1. Principles (borrowed from Rectangle)

| Rectangle does | Peel does |
|---|---|
| Lives in the menu bar, no Dock icon (`LSUIElement`) | Same |
| One job, done instantly | Video in, audio out. Nothing else. |
| Settings is a small window with a few tabs and sensible defaults | Two tabs: **General** and **Format** |
| Keyboard-first, global shortcuts | Optional global shortcut: "Convert Finder selection" |
| Free, open source, notarized, Sparkle updates, Homebrew cask | Same distribution model |
| No onboarding, no accounts, no analytics | Same |

**Design rules**
- The defaults must be right, so most people never open Settings. Default: **M4A (AAC 256 kbps), saved next to the original**.
- No colours except the system accent. SF Symbols only. System font only.
- At most one line of text per state. No dialogs during a conversion.
- Every feature must also work from the Finder Quick Action.

---

## 2. User flows

1. **Finder Quick Action (the main path)**
   Select one or more videos → right-click → **Quick Actions → Extract Audio** (also in the Finder Preview pane and Touch Bar).
   Files appear next to the originals: `Movie.mov` → `Movie.m4a`. A single notification appears when they are done.
2. **Drag and drop**
   Drop files on the menu bar icon or into the popover.
3. **Popover**
   Click the icon → popover with a drop zone, a format menu and the list of running jobs.
4. **Global shortcut (v1.1)**
   For example ⌃⌥⌘A converts the current Finder selection.

---

## 3. UI

### Menu bar popover (`MenuBarExtra`, `.window` style, 280 pt wide)

```
┌──────────────────────────────┐
│                              │
│      ↓  Drop videos here     │   ← dashed rounded rect, 96 pt tall
│                              │
├──────────────────────────────┤
│ Format            M4A  ⌄     │   ← Menu picker, one row
├──────────────────────────────┤
│ Interview.mov     ▬▬▬▬▬▭ 72% │   ← 2 pt progress line, no buttons
│ Lecture.mkv            ✓     │   ← click opens it in Finder
├──────────────────────────────┤
│ Settings…              Quit  │
└──────────────────────────────┘
```

- Empty state: only the drop zone and the format row.
- Finished jobs fade out of the list after 10 s.
- Errors show a single line, for example "No audio track". Hover shows the details.
- While a conversion runs, the menu bar icon (`waveform`) shows a thin progress ring.

### Settings window (`Settings` scene, about 420 × 260 pt)

**General**
- Launch at login (`SMAppService.mainApp`)
- Save to: *Same folder as video* / *Choose folder…*
- If the file exists: *Add number* / *Replace* / *Skip*
- Show notification when done
- Shortcut: [recorder] (v1.1)
- Check for updates automatically

**Format**
- Format: MP3 · M4A (AAC) · WAV · FLAC · ALAC · Opus · AIFF · **Original (no re-encode)**
- Quality: segmented *Small / Good / Best* (mapped to a bitrate or compression level per codec)
- Keep metadata (title and artwork) ☑

That is all. No advanced ffmpeg flags in the UI.

---

## 4. Architecture

```
Peel.app  (not sandboxed, Developer ID, hardened runtime)
├── Contents/MacOS/Peel                ← SwiftUI app (MenuBarExtra + Settings)
├── Contents/Helpers/ffmpeg            ← static universal binary
├── Contents/Helpers/ffprobe
├── Contents/Frameworks/PeelKit.framework
└── Contents/PlugIns/ExtractAudio.appex ← Finder Quick Action (sandboxed)
```

### Targets
| Target | Role |
|---|---|
| **Peel** (app) | UI, conversion queue, notifications, Sparkle, URL scheme handler |
| **PeelKit** (framework) | `ConversionJob`, `FFmpegRunner`, `Preset`, settings model. Shared by the app and the extension. |
| **ExtractAudio** (Action Extension) | Receives the Finder selection and hands it to the app |
| **PeelKitTests** | Unit and integration tests |

### Core types (PeelKit)
```swift
enum AudioFormat: String, CaseIterable, Codable { case mp3, m4a, wav, flac, alac, opus, aiff, original }
enum Quality: String, CaseIterable, Codable { case small, good, best }

struct Preset { let format: AudioFormat; let quality: Quality; let keepMetadata: Bool
    func ffmpegArguments(input: URL, output: URL, sourceCodec: String?) -> [String] }

struct ConversionJob: Identifiable { let id: UUID; let input: URL; var output: URL
    var state: State   // .queued, .running(progress: Double), .done, .failed(String)
}

actor ConversionQueue {          // runs up to N jobs at once (N = active CPU cores / 2)
    func enqueue(_ urls: [URL], preset: Preset)
    var updates: AsyncStream<[ConversionJob]>
}

struct FFmpegRunner {            // wraps Foundation.Process
    func probe(_ url: URL) async throws -> MediaInfo        // ffprobe -of json
    func run(_ args: [String], duration: Double) -> AsyncThrowingStream<Double, Error>
}
```

- `@Observable final class AppModel` connects the queue to SwiftUI on the main actor.
- Settings are stored with `@AppStorage` in a shared App Group `UserDefaults` suite, so the extension can read them too.

### ffmpeg invocation
```
ffmpeg -hide_banner -nostdin -y -i IN -vn -map 0:a:0 -map_metadata 0 \
       <codec args> -progress pipe:1 -nostats OUT
```
| Format | Codec arguments (Good) |
|---|---|
| MP3 | `-c:a libmp3lame -q:a 2` (Small `-q:a 5`, Best `-b:a 320k`) |
| M4A | `-c:a aac -b:a 256k` (Small 128k, Best 320k) |
| Opus | `-c:a libopus -b:a 128k` |
| FLAC | `-c:a flac -compression_level 5` |
| ALAC | `-c:a alac` (in .m4a) |
| WAV / AIFF | `-c:a pcm_s16le` / `pcm_s16be` (Best = 24-bit) |
| Original | `-c:a copy`. The extension is chosen from the source codec (aac→m4a, mp3→mp3, opus→ogg, and so on) |

- **Progress**: read the `out_time_us=` lines from stdout and divide by the duration from `ffprobe`.
- **Cancellation**: `Task` cancellation sends `terminate()` to the process and deletes the partial file.
- **Write safely**: encode to `Movie.m4a.partial`, then rename it when ffmpeg finishes successfully.
- **Artwork**: if `keepMetadata` is on and the video has an attached picture, map it with `-map 0:v? -c:v copy -disposition:v attached_pic` (M4A, MP3 and FLAC only).

### Bundling ffmpeg
- Build a static **LGPL** ffmpeg (no `--enable-gpl`, no `nonfree`) for arm64 and x86_64, then combine them with `lipo`. Enable only what is needed: the demuxers for common video containers, the native `aac`, `libmp3lame`, `libopus`, `flac`, `alac` and `pcm` encoders. A build script (`scripts/build-ffmpeg.sh`) pins the version so builds are reproducible.
- Sign both helpers with Developer ID and the hardened runtime, and notarize them with the app.
- Ship the ffmpeg licence and a source link in *About*.

---

## 5. Finder Quick Action

**Approach**: an **Action Extension** (`NSExtensionPointIdentifier = com.apple.ui-services`).

Info.plist keys:
- `NSExtensionServiceRoleType = NSExtensionServiceRoleTypeEditor`
- `NSExtensionServiceAllowsFinderPreviewItem = YES`
- `NSExtensionServiceAllowsTouchBarItem = YES`
- `NSExtensionServiceFinderPreviewLabel = "Extract Audio"`
- `NSExtensionServiceFinderPreviewIconName = waveform` (template image)
- `NSExtensionActivationRule`: a predicate that matches `public.movie` / `public.audiovisual-content` attachments, with a count of 1 or more

**Handoff**: extensions must be sandboxed, and the sandbox makes running ffmpeg on the user's files fragile. So the extension does no work itself:
1. Collect the file URLs from `extensionContext.inputItems`.
2. Open them with the main app through `NSWorkspace.shared.open(urls, withApplicationAt: peelAppURL, configuration:)`. The app receives them in `application(_:open:)` and converts them with the saved preset.
3. Call `completeRequest` straight away. No UI appears.

Fallback, if the handoff misbehaves on a given macOS version: also register an **NSServices** entry (`NSSendFileTypes = public.movie`) in the main app. It appears under right-click → Services and lets us bind a shortcut in System Settings.

Later option: an **App Intent** (`ExtractAudioIntent`) so the action appears in Shortcuts and Spotlight, and can be used as a Finder Quick Action through Shortcuts.

---

## 6. Project setup

- Xcode 16+, Swift 6 language mode, **minimum macOS 14 Sonoma** (for `@Observable`, the `MenuBarExtra` window style and `SMAppService`).
- Dependencies (SPM): **Sparkle** (updates) and **KeyboardShortcuts** by sindresorhus (shortcut recorder, v1.1). Nothing else.
- Main app: `LSUIElement = YES`, Hardened Runtime, **not sandboxed**. Like Rectangle, it ships outside the Mac App Store, which keeps the ffmpeg subprocess simple.
- The App Group `group.<team>.peel` holds shared settings.
- The custom URL scheme `peel://` (for Shortcuts and scripts) is optional.

```
Peel/
├── Peel.xcodeproj
├── App/            PeelApp.swift, AppModel.swift, MenuView.swift, DropZone.swift,
│                   JobRow.swift, SettingsView.swift, AppDelegate.swift
├── PeelKit/        AudioFormat.swift, Preset.swift, FFmpegRunner.swift,
│                   ConversionQueue.swift, MediaInfo.swift, OutputNaming.swift
├── ExtractAudio/   ActionRequestHandler.swift, Info.plist
├── Resources/      ffmpeg, ffprobe, Assets.xcassets, LICENSES/
├── scripts/        build-ffmpeg.sh, release.sh (archive → notarize → DMG → appcast)
└── Tests/
```

---

## 7. Milestones

| # | Milestone | Done when |
|---|---|---|
| 1 | **Engine** | `PeelKit` converts a file through every preset from a unit test. Progress and cancellation work. |
| 2 | **Menu bar app** | Popover with drop zone, format menu and job list. Drag onto the icon works. Notifications work. |
| 3 | **Quick Action** | Right-click → Quick Actions → Extract Audio converts several selected files while the app is closed. |
| 4 | **Settings** | Both tabs, launch at login, output folder, conflict policy. |
| 5 | **Polish** | Menu bar progress ring, error messages, VoiceOver labels, light and dark mode. |
| 6 | **Ship 1.0** | Signed, notarized DMG, Sparkle appcast, Homebrew cask, README with one GIF. |
| 7 | **1.1** | Global shortcut for the Finder selection, App Intent, trimming by start and end time (maybe). |

---

## 8. Testing

- **Unit**: the argument builder for each format and quality, output naming and conflict handling, and progress parsing (from recorded `-progress` output).
- **Integration**: short fixture clips (`.mp4` H.264+AAC, `.mov` ProRes+PCM, `.mkv` VP9+Opus, `.webm`, a video with no audio, a video with 2 audio tracks, a filename with Unicode and spaces). Each must convert, and the result is checked with ffprobe.
- **Manual**: Quick Action on 20 files at once, on a read-only volume, on iCloud placeholder files, on Intel and Apple silicon, on macOS 14, 15 and 26.

---

## 9. Risks

| Risk | Mitigation |
|---|---|
| ffmpeg licensing | LGPL-only build, ffmpeg as a separate executable, licence and source link shipped |
| Quick Action handoff blocked or flaky on some macOS versions | NSServices fallback, then the App Intent |
| Gatekeeper rejects the bundled binary | Sign the helpers inside-out with the hardened runtime, and notarize the whole bundle |
| Output folder not writable | Fall back to `~/Music/Peel` and say so in the job row |
| App size (ffmpeg about 20–30 MB) | Minimal build with only the needed components, then `strip` |
