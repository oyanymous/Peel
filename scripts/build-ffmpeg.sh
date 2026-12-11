#!/usr/bin/env bash
# Builds static, LGPL-only ffmpeg and ffprobe for arm64 and x86_64, merges them
# into universal binaries, and puts them in Resources/Helpers/ for the app to bundle.
#
# Usage: scripts/build-ffmpeg.sh
# Needs: Xcode command line tools, curl, make, pkg-config and nasm (brew install pkg-config nasm).
# nasm assembles ffmpeg's optimised x86_64 code for Intel Macs.
#
# Only what Peel needs is enabled: common video demuxers and the decoders for
# their audio, plus the aac, libmp3lame, libopus, flac, alac and pcm encoders.
# No --enable-gpl and no --enable-nonfree, so the result may be shipped under the LGPL.
set -euo pipefail

FFMPEG_VERSION="${FFMPEG_VERSION:-8.0}"
LAME_VERSION="${LAME_VERSION:-3.100}"
OPUS_VERSION="${OPUS_VERSION:-1.5.2}"
# Optional: fill these in to pin the exact downloads.
FFMPEG_SHA256="${FFMPEG_SHA256:-}"
LAME_SHA256="${LAME_SHA256:-}"
OPUS_SHA256="${OPUS_SHA256:-}"

MIN_MACOS="14.0"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$ROOT/build/ffmpeg"
OUT="$ROOT/Resources/Helpers"
JOBS="$(sysctl -n hw.ncpu)"

for tool in pkg-config nasm; do
  command -v "$tool" >/dev/null || { echo "Missing $tool. Install it with: brew install $tool" >&2; exit 1; }
done

mkdir -p "$WORK/src" "$OUT"

fetch() { # url file sha256
  local url="$1" file="$WORK/src/$2" sum="$3"
  [[ -f "$file" ]] || curl -fL --retry 3 -o "$file" "$url"
  local actual; actual="$(shasum -a 256 "$file" | cut -d' ' -f1)"
  if [[ -n "$sum" && "$sum" != "$actual" ]]; then
    echo "Checksum mismatch for $2: expected $sum, got $actual" >&2; exit 1
  fi
  echo "$2 sha256 $actual"
}

fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" "ffmpeg-$FFMPEG_VERSION.tar.xz" "$FFMPEG_SHA256"
fetch "https://downloads.sourceforge.net/project/lame/lame/$LAME_VERSION/lame-$LAME_VERSION.tar.gz" "lame-$LAME_VERSION.tar.gz" "$LAME_SHA256"
fetch "https://downloads.xiph.org/releases/opus/opus-$OPUS_VERSION.tar.gz" "opus-$OPUS_VERSION.tar.gz" "$OPUS_SHA256"

build_arch() {
  local arch="$1" host
  case "$arch" in
    arm64)  host="aarch64-apple-darwin" ;;
    x86_64) host="x86_64-apple-darwin" ;;
  esac
  local prefix="$WORK/$arch/prefix" build="$WORK/$arch/build"
  rm -rf "$build"; mkdir -p "$build" "$prefix"

  export CC="xcrun clang -arch $arch"
  export CFLAGS="-arch $arch -mmacosx-version-min=$MIN_MACOS -O2"
  export LDFLAGS="-arch $arch -mmacosx-version-min=$MIN_MACOS"
  export PKG_CONFIG_PATH="$prefix/lib/pkgconfig"
  export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig"

  echo "== lame ($arch)"
  tar -xzf "$WORK/src/lame-$LAME_VERSION.tar.gz" -C "$build"
  ( cd "$build/lame-$LAME_VERSION"
    ./configure --host="$host" --prefix="$prefix" --disable-shared --enable-static \
                --disable-frontend --disable-decoder
    make -j"$JOBS" && make install )

  echo "== opus ($arch)"
  tar -xzf "$WORK/src/opus-$OPUS_VERSION.tar.gz" -C "$build"
  ( cd "$build/opus-$OPUS_VERSION"
    ./configure --host="$host" --prefix="$prefix" --disable-shared --enable-static \
                --disable-doc --disable-extra-programs
    make -j"$JOBS" && make install )

  echo "== ffmpeg ($arch)"
  tar -xJf "$WORK/src/ffmpeg-$FFMPEG_VERSION.tar.xz" -C "$build"
  ( cd "$build/ffmpeg-$FFMPEG_VERSION"
    ./configure \
      --prefix="$prefix" --arch="$arch" --target-os=darwin --enable-cross-compile \
      --cc="xcrun clang" \
      --extra-cflags="$CFLAGS -I$prefix/include" --extra-ldflags="$LDFLAGS -L$prefix/lib" \
      --pkg-config-flags="--static" \
      --disable-shared --enable-static --disable-debug --disable-doc --disable-ffplay \
      --disable-autodetect --enable-audiotoolbox --enable-videotoolbox \
      --disable-network --disable-devices --disable-hwaccels \
      --disable-everything \
      --enable-protocol=file,pipe \
      --enable-demuxer=mov,matroska,avi,flv,mpegts,mpegps,asf,ogg,mp3,aac,ac3,eac3,dts,flac,wav,aiff,m4v,h264,hevc,mxf,amr,image2 \
      --enable-parser=aac,aac_latm,ac3,mpegaudio,opus,vorbis,flac,dca,h264,hevc,mpeg4video,mpegvideo,vp8,vp9,av1 \
      --enable-decoder=aac,aac_latm,aac_at,ac3,eac3,dca,mp1,mp2,mp3,mp3float,opus,vorbis,flac,alac,wmav1,wmav2,wmapro,amrnb,amrwb,pcm_*,adpcm_*,mjpeg,png \
      --enable-encoder=aac,libmp3lame,libopus,flac,alac,pcm_s16le,pcm_s24le,pcm_s16be,pcm_s24be,mjpeg,png \
      --enable-muxer=ipod,mp4,mp3,flac,wav,aiff,opus,ogg,ac3,eac3,dts,matroska \
      --enable-bsf=aac_adtstoasc,opus_metadata \
      --enable-filter=aresample,aformat,anull,null,format,scale \
      --enable-libmp3lame --enable-libopus \
      --enable-ffmpeg --enable-ffprobe
    make -j"$JOBS"
    cp ffmpeg ffprobe "$WORK/$arch/" )
}

build_arch arm64
build_arch x86_64

for tool in ffmpeg ffprobe; do
  lipo -create "$WORK/arm64/$tool" "$WORK/x86_64/$tool" -output "$OUT/$tool"
  strip -x "$OUT/$tool"
  chmod 755 "$OUT/$tool"
done

echo "== done"
lipo -info "$OUT/ffmpeg" "$OUT/ffprobe"
"$OUT/ffmpeg" -hide_banner -version | head -1
if "$OUT/ffmpeg" -hide_banner -buildconf | grep -q -- "--enable-gpl"; then
  echo "ERROR: GPL build" >&2; exit 1
fi
echo "Run the PeelKit tests against it with: PEEL_FFMPEG_DIR=\"$OUT\" swift test --package-path PeelKit"
