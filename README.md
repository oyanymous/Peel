<div align="center">

# Peel

**Peel the audio off any video.**

A small macOS menu bar app that turns video files into audio files.
No Dock icon, no accounts, no tracking. It works entirely offline.

[![CI](https://github.com/oyanymous/Peel/actions/workflows/ci.yml/badge.svg)](https://github.com/oyanymous/Peel/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey.svg)

<img src="docs/screenshot.png" width="280" alt="Peel's window: a drop zone, a format menu, Settings and Quit">

</div>

## Features

- **Drag and drop**: drop videos on the menu bar icon or into Peel's window.
- **Finder Quick Action**: select videos, right-click, then **Quick Actions → Extract Audio**. Also available under **Services** and **Open With**.
- **Formats**: M4A (AAC), MP3, WAV, FLAC, ALAC, Opus and AIFF, or keep the original audio track without re-encoding.
- **Sensible defaults**: M4A at 256 kbps, saved next to the original (`Movie.mov` → `Movie.m4a`).
- **Keeps metadata**: title, artist and cover art carry over.
- **Batch conversion**: progress for each file, shown in the window and on the menu bar icon.
- **Settings**: output folder, what to do if the file exists, quality, launch at login and notifications.

## Requirements

- macOS 14 Sonoma or later
- Apple silicon or Intel

## Install

> [!NOTE]
> There is no signed release yet. Until there is, build Peel from source as described below.

## Build from source

You need Xcode 26 or later.

```bash
git clone https://github.com/oyanymous/Peel.git
cd Peel
```

Peel runs `ffmpeg` and `ffprobe` to do the conversion, and bundles a copy built under the LGPL. Build it once (about 10 minutes):

```bash
brew install pkg-config nasm
scripts/build-ffmpeg.sh
```

Then build Peel and install it to `/Applications`:

```bash
scripts/install.sh
```

Or open `Peel.xcodeproj` in Xcode and run the **Peel** scheme. Debug builds work without the bundled ffmpeg: they fall back to Homebrew's (`brew install ffmpeg`). Release builds refuse to build without it, and never use Homebrew's, which is a GPL build.

### Running the tests

```bash
cd PeelKit && swift test
```

The integration tests use Homebrew's ffmpeg. To test the bundled one instead:

```bash
PEEL_FFMPEG_DIR="$PWD/Resources/Helpers" swift test --package-path PeelKit
```

## Project layout

| Path | What it is |
|---|---|
| `App/` | The menu bar app (SwiftUI and AppKit) |
| `ExtractAudio/` | The Finder Quick Action extension. It hands files to the app. |
| `PeelKit/` | Swift package with the conversion logic: ffmpeg arguments, the queue, output naming. Has tests. |
| `Config/` | Info.plist and entitlements for the extension |
| `scripts/` | Build and bundle ffmpeg, install, check commit messages, make the icon |
| `docs/` | Design notes and screenshots |

## Contributing

Bug reports, ideas and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first.
To report a security problem, see [SECURITY.md](SECURITY.md).

## Privacy

Peel makes no network connections and collects no data. Files are converted on your Mac and never leave it.

## License

Peel is released under the [MIT License](LICENSE).

It runs [FFmpeg](https://ffmpeg.org) as a separate program, built under the LGPL 2.1 with [LAME](https://lame.sourceforge.io) and [Opus](https://opus-codec.org). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
