# Companion

A macOS desktop pet named after Rogue, a dog. An animated pet lives in your
Dock icon (or roams the screen) and acts as a readout of your Claude Code and
Codex sessions: it wanders while agents work, sits when one is blocked on you,
sleeps when everything is quiet, and pops a speech bubble when a session needs
something or finishes.

The default pet is **Rogue**. His frames are a recolour of an open-source
staffy sprite sheet with his own markings — black crown over both ears, white
blaze, saddle across the back — painted on. `Scripts/dog-art/` regenerates
them from the original sheet, so a marking tweak is an edit and a re-run rather
than a redraw.

Three more dogs are bundled alongside him — **Zara**, **Bean** and **Yeti** —
drawn from scratch in the same style. All of them are selectable in Preferences.

The dogs also have a few tricks, each with its own switch in Preferences: rub the pointer over one for hearts, throw a ball from the menu bar for them to race after, watch what they dream about, and see a bone drop each time a session finishes a task.

## Install

You need a Mac on macOS 26 (Tahoe) or later. Nothing else: no Xcode and no Apple or GitHub account.

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/alexjohnson123/companion/main/Scripts/install.sh | bash
```

That downloads the latest release, puts it in Applications, connects it to Claude Code (and Codex, if you have it), and starts it. The dog appears in your menu bar. **Restart any Claude Code sessions you have open** so they start reporting to it.

To update later, run it again with `--update`:

```sh
curl -fsSL https://raw.githubusercontent.com/alexjohnson123/companion/main/Scripts/install.sh | bash -s -- --update
```

After an install or update, macOS asks for Accessibility access again the first time the pet moves to the Dock, because each build is a fresh ad-hoc signature (see "Persistent Accessibility" below). Allow it, or the pet's speech bubbles point at the edge of the screen instead of at the Dock icon.

### Downloading it by hand

The app is not notarised by Apple, so a copy downloaded in a browser is refused the first time you open it. The Terminal line above avoids that; if you would rather not use it:

1. Download `Companion.zip` from the [latest release](https://github.com/alexjohnson123/companion/releases/latest), unzip it, and drag `Companion.app` into Applications.
2. Open it. macOS says it cannot verify the app. Dismiss that.
3. Open System Settings → Privacy & Security, scroll down to Security, and click **Open Anyway**. You only do this once.
4. Click the dog in your menu bar → **Preferences… → Set up agent hooks**, then restart Claude Code.

### Building it yourself

With Xcode from the App Store (open it once after installing so it can finish setting up):

```sh
git clone https://github.com/alexjohnson123/companion.git
cd companion
Scripts/install.sh
```

That builds the app from your clone and installs it the same way. To update, `git pull` and run the installer again; it rebuilds and replaces the installed app.

If the build fails, the installer shows the end of the log and saves the full log in `build/install/`. On a fresh Xcode the usual fix is `sudo xcodebuild -license accept` or `sudo xcodebuild -runFirstLaunch`. From a clone, `Scripts/install.sh --download` skips the build and installs the latest release instead.

## Building for development

If you change `project.yml`, or add or remove files, regenerate the project with [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`, then `xcodegen generate`).

```sh
xcodebuild build -project Companion.xcodeproj -scheme Companion
xcodebuild test  -project Companion.xcodeproj -scheme Companion
```

Or open `Companion.xcodeproj` and hit Run. The project file is generated
from `project.yml` but kept in the tree, and it signs ad-hoc, so it builds on
any Mac with no signing setup.

Then point the agent hooks at your build, so your own sessions drive the pet:

```sh
Scripts/install.sh --hooks-only
```

That registers the plugin from this directory as a local plugin marketplace
with whichever agents are present, and names the ones it found.

**Restart Claude Code afterwards.** Hooks are read when a session starts, so
the session you installed from won't report to the pet until you restart it.

### One extra step if you use Codex

