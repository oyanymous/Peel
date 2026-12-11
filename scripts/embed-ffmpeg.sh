#!/usr/bin/env bash
# Xcode build phase (Peel target): copies the LGPL ffmpeg and ffprobe from Resources/Helpers
# into Peel.app/Contents/Helpers and signs them with the app's identity and the hardened runtime.
#
# Build them first with scripts/build-ffmpeg.sh. If they are missing, Release builds fail
# (PEEL_REQUIRE_FFMPEG=YES) and Debug builds warn and fall back to Homebrew's ffmpeg.
set -euo pipefail

SRC="$SRCROOT/Resources/Helpers"
DEST="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers"

if [[ ! -x "$SRC/ffmpeg" || ! -x "$SRC/ffprobe" ]]; then
  message="ffmpeg is not bundled: run scripts/build-ffmpeg.sh first."
  if [[ "${PEEL_REQUIRE_FFMPEG:-NO}" == YES ]]; then
    echo "error: $message (Set PEEL_REQUIRE_FFMPEG=NO to build without it.)"
    exit 1
  fi
  echo "warning: $message This build will use Homebrew's ffmpeg if there is one."
  rm -rf "$DEST"
  exit 0
fi

# Never ship a GPL or non-free build: it would put Peel under the GPL (see THIRD_PARTY_NOTICES.md).
if "$SRC/ffmpeg" -hide_banner -buildconf | grep -qE -- "--enable-(gpl|nonfree)"; then
  echo "error: $SRC/ffmpeg is a GPL or non-free build. Rebuild it with scripts/build-ffmpeg.sh."
  exit 1
fi

mkdir -p "$DEST"
for tool in ffmpeg ffprobe; do
  ditto "$SRC/$tool" "$DEST/$tool"
  if [[ "${CODE_SIGNING_ALLOWED:-YES}" == YES ]]; then
    identity="${EXPANDED_CODE_SIGN_IDENTITY:--}"
    flags=(--force --options runtime --sign "$identity")
    # A secure timestamp is needed for notarization, and only works with a real certificate.
    [[ "$identity" != "-" ]] && flags+=(--timestamp)
    codesign "${flags[@]}" "$DEST/$tool"
  fi
done
echo "Bundled ffmpeg and ffprobe in $DEST"
