#!/bin/bash
# Builds a release build of Companion and publishes it to GitHub.
#
#   Scripts/release.sh              # build and zip into build/release/
#   Scripts/release.sh --publish    # ...and cut the GitHub release
#
# The version comes from MARKETING_VERSION in project.yml, so bump it there.
# Needs Xcode — this is the maintainer's side of the install. Everyone else
# gets the zip this produces and never builds anything.

set -euo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

PUBLISH=0
[ "${1:-}" = "--publish" ] && PUBLISH=1

# Publishes to the project's GitHub repository; set COMPANION_REPO
# (owner/name) to publish somewhere else. gh must be authenticated.
HOST="${COMPANION_HOST:-${DESKTOP_ROGUE_HOST:-github.com}}"
REPO="${COMPANION_REPO:-${DESKTOP_ROGUE_REPO:-alexjohnson123/companion}}"
export GH_HOST="$HOST"
OUT="build/release"
VERSION="$(sed -n 's/.*MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' project.yml | head -1)"
[ -n "$VERSION" ] || { echo "Could not read MARKETING_VERSION from project.yml" >&2; exit 1; }
TAG="v$VERSION"

echo "==> Building Companion $VERSION"
rm -rf "$OUT"
mkdir -p "$OUT"
if ! xcodebuild build \
    -project Companion.xcodeproj \
    -scheme Companion \
    -configuration Release \
    -derivedDataPath "$OUT/DerivedData" \
    CONFIGURATION_BUILD_DIR="$PWD/$OUT/Products" \
    > "$OUT/build.log" 2>&1
then
    tail -30 "$OUT/build.log"
    echo "Build failed — full log in $OUT/build.log" >&2
    exit 1
fi

APP="$OUT/Products/Companion.app"
[ -d "$APP" ] || { echo "No app at $APP" >&2; exit 1; }

# ditto, not zip: it is the only archiver that keeps a bundle's symlinks and
# code signature intact, and a mangled signature is an app macOS will not open.
ZIP="$OUT/Companion.zip"
ditto -c -k --keepParent --sequesterRsrc "$APP" "$ZIP"
echo "==> $ZIP ($(du -h "$ZIP" | cut -f1))"

# Prove the archive is not the thing that breaks the app on someone else's Mac.
ditto -x -k --noqtn "$ZIP" "$OUT/verify"
# `|| exit`, not `&& echo`: under set -e a failure on the left of && doesn't
# stop the script, so a broken archive would still be published.
codesign --verify --deep --strict "$OUT/verify/Companion.app" \
    || { echo "The archived app's signature does not verify; not publishing it." >&2; exit 1; }
echo "==> Signature verifies after archiving"

# A second archive for people who are not going to read release notes: the app
# with a double-clickable installer beside it, which copies it into place and
# clears the quarantine flag that would otherwise stop an ad-hoc-signed app
# from opening at all. Drop this once the app is notarised — a notarised app
# needs nothing but a drag into Applications.
STAGE="$OUT/installer/Companion"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Companion.app"
install -m 755 Scripts/Install.command "$STAGE/Install.command"
INSTALLER_ZIP="$OUT/Companion-Installer.zip"
ditto -c -k --keepParent --sequesterRsrc "$STAGE" "$INSTALLER_ZIP"
echo "==> $INSTALLER_ZIP ($(du -h "$INSTALLER_ZIP" | cut -f1))"

if [ "$PUBLISH" -eq 0 ]; then
    echo
    echo "Not published. Re-run with --publish to cut $TAG on $REPO."
    exit 0
fi

command -v gh >/dev/null 2>&1 || { echo "gh is required to publish" >&2; exit 1; }
echo "==> Publishing $TAG to $REPO"
gh release create "$TAG" "$ZIP" "$INSTALLER_ZIP" \
    --repo "$REPO" \
    --target main \
    --title "Companion $VERSION" \
    --notes "**Easiest:** paste this into Terminal. It downloads the app, puts it in Applications, connects it to Claude Code and Codex, and starts it:

\`\`\`sh
curl -fsSL https://raw.githubusercontent.com/$REPO/main/Scripts/install.sh | bash
\`\`\`

**Or by hand:** download \`Companion.zip\`, unzip, and drag \`Companion.app\` into Applications. macOS refuses the first launch, because the app is signed ad-hoc rather than notarised, so approve it once in **System Settings → Privacy & Security → Open Anyway**. Then click the Pet in your menu bar → **Preferences… → Set up agent hooks**.

\`Companion-Installer.zip\` is the same app with a double-clickable \`Install.command\` beside it. macOS may ask you to approve that the same way.

Restart Claude Code afterwards so the hooks load. Requires macOS 26 or later. Nothing is compiled on your machine."
