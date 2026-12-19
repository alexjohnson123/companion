#!/bin/bash
# Installs Companion: the app itself, plus the agent hooks that feed it.
#
#   curl -fsSL https://raw.githubusercontent.com/alexjohnson123/companion/main/Scripts/install.sh | bash
#
#   Scripts/install.sh                 # app + hooks (builds it, from a clone with Xcode)
#   Scripts/install.sh --download      # use the latest GitHub release instead of building
#   Scripts/install.sh --update        # replace the installed app with the latest release
#   Scripts/install.sh --hooks-only    # skip the app, just wire up the agents
#
# Piped from curl it downloads the prebuilt app from the latest GitHub release,
# which needs nothing but a Mac: no Xcode, no account. From a clone on a Mac
# with Xcode, it builds the app from that clone instead and installs it,
# replacing any copy already there, so pulling and re-running is how you
# update. It also runs from the copy inside the app bundle:
#
#   /Applications/Companion.app/Contents/Resources/AgentPlugin/install.sh
#
# Re-runnable: every step is idempotent.

set -euo pipefail

HOST="${COMPANION_HOST:-${DESKTOP_ROGUE_HOST:-github.com}}"
# Where releases are downloaded from. Set COMPANION_REPO to use a fork (DESKTOP_ROGUE_REPO, the old name, still works).
REPO="${COMPANION_REPO:-${DESKTOP_ROGUE_REPO:-alexjohnson123/companion}}"
BRANCH="${COMPANION_BRANCH:-${DESKTOP_ROGUE_BRANCH:-main}}"
APP_NAME="Companion.app"
SUPPORT="$HOME/.companion"
MARKETPLACE="companion"

HOOKS_ONLY=0
UPDATE_APP=0
FORCE_DOWNLOAD=0
for arg in "$@"; do
    case "$arg" in
        --hooks-only) HOOKS_ONLY=1 ;;
        # A release update, so it never builds: from a clone, updating means
        # pull and re-run, which rebuilds and replaces anyway.
        --update) UPDATE_APP=1; FORCE_DOWNLOAD=1 ;;
        --download) FORCE_DOWNLOAD=1 ;;
        -h|--help) sed -n '2,20p' "${BASH_SOURCE[0]}" | cut -c3-; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)"; exit 1 ;;
    esac
done

step() { printf '\n\033[1m==>\033[0m %s\n' "$1"; }
note() { printf '    %s\n' "$1"; }
fail() { printf '\n\033[31mFailed:\033[0m %s\n' "$1" >&2; exit 1; }

WORK="$(mktemp -d -t companion-install)"
trap 'rm -rf "$WORK"' EXIT

# Where the plugin manifests are, when this script sits next to them: beside
# it inside the app bundle, or a directory up in a checkout. Piped from curl
# there is no script on disk at all, so everything is fetched from GitHub.
CHECKOUT=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    for candidate in "$here" "$here/.."; do
        if [ -f "$candidate/.claude-plugin/marketplace.json" ]; then
            CHECKOUT="$(cd "$candidate" && pwd)"
            break
        fi
    done
fi

# Run from inside the app bundle, the app is self-evidently already installed —
# so don't go and download a second copy of it over the top.
case "$CHECKOUT" in
    *.app/Contents/Resources*) HOOKS_ONLY=1 ;;
esac

# ---------------------------------------------------------------- the app

require_supported_macos() {
    local major
    major="$(sw_vers -productVersion | cut -d. -f1)"
    if [ "$major" -lt 26 ] 2>/dev/null; then
        fail "Companion needs macOS 26 or later — this Mac runs $(sw_vers -productVersion)."
    fi
}

# Where the app can go. /Applications for everyone, ~/Applications when this
# account cannot write there (a managed Mac, or a non-admin login).
app_destination() {
    if [ -w /Applications ]; then
        echo "/Applications"
    else
        mkdir -p "$HOME/Applications"
        echo "$HOME/Applications"
    fi
}

