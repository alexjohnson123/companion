# Working on Companion

Adding a pet or a behaviour is meant to be an afternoon, not a project. This
file is how.

## What you need

| | |
|---|---|
| macOS | 26 (Tahoe) or later |
| Xcode | with the Swift 6.0 toolchain |
| [XcodeGen](https://github.com/yonaskolb/XcodeGen) | only if you change `project.yml` — `brew install xcodegen` |

## Getting set up

```sh
xcodebuild build -project Companion.xcodeproj -scheme Companion
```

Or open `Companion.xcodeproj` and hit Run. It signs ad-hoc, so it builds on
any Mac with no signing setup.

Then point the agent hooks at this directory, so your own sessions drive the
pet you're building:

```sh
Scripts/install.sh --hooks-only
```

## The loop

Run the app, do something in a Claude Code session, watch the Dock icon. The
menu bar item has a **Demo** submenu that pins each Behavior, which beats
waiting for a real session to produce the state you're working on. **Show a
Bubble** fires one on demand.

```sh
xcodebuild test -project Companion.xcodeproj -scheme Companion
```

No third-party dependencies, and nothing touched outside the process — no Dock
tile, no session spool, no Accessibility grant.

They do **not** cover rendering. Nothing asserts that a view *looks* right, so
any change to pixel art or a SwiftUI surface needs checking by running the app.
What they do cover is that every frame a Companion promises actually ships, and
that no Behavior renders a single frozen image — the two ways new art usually
breaks.

## Recipes

### Change Rogue's markings

Rogue's frames are a recolour of an open-source staffy sprite sheet, not
hand-drawn. `Scripts/rogue-art/` holds the pipeline:

- `recolor.py` maps the sheet's greys onto his coat by luminance, so all 44
  anti-aliased variants come along and shading stays monotonic.
- `markings.py` paints the black crown, saddle and tail on top, masked to coat
  pixels so nothing spills off the silhouette. One spec per pose type — frames
  in a walk cycle share head and body placement, so four frames need one spec.

Two rules the specs have to respect: the crown stops **above** the eyes, or
they vanish into it and the face goes blank; and the saddle stops short of the
shoulder and the belly, or he comes out mostly black.

Re-run the export with `cd Scripts/rogue-art && python3 markings.py`, and rebuild. `python3 markings.py check` renders each marked frame beside its plain one first, if you want to look before exporting. Nothing is drawn by hand, so a marking tweak is an edit and a re-run.

### Add a sprite-sheet Companion

Sprite-sheet pets need art and one enum case. No rendering code.

1. Export square PNGs, one per frame. The bundled set is 384×384, drawn into a
   384pt canvas — any square size works.
2. Drop them in `Companion/Resources/Pets/`, named
   **`<companion>-<behavior>-<index>.png`**, zero-indexed — e.g.
   `tumblr-wander-0.png`. You need `wander`, `sit` and `sleep`; `play` and
   `plead` borrow other frames automatically (see `artBehavior(for:)`).
3. Add a case to `Companion` with its `displayName`, leave `pixelArt` nil for
   it, and say in `frameCount(for:)` how many frames each Behavior has.
4. Run the tests. `everySpriteCompanionShipsEveryFrameItPromises` names any
   frame you declared but didn't draw, and `everyBehaviorAnimatesForEveryCompanion`
   catches a Behavior that came out frozen.

### Change how the pet behaves

The Behavior state machine is `Companion/Behaviors/BehaviorEngine.swift`,
and it takes an injectable clock, so drive it from a test rather than by
watching the Dock. `AgentSessionMonitor` is what turns session files into the
Status the engine reflects.

Read [CONTEXT.md](CONTEXT.md) first. Behaviours have meanings that the rest of
the app depends on — *sit* means a session is blocked on you, not "idle" — and
changing one without changing the glossary makes the pet lie.

## Conventions

Three files, worth reading before a first change:

- **[CONTEXT.md](CONTEXT.md)** — the glossary. Pet, Habitat, Behavior, Bubble,
  Nudge, Status. Use these words in code and in review; they are the domain.
- **[AGENTS.md](AGENTS.md)** — working principles: surgical changes, simplicity
  first, verifiable goals.
- **[AGENTS-ARCHITECTURE.md](AGENTS-ARCHITECTURE.md)** — coding standards.
  SwiftUI over AppKit, no force unwrapping anywhere including tests,
  constructor injection, Swift Testing for new tests.

Both agent files are read by Claude Code and Codex as well as by people, so a
change to how the project works belongs in them.

The `.xcodeproj` is generated from `project.yml` — **never hand-edit it**. After
changing `project.yml`, run `xcodegen generate`.

## Packaging a build

`MARKETING_VERSION` in `project.yml` is the version. `Scripts/release.sh`
builds Release and packages the app into `build/release/` with `ditto` (the
only archiver that keeps a bundle's signature intact).

`Scripts/release.sh --publish` also cuts a GitHub release on `alexjohnson123/companion`, uploading `Companion.zip` and `Companion-Installer.zip`. It needs `gh` signed in to an account that can write to the repository. Set `COMPANION_REPO` (`owner/name`) to publish to a fork instead.
