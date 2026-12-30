# Red Dust

Red Dust is intended to become a geographically authentic open-world game set
in Zimbabwe, beginning with Harare and its surrounding areas — on foot, by
vehicle, in traffic among pedestrians, toward missions in a living city, on
PC and (subject to the feasibility work below) Android.

**This repository is not that game yet.** What is checked in today is an
earlier greybox prototype (built as "OpenCity" on **Godot 4.7**): a small
procedurally generated grid city in which you can walk, drive cars and a
truck, fly a helicopter and hit stunt ramps, with ambient traffic and
pedestrians. It is the candidate baseline for Red Dust, kept runnable while
its fitness for that job is assessed — not a Zimbabwe open world, and not yet
a PC/Android release (export presets and the M2 qualification evidence now
exist — see [`docs/audits/M2_PLATFORM_QUALIFICATION.md`](docs/audits/M2_PLATFORM_QUALIFICATION.md);
physical-device performance qualification is still outstanding).

Start here:

- [`docs/audits/BASELINE_AUDIT.md`](docs/audits/BASELINE_AUDIT.md) — Ticket 001
  audit: what the baseline actually contains, licence/provenance findings,
  platform feasibility (PC and Android assessed separately), a
  severity-ranked risk register, and the verdict (**retain with targeted
  changes** — retain the codebase and engine, replace the grid world). Note:
  the audit ran without a Godot binary available; the headless runtime
  verification it left outstanding was completed in M0
  ([`docs/audits/M0_BASELINE_VERIFICATION.md`](docs/audits/M0_BASELINE_VERIFICATION.md)).
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — proposed target architecture:
  data-driven Harare world (geographic layout from data, Zimbabwean
  look authored on top), left-hand traffic, streaming, quality tiers, input
  abstraction, persistence, and what is preserved vs replaced from the baseline.
- [`ROADMAP.md`](ROADMAP.md) — dependency-ordered milestones from this
  qualified baseline to the first meaningful playable release, each with
  acceptance criteria and verification evidence.

The screenshots below are of the **baseline prototype**, not of Harare:

| On foot | Driving | Flying |
|---|---|---|
| ![On foot](screenshots/walk.png) | ![Driving](screenshots/drive.png) | ![Flying](screenshots/fly.png) |

## Run it (baseline prototype)