# A checkout of the source, rather than the copy inside an app bundle, with a
# working Xcode to build it. `xcodebuild -version` fails when only the Command
# Line Tools are installed, which can't build the project.
#
# A clone without a working Xcode stops here with the fix, rather than quietly
# trying a release download the person running it never asked for.
can_build_here() {
    [ "$FORCE_DOWNLOAD" -eq 0 ] && [ -n "$CHECKOUT" ] && [ -f "$CHECKOUT/project.yml" ] || return 1
    xcodebuild -version >/dev/null 2>&1 && return 0
    if [ -d /Applications/Xcode.app ]; then
        fail "Xcode is installed, but the command-line tools are pointed somewhere else
    (Homebrew does this). Point them at Xcode, accept its license, and re-run:
        sudo xcode-select -s /Applications/Xcode.app
        sudo xcodebuild -license accept
    Or install the latest release instead: Scripts/install.sh --download"
    fi
    fail "Building Companion needs Xcode. Install it from the App Store, open it
    once so it can finish setting up, and re-run this. Or install the latest
    release instead: Scripts/install.sh --download"
}

build_app() {
    local out="$CHECKOUT/build/install"
    note "Building from $CHECKOUT with $(xcodebuild -version | head -1)."
    note "This takes a minute or two the first time, less after that."
    # DerivedData is kept between runs so an update only recompiles what
    # changed; the products and the log are cleared so a failed build can't
    # leave an old app behind to be installed.
    rm -rf "$out/Products" "$out/build.log"
    mkdir -p "$out"
    if ! xcodebuild build \
        -project "$CHECKOUT/Companion.xcodeproj" \
        -scheme Companion \
        -configuration Release \
        -derivedDataPath "$out/DerivedData" \
        CONFIGURATION_BUILD_DIR="$out/Products" \
        > "$out/build.log" 2>&1
    then
        tail -20 "$out/build.log" | sed 's/^/    /'
        fail "The build failed. The full log is in $out/build.log.
    If it mentions the Xcode license, run: sudo xcodebuild -license accept
    If it mentions first launch, run:      sudo xcodebuild -runFirstLaunch
    Or skip building and use the release: Scripts/install.sh --download"
    fi
    [ -d "$out/Products/$APP_NAME" ] || fail "The build finished but made no $APP_NAME."
    NEW_APP="$out/Products/$APP_NAME"
}

# curl, not a browser: a browser marks what it downloads as quarantined, and a
# quarantined app that is signed ad-hoc rather than notarised is the one macOS
# refuses to open. curl sets no such mark, so the app just opens.
#
# COMPANION_RELEASE_URL names the archive outright, for a mirror. gh is the
# fallback for a fork that is still private, where only a signed-in account
# can see the release.
download_app() {
    local url="${COMPANION_RELEASE_URL:-https://$HOST/$REPO/releases/latest/download/Companion.zip}"
    note "Downloading the latest release…"
    if curl -fsSL --retry 2 -o "$WORK/Companion.zip" "$url" 2>/dev/null \
        && [ -s "$WORK/Companion.zip" ]; then
        return 0
    fi
    if command -v gh >/dev/null 2>&1 \
        && GH_HOST="$HOST" gh release download --repo "$REPO" \
            --pattern 'Companion.zip' --dir "$WORK" --clobber >/dev/null 2>&1; then
        return 0
    fi
    fail "Could not download Companion.zip from $url.
    Check your connection and that https://$HOST/$REPO/releases has a release.
    If you have Xcode, you can build it instead: clone the repository and run
    Scripts/install.sh from the clone."
}

install_app() {
    local dest app
    dest="$(app_destination)"
    app="$dest/$APP_NAME"

    if can_build_here; then
        # A build is always fresh from the clone, so it always replaces: pull
        # and re-run is the update.
        build_app
    else
        if [ -d "$app" ] && [ "$UPDATE_APP" -eq 0 ]; then
            note "$app is already installed — re-run with --update to replace it."
            APP_PATH="$app"
            return 0
        fi
        download_app
        # --noqtn keeps the download from arriving pre-quarantined; the app is
        # signed ad-hoc rather than notarised, and a quarantined ad-hoc app is
        # the one macOS refuses to open at all.
        ditto -x -k --noqtn "$WORK/Companion.zip" "$WORK/unpacked" 2>/dev/null \
            || fail "The downloaded archive would not expand."
        [ -d "$WORK/unpacked/$APP_NAME" ] || fail "The archive did not contain $APP_NAME."
        NEW_APP="$WORK/unpacked/$APP_NAME"
    fi

    # Quit a running copy first, or the replace lands under a live process.
    osascript -e 'quit app "Companion"' >/dev/null 2>&1 || true

    rm -rf "$app"
    ditto --noqtn "$NEW_APP" "$app" || fail "Could not copy the app into $dest."
    xattr -dr com.apple.quarantine "$app" >/dev/null 2>&1 || true
    note "Installed $app"
    APP_PATH="$app"
}

