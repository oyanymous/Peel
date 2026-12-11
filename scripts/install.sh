#!/usr/bin/env bash
# Builds Peel and installs it into /Applications, replacing any older copy.
#
#   scripts/install.sh            Release build (for everyday use)
#   scripts/install.sh --debug    Debug build (includes the debug launch flags)
#   scripts/install.sh --finder   also restart Finder, if the Quick Action doesn't show up
#
# Settings are kept: they live in macOS's settings store (app.peel.Peel), not in the app.
set -euo pipefail

CONFIG=Release
RESTART_FINDER=0
for arg in "$@"; do
  case "$arg" in
    --debug)  CONFIG=Debug ;;
    --finder) RESTART_FINDER=1 ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 1 ;;
  esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$ROOT/build/DerivedData"
BUILT="$DERIVED/Build/Products/$CONFIG/Peel.app"
DEST="/Applications/Peel.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }

step "Building Peel ($CONFIG)"
LOG="$(mktemp -t peel-build)"
if ! xcodebuild -project "$ROOT/Peel.xcodeproj" -scheme Peel -configuration "$CONFIG" \
     -derivedDataPath "$DERIVED" build >"$LOG" 2>&1; then
  grep -E "error:" "$LOG" || tail -30 "$LOG"
  echo "Build failed. Full log: $LOG" >&2
  exit 1
fi
rm -f "$LOG"
echo "Built $BUILT"

step "Quitting Peel"
if pgrep -x Peel >/dev/null; then
  # Ask nicely first, so running conversions are cancelled and partial files cleaned up.
  osascript -e 'tell application id "app.peel.Peel" to quit' >/dev/null 2>&1 || true
  for _ in {1..20}; do pgrep -x Peel >/dev/null || break; sleep 0.25; done
  pkill -x Peel 2>/dev/null || true
  echo "Quit."
else
  echo "Not running."
fi

step "Installing to $DEST"
rm -rf "$DEST"
ditto "$BUILT" "$DEST"
echo "Installed."

step "Registering with macOS"
# Forget the copies in the build folder, so Finder uses only the installed Quick Action.
for old in "$DERIVED"/Build/Products/*/Peel.app; do
  [ -d "$old" ] && "$LSREGISTER" -u "$old" >/dev/null 2>&1 || true
done
"$LSREGISTER" -f "$DEST"
pluginkit -a "$DEST/Contents/PlugIns/ExtractAudio.appex" 2>/dev/null || true
/System/Library/CoreServices/pbs -update 2>/dev/null || true
echo "Quick Action, Services and Open With now point at $DEST"

if [ "$RESTART_FINDER" = 1 ]; then
  step "Restarting Finder"
  killall Finder || true
fi

step "Launching Peel"
open "$DEST"
echo "Done. If you use Launch at login, turn it off and on once in Settings so it points at this copy."
