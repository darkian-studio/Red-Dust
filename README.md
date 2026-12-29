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
a PC/Android release (no export presets exist yet).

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

**Controls** (keyboard/mouse only in this baseline — no gamepad or touch
input yet; see the audit, §2.3):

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
| `scenes/world.tscn` | Main scene: sky, sun, city, player, car, camera, HUD, traffic, pedestrians |
| `scenes/car.tscn`, `scenes/truck.tscn` | `VehicleBody3D` vehicles with four wheels and greybox bodies |
| `scenes/player.tscn` | On-foot player using the Quaternius mannequin (see `CREDITS.md`) |
| `scripts/game.gd` | Owns the on-foot / in-vehicle state, entering and leaving vehicles |
| `scripts/player.gd` | Third-person on-foot controller: walk, run, jump, punch |
| `scripts/car.gd` | Arcade driving: throttle, brake, boost, speed-tapered steering |
| `scripts/heli.gd` | Arcade helicopter |
| `scripts/city.gd` | Procedurally builds the baseline grid city (roads, sidewalks, towers) — a fixture to be replaced by Harare data, per the audit |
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

# Benchmark v1 on the fixed spawn-road route -> JSON metrics
godot --path . -- --benchmark --benchmark-out=res://docs/benchmarks/benchmark_v1.json
```

Select a quality preset for any run with `--quality=low|medium|high`
(default `medium`, today's look). The committed benchmark baseline and
its limits are in [`docs/benchmarks/BASELINE_V1.md`](docs/benchmarks/BASELINE_V1.md);
CI (`.github/workflows/validate.yml`) runs the import, probes and all
assertion modes on every push/PR. M1 design, evidence and remaining
limitations (first GitHub run and a real release-export smoke are still
outstanding) are in
[`docs/audits/M1_ENGINEERING_FOUNDATION.md`](docs/audits/M1_ENGINEERING_FOUNDATION.md).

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