# -------------------------------------------------------------- the hooks

# The hook script lives in Scripts/ in a checkout, beside this script in the
# app bundle, and inside the app this run just installed. Echoes whichever is
# there, so the script and the app always come from the same version.
local_hook_script() {
    local candidates=()
    if [ -n "$CHECKOUT" ]; then
        candidates+=("$CHECKOUT/Scripts/rogue-event.sh" "$CHECKOUT/rogue-event.sh")
    fi
    if [ -n "$APP_PATH" ]; then
        candidates+=("$APP_PATH/Contents/Resources/AgentPlugin/rogue-event.sh")
    fi
    for candidate in ${candidates[@]+"${candidates[@]}"}; do
        if [ -f "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

install_hook_script() {
    mkdir -p "$SUPPORT/sessions"
    if source_script="$(local_hook_script)"; then
        install -m 755 "$source_script" "$SUPPORT/rogue-event.sh"
    elif curl -fsSL --retry 2 -o "$WORK/rogue-event.sh" \
            "https://raw.githubusercontent.com/$REPO/$BRANCH/Scripts/rogue-event.sh" 2>/dev/null \
        && [ -s "$WORK/rogue-event.sh" ]
    then
        install -m 755 "$WORK/rogue-event.sh" "$SUPPORT/rogue-event.sh"
    elif command -v gh >/dev/null 2>&1 && GH_HOST="$HOST" gh api \
            "repos/$REPO/contents/Scripts/rogue-event.sh?ref=$BRANCH" \
            -H "Accept: application/vnd.github.raw" > "$WORK/rogue-event.sh" 2>/dev/null \
        && [ -s "$WORK/rogue-event.sh" ]
    then
        # A private fork serves no raw files anonymously, so gh is the only
        # way to read one without a checkout.
        install -m 755 "$WORK/rogue-event.sh" "$SUPPORT/rogue-event.sh"
    else
        fail "Could not fetch the hook script from $REPO.
    Run this script from a checkout, or from inside the app bundle at
    /Applications/Companion.app/Contents/Resources/AgentPlugin/install.sh"
    fi
    note "Installed $SUPPORT/rogue-event.sh"

    # The hook script swallows its own errors so it can never block an agent —
    # which also means a broken install is silent. Prove it writes, here, once.
    local probe="install-self-test"
    # A fixed cwd: $PWD can hold quotes or backslashes that would break the
    # hand-written JSON.
    printf '{"session_id":"%s","cwd":"/tmp"}' "$probe" \
        | "$SUPPORT/rogue-event.sh" idle >/dev/null 2>&1
    if [ -f "$SUPPORT/sessions/$probe.json" ]; then
        rm -f "$SUPPORT/sessions/$probe.json"
        note "Self-test passed: the hook script writes session files."
    else
        fail "The hook script wrote no session file. Run it by hand to see why:
    echo '{\"session_id\":\"x\"}' | $SUPPORT/rogue-event.sh idle"
    fi
}

# Both agents read the same marketplace manifest at the root of this repo, so
# each gets one source and one plugin. From a clone that source is the
# checkout; piped from curl it is the repo itself, which both CLIs can fetch.
# Once the app is installed, its bundled copy is the source: it is what the
# app's own "Set up agent hooks" button registers, and it outlives the clone.
marketplace_source() {
    if [ -n "$APP_PATH" ] && [ -f "$APP_PATH/Contents/Resources/AgentPlugin/.claude-plugin/marketplace.json" ]; then
        echo "$APP_PATH/Contents/Resources/AgentPlugin"
    elif [ -n "$CHECKOUT" ]; then echo "$CHECKOUT"; else echo "$REPO"; fi
}

# One agent failing must not take the other down with it: half a pet is still
# a working pet, and an installer that aborts on the second agent leaves the
# first one wired up with nobody told about it. Every failure here is a
# warning, and the summary at the end says what actually got connected.
WIRED=""
UNWIRED=""

register_claude_plugin() {
    if ! command -v claude >/dev/null 2>&1; then
        note "claude not found on PATH — skipping the Claude Code plugin."
        return 0
    fi
    # Claude also refuses a marketplace name it already knows from another
    # source, which is what moving from a clone to the installed app looks
    # like. Same remedy as Codex below: drop the old entry, add this one.
    if ! claude plugin marketplace add "$(marketplace_source)" >/dev/null 2>&1; then
        claude plugin marketplace remove "$MARKETPLACE" >/dev/null 2>&1 || true
        claude plugin marketplace add "$(marketplace_source)" 2>&1 | sed 's/^/    /' || true
    fi
    claude plugin marketplace update "$MARKETPLACE" >/dev/null 2>&1 || true
    if claude plugin install "companion@$MARKETPLACE" 2>&1 | sed 's/^/    /'; then
        # Installing a version Claude already has is a no-op, so bring an
        # older one up to date explicitly.
        claude plugin update "companion@$MARKETPLACE" >/dev/null 2>&1 || true
        note "Claude Code plugin installed."
        WIRED="$WIRED Claude"
    else
        note "WARNING: could not install the Claude Code plugin."
        note "Check: claude plugin list"
        UNWIRED="$UNWIRED Claude"
    fi
}

register_codex_plugin() {
    if ! command -v codex >/dev/null 2>&1; then
        note "codex not found on PATH — skipping the Codex plugin."
        return 0
    fi
    # Codex refuses a marketplace whose name it already knows from a different
    # source. That is precisely what an upgrade looks like — the source is a
    # path inside the app bundle, and the bundle moved, or an older install
    # pointed at a checkout. Drop the stale entry and add this one in its
    # place; removing a marketplace does not disturb the installed plugin.
    # Quietly, because the rejection is expected on every upgrade and its
    # error text reads like a failed install to someone watching.
    if ! codex plugin marketplace add "$(marketplace_source)" >/dev/null 2>&1; then
        note "Replacing an older companion marketplace entry…"
        codex plugin marketplace remove "$MARKETPLACE" >/dev/null 2>&1 || true
        codex plugin marketplace add "$(marketplace_source)" 2>&1 | sed 's/^/    /' || true
    fi
    # `plugin add` snapshots the plugin, so re-running after a hooks.json edit
    # needs the old copy gone first.
    codex plugin remove "companion-codex@$MARKETPLACE" >/dev/null 2>&1 || true
    codex plugin add "companion-codex@$MARKETPLACE" 2>&1 | sed 's/^/    /' || true
    # `plugin add` can succeed while the plugin stays disabled, so confirm.
    local listing
    listing="$(codex plugin list 2>/dev/null || true)"
    if printf '%s' "$listing" | grep -q "companion-codex@$MARKETPLACE.*installed"; then
        note "Codex plugin installed and enabled."
        WIRED="$WIRED Codex"
    elif [ -z "$listing" ]; then
        # Silence is not the same answer as absence. Run under a sandbox that
        # denies ~/.codex, `plugin list` prints nothing at all, and calling
        # that "not installed" sends people hunting a failure that never
        # happened.
        note "Could not verify the Codex plugin — 'codex plugin list' returned nothing."
        note "That usually means this shell can't read ~/.codex, not that the install failed."
        note "Check by hand: codex plugin list | grep companion"
    else
        note "WARNING: the Codex plugin is not showing as installed."
        note "Check: codex plugin list | grep companion"
        UNWIRED="$UNWIRED Codex"
    fi
}

# ------------------------------------------------------------------- run

require_supported_macos

APP_PATH=""
if [ "$HOOKS_ONLY" -eq 0 ]; then
    step "Installing the app"
    install_app
else
    step "Skipping the app (--hooks-only)"
fi

step "Installing the hook script"
install_hook_script

step "Wiring up the agents"
register_claude_plugin
register_codex_plugin

if [ -n "$APP_PATH" ]; then
    step "Starting Companion"
    open "$APP_PATH" || note "Could not launch it — open $APP_PATH by hand."
fi

step "Done"
[ -n "$WIRED" ] && note "Reporting to the pet:$WIRED"
[ -n "$UNWIRED" ] && note "NOT reporting to the pet:$UNWIRED — see the warnings above."
note "The pet lives in the menu bar. Click it to move between the Dock and the screen."
note "Restart any Claude Code sessions you have open: hooks load when a session starts."
if [ -n "$APP_PATH" ]; then
    # Each build is signed afresh, so macOS treats it as a new app.
    note "If you keep the pet in the Dock, macOS will ask for Accessibility access again"
    note "after each install or update. Bubbles point at the wrong place until you allow it."
fi
if command -v codex >/dev/null 2>&1; then
    note ""
    note "One manual step is left for Codex: it gates hook commands behind a trust"
    note "prompt, and a non-interactive run silently skips untrusted hooks. Start an"
    note "interactive 'codex' session once and approve the companion hooks."
fi