Install [Godot 4.7](https://godotengine.org/download) (the standard build; no
C#/.NET needed), then either open the Godot editor and import this folder, or
run it from a terminal:

```
godot --path .
```

On macOS the binary lives inside the app bundle:
`/Applications/Godot.app/Contents/MacOS/Godot --path .`

The first launch imports the assets into `.godot/` (ignored by git), which
takes a few seconds.

**Controls** (keyboard/mouse, plus an M2 touch prototype — see below; no
gamepad input yet):

| Key | On foot | In car / truck | In helicopter |
|---|---|---|---|
| `WASD` | Move | Drive | Fly / turn |
| `SHIFT` | Run | Boost | Descend |
| `SPACE` | Jump | Brake | Climb |
| `E` | Enter nearby vehicle | Get out | Get out |
| `F` | Punch | — | — |
| `MOUSE` | Look (captured; click to recapture) | Look | Look |
| `R` | — | Respawn | — |
| `ESC` | Release the mouse cursor | | |
| `F12` | Screenshot to `screenshots/` | | |
| Touch (Android/emulator, prototype) | Left stick move/steer/throttle, drag right side to look, `JUMP/BRAKE/UP` + `RUN/BOOST/DOWN` context buttons, `ENTER` enter/exit, `PUNCH`, `II` pause | Same stick steers + throttle/reverse | `UP`/`DOWN` climb/descend |

Touch is an InputMap adapter (`scripts/touch_controls.gd`): it presses the
same actions as the keyboard, shows only on touchscreens (or with
`--touch-controls` for desktop testing), respects display safe areas, and
releases all inputs on focus loss/pause. It was verified at adapter/unit
level and by launching the APK on an emulator; the on-device acceptance
flow in the M2 audit §C3 is still outstanding, so treat touch feel/layout
on real hardware as unproven.

The helicopter sits on the glowing helipad at the far north end of the spawn
road. Stunt ramps: two on the east-edge strip (traffic-free drag strip), one on
the spawn road heading north.

All controls are InputMap actions defined in `project.godot` (`[input]`) —
`move_forward/back/left/right`, `run`/`boost`/`descend` (SHIFT, per
context), `jump`/`brake`/`climb` (SPACE, per context), `interact` (E),
`punch` (F), `respawn` (R), `screenshot` (F12), `release_cursor` (ESC) —
with the physical bindings above. Scripts poll actions, never raw keys.

## What's here (baseline)

| File | What it does |
|---|---|
| `scenes/world.tscn` | Main (production) scene: sky, sun, streamed Harare world, player, car, helicopter, camera, HUD |
| `scenes/car.tscn`, `scenes/pickup.tscn`, `scenes/kombi.tscn`, `scenes/truck.tscn` | `VehicleBody3D` roster vehicles (sedan/pickup-bakkie/kombi-minibus/truck) with four wheels, greybox/placeholder bodies and per-category tuning in `scripts/vehicle_roster.gd` |
| `docs/gameplay/TRAVERSAL_AND_VEHICLES.md` | M5 locomotion states, roster schema, LHT driver-anchor/entry-exit policy, cameras, limitations |
| `scenes/player.tscn` | On-foot player using the Quaternius mannequin (see `CREDITS.md`) |
| `scripts/game.gd` | Owns the on-foot / in-vehicle state, entering and leaving vehicles |
| `scripts/player.gd` | Third-person on-foot controller: walk, run, jump, punch |
| `scripts/car.gd` | Arcade driving: throttle, brake, boost, speed-tapered steering |
| `scripts/heli.gd` | Arcade helicopter |
| `scripts/city.gd` | Procedural baseline grid city — **test fixture only since Ticket 007**; the production scene runs the Harare runtime below, not this grid |
| `scripts/world_runtime.gd` + `world_streamer.gd` + `world_tile_builder.gd` | Production Harare runtime (M4): player-centred tile streaming, terrain/road/building meshes+collision from the Ticket 006 package, deterministic spawn search |
| `scripts/world_network_access.gd` | Stable-ID graph/placement facade for a future rd-traffic adapter (no traffic semantics) |
| `scripts/traffic.gd`, `scripts/traffic_car.gd` | Ambient traffic that keeps to its (right-hand) lane and turns at intersections — note: Zimbabwe drives on the left, so this is prototype behaviour to replace |
| `scripts/peds.gd`, `scripts/ped.gd` | Pedestrians walking sidewalk loops; knocked flat when the player's car passes close at speed |
| `scripts/parked_cars.gd` | Enterable parked cars, the truck and the helicopter |
| `scripts/props.gd` | Street furniture (lamp posts) and the stunt ramps |
| `scripts/follow_camera.gd` | Mouse-orbit third-person camera that follows whatever you control |
| `scripts/chase_camera.gd` | Earlier chase camera, kept for reference (not used by the main scene) |
| `scripts/hud.gd` | Speed readout and enter/exit prompt |
| `scripts/dev_capture.gd` | F12 screenshots, plus the assertion-based test and benchmark modes below (debug/editor builds only; gated out of release exports) |
| `scripts/contracts/` | Typed vehicle contracts (`ControllableVehicleBody` for car/truck, `ControllableRigidVehicle` for the helicopter) consumed via `GameState` |
| `scripts/quality_presets.gd` | Central Low/Medium/High quality-preset applier (Medium = today's look); `--quality=low|medium|high` |
| `scripts/tools/` | Small headless tools that print the character GLB's animations and materials |
| `shaders/` | Building facades and road markings, drawn in shaders instead of textures |

## Verifying changes without watching

The dev harness (M1) synthesises real InputMap actions rather than poking
`engine_force` directly, so tests exercise the same input path a player
would: `--drive` even gets into the car through the normal `interact`
code path. Each mode asserts explicit predicates (movement direction and
displacement, speed ranges, upright state, boost engagement, vehicle
entry) and exits **0 only if all pass** — a failure prints `FAIL:` lines
and exits non-zero. Watch the printed coordinates: on a straight input
the cross-axis should stay *pinned*. Drift there has caught two real
bugs already. Screenshot modes need a display (on a GPU-less runner use
Xvfb + Mesa software Vulkan, as CI does); `--shot` exits non-zero if the
capture cannot be taken or saved.

```
# boot the game, screenshot one frame, quit (exit != 0 if capture fails)
godot --path . -- --shot

# run on foot for 5s, assert direction/speed/upright, quit
godot --path . -- --walk

# get in the car, hold throttle 5s, assert, screenshot, quit
godot --path . -- --drive

# same but holding boost
godot --path . -- --boost

# get in the helicopter, fly forward and climb, assert
godot --path . -- --fly

# deliberate negative test: must exit non-zero (CI checks this)
godot --path . -- --walk --test-invert-direction

# quality presets (Low/Medium/High apply + read-back) and typed contracts
godot --path . -- --quality-check
godot --path . -- --contract-check

# GUT unit tests (dev-only addon, pinned; scenario harness above unchanged)
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit

# Benchmark v1 on the fixed spawn-road route -> JSON metrics
godot --path . -- --benchmark --benchmark-out=res://docs/benchmarks/benchmark_v1.json
```

Select a quality preset for any run with `--quality=low|medium|high`
(default `medium`, today's look). The committed benchmark baseline and
its limits are in [`docs/benchmarks/BASELINE_V1.md`](docs/benchmarks/BASELINE_V1.md);
CI (`.github/workflows/validate.yml`) runs the import, probes and all
assertion modes on every push/PR. M1 design and evidence are in
[`docs/audits/M1_ENGINEERING_FOUNDATION.md`](docs/audits/M1_ENGINEERING_FOUNDATION.md);
its closure evidence (hosted run + real release-export smoke, GUT) is in
[`docs/audits/M2_PLATFORM_QUALIFICATION.md`](docs/audits/M2_PLATFORM_QUALIFICATION.md).

## Build exports (M2)

Prerequisites: the pinned Godot 4.7 editor (above) **plus** the matching
4.7 export templates installed under
`~/.local/share/godot/export_templates/4.7.stable/`; for Android also
JDK 17 and an Android SDK (`ANDROID_HOME`) with build-tools. The script
fails loudly if any of these is missing:

```
tools/export_builds.sh linux     # build/red-dust-linux-x86_64 (+ .pck)
tools/export_builds.sh windows   # build/red-dust-windows-x86_64.exe (+ .pck)
tools/export_builds.sh android   # build/red-dust-android-arm64-debug.apk (debug-signed, test only)
tools/export_builds.sh all       # all three + build/SHA256SUMS.txt
```

CI builds the same exports, boot-smokes the Linux release binary, checks
the release PCKs contain no GUT/tests, and uploads the artifacts. There is
no store signing and no Play Store claim; the Android build is a
debug-signed test APK (arm64 only).

## Harare geographic slice (M3 data + M4 runtime, Tickets 006–007)

A real Harare neighbourhood slice exists as **data** (M3/Ticket 006,
below) and is now the **playable production world** (M4/Ticket 007):
`scenes/world.tscn` streams terrain, roads/junctions and buildings with
collision from the package around the player (radius + hysteresis,
diagnostics in `docs/world-runtime/STREAMING.md`); spawn/respawn/exit are
validated against terrain and building footprints. The procedural grid
remains only as a labelled test fixture. Traffic agents are **not** yet
running on the real graph — that is the separate M4d gate (independent
C++ rd-traffic engine adapter); see `docs/world-runtime/ARCHITECTURE.md`
for the graph-access contract this ticket defines for it. Run the world
checks headlessly:

```
godot --path . -- --world-runtime-check   # index counts, spawn validity, resident==desired
godot --path . -- --world-stream-check    # scripted boundary crossings + unload
godot --path . -- --world-drive-check     # drive across a real tile boundary
godot --headless --path . -- --roster-check  # enter/drive/exit sedan, pickup, kombi, truck (M5)
godot --path . -- --world-shot=res://screenshots/world_runtime/overview.png --world-shot-view=overview
```

Committed production-world screenshots are in `screenshots/world_runtime/`;
evidence and measured numbers: `docs/world-runtime/VALIDATION_REPORT.md`.

### Package data (M3)

- Package: `world_data/harare_slice_v1/` (schema 1.0.0) — 2,413 road
  segments, 5,512 directed **left-hand-traffic** lanes, 15,050 junction
  connectors, 4,548 real building footprints, SRTM heightfield (25 tiles).
  Schema: [`docs/world-data/SCHEMA.md`](docs/world-data/SCHEMA.md);
  sources/licences: [`docs/world-data/PROVENANCE.md`](docs/world-data/PROVENANCE.md)
  (**© OpenStreetMap contributors, available under the Open Database
  License**; SRTM terrain courtesy of the U.S. Geological Survey);
  results: [`docs/world-data/VALIDATION_REPORT.md`](docs/world-data/VALIDATION_REPORT.md).
- Rebuild deterministically (no country-extract download in CI — the
  clipped, hash-pinned snapshot is committed):
  `tools/world_pipeline/build_harare.sh` (`--check` verifies a clean
  rebuild is byte-identical; `--full-source` re-clips from the pinned
  Geofabrik snapshot). Needs `pip install -r tools/world_pipeline/requirements.txt`.
- View it (developer-only scene, excluded from release exports): open
  `scenes/world_data_viewer.tscn`, or headlessly:
  `godot --path . scenes/world_data_viewer.tscn -- --world-check` and
  `-- --world-view=top|oblique|ground|overlay --world-shot=res://screenshots/world_data/top.png`.
  Committed evidence screenshots are in `screenshots/world_data/`.

## Things worth knowing

- **A positive `engine_force` pushes this chassis toward local +Z**, but the car
  model faces −Z. `car.gd` negates the throttle to compensate (`FORWARD`).
  This was measured, not assumed: if you rebuild the car scene, re-check it
  with `--drive` and confirm the Z coordinate goes *negative*.
- The baseline city uses a **fixed RNG seed** (`city.gd`) so the layout is identical every
  run while handling is being tuned. Change or remove the seed for variety.
- Apart from the CC0 player mannequin, everything visible is placeholder
  geometry. It exists so the driving feel and camera can be tuned before anyone
  spends time on art.
- The in-engine project name is set to "Red Dust" in `project.godot`
  (renamed from "OpenCity" in M0; see
  `docs/audits/M0_BASELINE_VERIFICATION.md`).

## Direction

The path from this prototype to a playable Red Dust lives in
[`ROADMAP.md`](ROADMAP.md): qualify the baseline (M0), input/test/quality
foundation (M1), a measured PC/Android renderer-and-touch decision (M2),
a licensed geographic-data pipeline for a real Harare slice (M3), streaming
world + graph-based traffic/pedestrians with left-hand traffic (M4),
traversal polish (M5), a first objective loop with save/settings (M6),
art-directed quality tiers proven on real devices (M7), and release builds
(M8). The audit's risk register and the architecture proposal explain why
they are sequenced that way.

## Licence

Code is MIT, see [`LICENSE`](LICENSE). Third-party assets and their licences
are listed in [`CREDITS.md`](CREDITS.md).
