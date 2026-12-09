#!/bin/bash
# Double-click this to install Companion. Ships next to Companion.app
# inside Companion-Installer.zip; both have to stay in the same folder.
#
# Why this exists rather than "drag it to Applications": the app is signed
# ad-hoc, not with a Developer ID, so Gatekeeper refuses to open it once the
# file carries a quarantine flag. Copying with `ditto --noqtn` and clearing the
# flag on the installed copy is what makes it launch. Notarising the app is the
# real fix — see Scripts/release.sh.

set -euo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP_NAME="Companion.app"

pause() {
    echo
    read -n 1 -s -r -p "Press any key to close this window."
    echo
}

fail() {
    printf '\n\033[31mFailed:\033[0m %s\n' "$1" >&2
    pause
    exit 1
}

[ -d "$APP_NAME" ] || fail "$APP_NAME is not in this folder.
    Keep Install.command and Companion.app together and try again."

major="$(sw_vers -productVersion | cut -d. -f1)"
if ! [ "$major" -ge 26 ] 2>/dev/null; then
    fail "Companion needs macOS 26 or later — this Mac runs $(sw_vers -productVersion)."
fi

# /Applications for everyone, ~/Applications when this account cannot write
# there (a managed Mac, or a non-admin login).
if [ -w /Applications ]; then
    DEST="/Applications"
else
    mkdir -p "$HOME/Applications"
    DEST="$HOME/Applications"
fi

echo "==> Installing to $DEST"

# Quit a running copy first, or the replace lands under a live process.
osascript -e 'quit app "Companion"' >/dev/null 2>&1 || true

rm -rf "$DEST/$APP_NAME"
ditto --noqtn "$APP_NAME" "$DEST/$APP_NAME" || fail "Could not copy the app into $DEST."
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" >/dev/null 2>&1 || true

# An app that will not pass this cannot launch, and saying so here beats a
# silent bounce in the Dock.
codesign --verify --deep --strict "$DEST/$APP_NAME" >/dev/null 2>&1 \
    || fail "The installed copy will not verify — the download is probably damaged."

echo "==> Starting Companion"
open "$DEST/$APP_NAME" || fail "Installed, but could not launch it. Open it from $DEST."

echo
echo "Installed. The pet lives in your menu bar — click it to move it between"
echo "the Dock and the screen, or to open Preferences."
pause
