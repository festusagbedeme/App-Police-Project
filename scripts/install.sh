#!/usr/bin/env bash
#
# Installs a built AppPolice.app into /Applications.
# Quits any running copy gracefully (so throttled processes are released),
# keeps a backup of the previously installed version, installs the new
# bundle and launches it.
#
set -euo pipefail

SRC="${1:-}"
DEST="/Applications/AppPolice.app"
BACKUP_DIR="$HOME/Library/Application Support/AppPolice/Backups"

if [[ -z "$SRC" || ! -d "$SRC" ]]; then
  echo "usage: scripts/install.sh /path/to/AppPolice.app" >&2
  exit 2
fi
SRC="$(cd "$SRC" && pwd)"

# Normally /Applications is writable by an administrator. If it is not (for
# example on a managed Mac), a previously installed AppPolice.app that belongs
# to the current user can still be replaced in place at its existing path.
REPLACE_IN_PLACE=0
if [[ ! -w "/Applications" ]]; then
  if [[ -d "$DEST" && -w "$DEST" ]]; then
    REPLACE_IN_PLACE=1
  else
    echo "error: /Applications is not writable by $(whoami)." >&2
    exit 1
  fi
fi

echo "==> Quitting running AppPolice instance(s)…"
if pgrep -x AppPolice >/dev/null 2>&1; then
  # SIGTERM makes both v1.1 and the new build release any throttled
  # processes before exiting.
  pkill -TERM -x AppPolice || true
  for _ in $(seq 1 40); do
    if ! pgrep -x AppPolice >/dev/null 2>&1; then
      break
    fi
    sleep 0.25
  done
  if pgrep -x AppPolice >/dev/null 2>&1; then
    echo "error: AppPolice did not quit. Refusing to continue so that no throttled process is left stopped." >&2
    exit 1
  fi
fi

if [[ -d "$DEST" ]]; then
  OLD_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/Contents/Info.plist" 2>/dev/null || echo 'previous')"
  mkdir -p "$BACKUP_DIR"
  BACKUP="$BACKUP_DIR/AppPolice-$OLD_VERSION-backup.app"
  if [[ -e "$BACKUP" ]]; then
    BACKUP="$BACKUP_DIR/AppPolice-$OLD_VERSION-backup-$(date +%Y%m%d-%H%M%S).app"
  fi
  echo "==> Backing up installed version ($OLD_VERSION) to:"
  echo "    $BACKUP"
  ditto "$DEST" "$BACKUP"
  if [[ "$REPLACE_IN_PLACE" == 1 ]]; then
    # The bundle belongs to us but /Applications does not, so the bundle
    # directory itself cannot be removed. Clear its contents instead.
    find "$DEST" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  else
    rm -rf "$DEST"
  fi
fi

echo "==> Installing new build to $DEST…"
if [[ "$REPLACE_IN_PLACE" == 1 ]]; then
  find "$DEST" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
fi
ditto "$SRC" "$DEST"

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
fi

echo "==> Launching AppPolice…"
open "$DEST"

echo "Installed: $DEST"
