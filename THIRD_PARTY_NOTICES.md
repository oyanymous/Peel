# Third-party notices

Peel's own code is under the [MIT License](LICENSE). Release builds of Peel also include the programs below. They are separate executables in `Peel.app/Contents/Helpers/`, which Peel runs as subprocesses. Peel does not link to them.

| Component | Version | License | Source |
|---|---|---|---|
| FFmpeg (`ffmpeg`, `ffprobe`) | 8.0 | [LGPL 2.1 or later](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html) | https://ffmpeg.org/releases/ |
| LAME (MP3 encoder, linked into FFmpeg) | 3.100 | [LGPL 2.0 or later](https://www.gnu.org/licenses/old-licenses/lgpl-2.0.html) | https://lame.sourceforge.io |
| Opus (Opus encoder, linked into FFmpeg) | 1.5.2 | [BSD 3-Clause](https://opus-codec.org/license/) | https://opus-codec.org/downloads/ |

FFmpeg is built without `--enable-gpl` and `--enable-nonfree`, so the whole build is under the LGPL. The exact configuration, including the source download addresses, is in [`scripts/build-ffmpeg.sh`](scripts/build-ffmpeg.sh). Running that script rebuilds the same binaries from the unmodified upstream source. You may replace the bundled binaries with your own build.

FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project.