Codex gates hook commands behind a trust prompt, and a non-interactive run
silently skips untrusted hooks. Start an interactive `codex` session once and
approve the `companion` hooks. Until you do, Codex sessions never reach the
pet. Claude Code needs nothing extra.

### Optional: Accessibility

Anchoring a speech bubble to the Dock icon means reading the Dock's geometry,
which needs Accessibility access. The app asks the first time you move the pet
to the Dock. Without it, bubbles fall back to a screen edge — everything else
works.

## Checking it works

The pet lives in the menu bar. Click it to see the current status and to move
the pet between the Dock icon and the screen. A pet roaming the screen can be
dragged anywhere; double-click it and it bounds away, then stays faint for 30
seconds. It stays draggable while faint, and a second double-click brings it
straight back.

To confirm the agent side end to end, start a Claude Code or Codex session and
watch the spool:

```sh
ls ~/.companion/sessions/
```

One JSON file per live session, rewritten on every state change. If that stays
empty while an agent is running, the hooks aren't wired up: run the installer
again and read what it reports.

## How it fits together

```
Claude Code / Codex
   │  hooks fire on session lifecycle events
   ▼
~/.companion/rogue-event.sh
   │  writes one JSON file per session
   ▼
~/.companion/sessions/*.json
   │  watched via DispatchSource
   ▼
AgentSessionMonitor  ──►  AgentStatus (quiet / working / waiting)
   │                            │
   │ onMessage                  │ onStatusChange
   ▼                            ▼
MessageBubbleController     BehaviorEngine  ──►  Dock tile or roaming overlay
```

The hooks themselves ship as a plugin in `plugins/`, one per agent, both
pointing at the same installed copy of `Scripts/rogue-event.sh`.

A build phase copies `plugins/`, `.claude-plugin/` and `rogue-event.sh` into
`Companion.app/Contents/Resources/AgentPlugin`, and the installer registers
**that** copy as a plugin marketplace — both CLIs accept a local directory as a
marketplace, and a path inside the bundle is just a local directory.

`AGENTS.md` covers working principles and commands, `AGENTS-ARCHITECTURE.md`
the coding standards, and `CONTEXT.md` the domain glossary — use its terms
(Pet, Habitat, Behavior, Bubble, Nudge) in code and reviews.

## Notes

### The hook script only uses what macOS already has

`Scripts/rogue-event.sh` reads and writes JSON with `/usr/bin/plutil` rather
than `python3` or `jq`. On a Mac with no Xcode Command Line Tools,
`/usr/bin/python3` is a stub that raises a GUI installer prompt instead of
running — on a hook that fires every turn, that would be unusable.

### Persistent Accessibility

The project signs ad-hoc (`CODE_SIGN_IDENTITY: "-"`) so it builds anywhere
without a developer team. The cost: an ad-hoc signature changes on every build,
so macOS drops the Accessibility grant each time and you re-approve the Dock
bubble anchor after every rebuild.

To keep the grant across local rebuilds, sign with your own team instead:

```sh
xcodebuild build -project Companion.xcodeproj -scheme Companion \
    CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" \
    DEVELOPMENT_TEAM=YOURTEAMID
```

In Xcode, the equivalent is target → Signing & Capabilities → *Automatically
manage signing* → pick your team. That edits the generated project, so redo it
after `xcodegen generate`.

### cmux is optional

Bubble labels resolve through a three-step fallback: the
[cmux](https://github.com/manaflow-ai/cmux) workspace title, then the Claude
Code transcript's topic title, then the session's working-directory name. Each
step degrades silently, so the app works fine with no cmux installed — you just
get folder names instead of mission titles.

### What the tests do and don't cover

The suite has no third-party dependencies and touches nothing outside the
process — no Dock tile, no session spool, no Accessibility grant. It covers the
behavior state machine, the session monitor, the walk and the nudge, and the
sprite and pixel-map composition, all as plain values.

It does not cover rendering. Nothing asserts that a view *looks* right, so a
change to the pixel art or a SwiftUI surface needs checking by running the app.
