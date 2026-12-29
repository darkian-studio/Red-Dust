# Red Dust — M1 Engineering Foundation (Ticket 003)

M1 implementation report: InputMap migration, assertion-based capture
tests with real exit codes, release gating for the dev harness, a
headless CI validation workflow, typed vehicle/game/camera contracts,
the Low/Medium/High quality-preset skeleton, and Benchmark v1 on the
existing 322 m map. No Harare world work and no M2 renderer decision
were started. Existing driving/on-foot/helicopter behaviour is
preserved: every physics value in §5 matches the M0 baseline exactly
(same positions, speeds and upright values at the same frames).

- **Date:** 2026-12-29 (environment date)
- **Engine:** Godot **4.7.stable.official.5b4e0cb0f**, standard build,
  archive SHA-256 `0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c`
  (same pin as M0) — version verified by `godot --version` on every run.
- **Rendering for scenario runs:** Xvfb + Mesa llvmpipe software Vulkan,
  Forward+ (`Vulkan 1.4.354 - Forward+ - Using Device #0: Unknown -
  llvmpipe (LLVM 22.1.2, 256 bits)`), as in M0. Physics/behaviour
  evidence, not GPU performance evidence.

## 1. Verdict

**Partial — five of seven M1 items are implemented and verified in this
environment; two items have configuration/evidence in place but could
not be closed with a real-environment run here:**

1. **CI workflow (item 4):** `.github/workflows/validate.yml` is
   committed and every step was executed locally with the same pinned
   engine and commands (see §7). The first actual GitHub Actions run
   has not happened (this ticket does not push), so "workflow is green
   on GitHub" is **unverified**.
2. **Release gating (item 3):** the feature-tag override mechanism was
   verified against the installed engine's own resolution function
   (§4), and the harness self-disables under `template_release`. No
   Godot export templates are present in this environment, so **no real
   release export was produced or tested**; the end-to-end export smoke
   (export a release preset with templates installed, boot it, press
   F12 / pass `--walk`) remains outstanding.

`ROADMAP.md` therefore ticks the five verified items and leaves the
CI-green and release-gate checkboxes open with these notes. Everything
else in the M1 acceptance list is met with the evidence below.

## 2. InputMap migration (item 1)

All `[input]` actions live in `project.godot` (single definition site;
no script registers actions). Physical bindings are identical to the
pre-M1 hard-coded keys, including arrow-key alternatives. Letters use
`physical_keycode` (keyboard-position based, as the old `KEY_W` polls
behaved); special keys use `keycode`.

| Action | Binding(s) | Used by |
|---|---|---|
| `move_forward` | W, ↑ | player, car, heli |
| `move_back` | S, ↓ | player, car, heli |
| `move_left` | A, ← | player, car (steer), heli (yaw) |
| `move_right` | D, → | player, car (steer), heli (yaw) |
| `run` | SHIFT | player (run) |
| `boost` | SHIFT | car (boost) |
| `descend` | SHIFT | heli (descend) |
| `jump` | SPACE | player (jump) |
| `brake` | SPACE | car (brake) |
| `climb` | SPACE | heli (climb) |
| `interact` | E | game.gd enter/exit (`event.is_action_pressed`) |
| `punch` | F | player |
| `respawn` | R | car |
| `screenshot` | F12 | dev_capture (debug builds only) |
| `release_cursor` | ESC | follow_camera |

The SHIFT/SPACE actions are deliberately three separate actions bound
to the same physical key, because their *semantics* differ per context
(run/boost/descend; jump/brake/climb) — this is the documented mapping
in `project.godot`, and each script polls only its own action.
Mouse look (continuous `InputEventMouseMotion`) and click-to-recapture
remain raw mouse events in `follow_camera.gd`; they are continuous
pointer input, not discrete actions.

Migrated scripts: `player.gd`, `car.gd`, `heli.gd`, `game.gd`,
`follow_camera.gd`, plus `dev_capture.gd` synthetic input, which now
sends `InputEventAction` events for the same actions through
`Input.parse_input_event` — tests exercise exactly the InputMap path
gameplay polls. A repository grep after migration finds no `KEY_*`,
`Input.is_key_pressed` or hard-coded keycode handling left in
`scripts/` (only two `event is InputEventKey and event.echo` guards
that suppress key-repeat on `interact`/`screenshot`).

Verified in-engine: a probe dumped every action above with its
keycode/physical_keycode matching the table. SHIFT action matching was
also probed directly: a synthetic Shift key event (including one with
`shift_pressed=true`, as real hardware reports) engages a
`keycode=KEY_SHIFT` action, and `InputEventAction` holds actions for
`Input.is_action_pressed` exactly like keyboard events.

## 3. Assertion-based test harness (item 2)

`scripts/dev_capture.gd` modes `--walk`, `--drive`, `--boost`, `--fly`
now record initial/final positions and per-physics-frame samples
(speed, upright `basis.y.y`, boost engagement), print the familiar
telemetry lines plus a `measured:` summary, aggregate failures, and
`get_tree().quit(0|1)` accordingly. `--shot` fails non-zero when the
viewport texture/image is unavailable or `save_png` errors. Every mode
is bounded: entry timeout (240 frames), an absolute watchdog (1800
physics frames), and a 6 s capture watchdog that fails the run instead
of hanging.

Thresholds are ranges around the M0 observations (M0 report §5) and the
configured speeds, explained in code comments at `_evaluate()`:

| Mode | Key predicates (fail if violated) | M0 observed |
|---|---|---|
| walk | forward ≥ 25 m, cross ≤ 1.5 m, final speed ∈ [20, 40] km/h, min upright ≥ 0.85, subject is the on-foot player | 40.8 m, 0.0 m, 30.6 km/h, 1.00 |
| drive | forward ≥ 40 m, cross ≤ 2.0 m, max ≥ 50, final ∈ [50, 120] km/h, min upright ≥ 0.85, subject is `ControllableVehicleBody` | 66.2 m, 0.0 m, 80.9 km/h, 1.00 |
| boost | boost engaged ≥ 60 frames, forward ≥ 70 m, cross ≤ 3.0 m, max ≥ 100 km/h (non-boost baseline tops out at 80.9), final ≥ 70 km/h, min upright ≥ 0.75 — the z = −100 ramp launch (airborne y at frame 300) is expected, not a failure | 292 boost frames, 114.5 m, max 132.8 (127.2 at f240 sample), final 107.1 km/h, min upright 0.97 |
| fly | entered `ControllableRigidVehicle`, forward along initial heli facing ≥ 40 m, climb ≥ 10 m, cross ≤ 3.0 m, max ≥ 60 km/h, min upright ≥ 0.75 | 102.1 m, dy +29.9 m, 86.2 km/h, 0.99 |

Two extra asserting modes were added in the same harness:
`--quality-check` (applies Low/Medium/High, reads back actual values,
restores Medium) and `--contract-check` (every `vehicle`-group member
conforms to a typed contract; §6, result: 8 `ControllableVehicleBody`
+ 1 `ControllableRigidVehicle`).

**Deliberate negative test:** `--walk --test-invert-direction` flips
the expected forward direction (test-only flag in `dev_capture.gd`;
normal gameplay and release builds never see it). Observed: measured
forward −40.8 m, `FAIL: walk: forward displacement -40.8 m < 25.0 m
expected`, process exit **1**. CI runs this and requires the non-zero
exit (§7).

**Headless `--shot` negative evidence:** under Godot's dummy headless
driver the viewport image is null/empty; `--shot` now prints
`FAIL: --shot screenshot capture/save failed` and exits **1** (under
Xvfb/llvmpipe it exits 0). Screenshot-capable runs therefore still
require Xvfb/software Vulkan on GPU-less runners, as in M0.

## 4. Release gating for DevCapture (item 3)

Mechanism, verified against the installed Godot 4.7 binary (not docs
from memory):

- `project.godot` declares
  `DevCapture="*res://scripts/dev_capture.gd"` with the feature-tag
  override `DevCapture.template_release="res://scripts/dev_capture.gd"`.
- `ProjectSettings.get_setting_with_override_and_custom_features("autoload/DevCapture", feats)`
  — the same function the export pipeline uses to bake feature-resolved
  settings — was run on this project:
  `[]` → `*res://scripts/dev_capture.gd`; `["editor"]` → `*…`;
  `["template_debug"]` → `*…`; **`["template_release"]` → the plain
  path without the singleton `*`**. So a release export's baked config
  carries the autoload entry in its non-singleton form, while
  editor/debug/CI runs keep the enabled singleton.
- Defence in depth in `dev_capture.gd._ready()`: under
  `OS.has_feature("template_release")` the harness disables its
  process/physics/input processing and frees itself, so F12 and every
  test mode stay inert even if the node is instantiated in a release
  build. A name guard also disables the duplicate suffixed instance
  the editor creates for an override key (verified on this binary:
  each `autoload/*` key becomes its own node in the editor, so with
  override keys present only the canonical `DevCapture` instance runs;
  this was caught because the first implementation triple-logged every
  test line, and fixed by this guard — a good example of why the
  mechanism had to be exercised, not assumed).

**Limitation (explicit):** no export templates are installed in this
environment and none were downloaded, so **no release export was
produced**. The claim above rests on the engine's own feature-override
resolution on the real `project.godot`, plus the in-script guard. To
close this item fully: install the 4.7 export templates, export any
release preset, boot the exported binary, and confirm (a) no
`DevCapture` singleton/test behaviour (`--walk` must not run a test;
F12 must not capture), (b) the game otherwise runs normally. Debug,
editor and CI behaviour of the gate is verified (§5 all modes run from
the editor binary, which resolves the `.editor`-equivalent enabled
form).

## 5. Scenario results (items 1, 2, 5 evidence)

All run on Godot 4.7.stable.official.5b4e0cb0f under
`xvfb-run -a -s "-screen 0 1280x720x24"` with
`VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json`, exit codes as
shown. Positions/speeds are byte-for-byte the M0 values at every
sampled frame — input/contract migration changed no behaviour.

| Mode | Exit | Measured summary |
|---|---|---|
| `--shot` | 0 | screenshot saved (`boot.png`); headless-dummy run exits 1 as designed |
| `--walk` | 0 | forward 40.8 m, cross 0.00 m, 30.6 km/h, min upright 1.00 |
| `--drive` | 0 | forward 66.2 m, cross 0.00 m, final 80.9 km/h, min upright 1.00 |
| `--boost` | 0 | boost 292 frames, forward 114.5 m, max 132.8 km/h, final 107.1 km/h airborne off the ramp, min upright 0.97 |
| `--fly` | 0 | forward 102.1 m along heli facing, climb +29.9 m, 86.2 km/h, min upright 0.99 |
| `--walk --test-invert-direction` | **1** | `FAIL: walk: forward displacement -40.8 m < 25.0 m expected` |
| `--quality-check` | 0 | Low/Medium/High read-backs match §8 table; Medium restored |
| `--contract-check` | 0 | 8× ControllableVehicleBody, 1× ControllableRigidVehicle, player typed |
| `--benchmark` | 0 | JSON written, §9 |

Also run clean: `godot --headless --path . --import` (exit 0, after
`rm -rf .godot`), `list_anims.gd` (exit 0, 43 clips),
`list_mats.gd` (exit 0). Regenerated screenshots were inspected during
the runs and then restored (`git checkout -- screenshots/`) to keep
the diff free of binary churn.

## 6. Typed contracts (item 5)

New contract bases in `scripts/contracts/`:

- `ControllableVehicleBody extends VehicleBody3D` — car/truck contract:
  `active` (setter → `_apply_active()` hook), `boosting`,
  `get_speed_kmh()`, plus the `body_color` export used by
  `parked_cars.gd`. `car.gd` now extends it; truck reuses `car.gd` and
  inherits the same contract.
- `ControllableRigidVehicle extends RigidBody3D` — helicopter contract
  with the identical member API; `heli.gd` extends it and implements
  `_apply_active()` (gravity_scale 0.3/1.0, replacing its old custom
  setter).

Why two bases: GDScript has single inheritance, and `VehicleBody3D`
(car) and `RigidBody3D` (heli) have no common script base both could
extend without changing the heli's physics type. The sibling bases
carry identical APIs, and every consumer reaches them through
statically checked casts — this is the documented unavoidable Godot
typing limitation, handled at the one place that needs the union:

- `game.gd` (`class_name GameState`): `driving` is stored as the common
  engine supertype `RigidBody3D`; all contract access goes through
  `set_vehicle_active()`, `get_active_speed_kmh()`,
  `is_active_boosting()`, `is_driving()` and the typed
  `_contract_vehicles()` — each internally `is`-checked to a contract
  class (player via `class_name OnFootPlayer` in `player.gd`).
  `vehicle.active = …` on untyped group members is gone.
- `follow_camera.gd` (`class_name FollowCamera`): `_game: GameState`;
  FOV uses `game.get_active_speed_kmh()`.
- `player.gd`: the `"yaw" in cam` duck-type check is replaced by
  `cam as FollowCamera` and its typed `yaw`.
- `hud.gd`: `_game: GameState`; speed/boost read through the GameState
  accessors.
- `parked_cars.gd` / `dev_capture.gd`: typed casts when instantiating
  or searching vehicles.

Behaviour preserved: enter/exit, nearest-vehicle selection, parked
deactivation, speed display, camera follow/FOV — verified by the
identical §5 physics values and the `--contract-check` mode.

## 7. CI validation workflow (item 4)

New `.github/workflows/validate.yml` ("Godot project validation");
the OpenCode ticket runner workflow is untouched. It triggers on push,
pull_request and manual dispatch, and:

1. installs Mesa software Vulkan + Xvfb (`apt-get install
   mesa-vulkan-drivers vulkan-tools xvfb`),
2. downloads the pinned Godot 4.7-stable Linux zip, verifies it against
   the recorded SHA-256 (`0b1a6c54…73c`, the M0/GitHub-release digest),
   and asserts `godot --version` equals `4.7.stable.official.5b4e0cb0f`,
3. clean-imports headlessly (`rm -rf .godot` first — no generated-state
   cache that could hide import failures; no caching is used at all),
4. runs `list_anims.gd` and `list_mats.gd`,
5. runs `--quality-check`, `--contract-check`, `--walk`, `--drive`,
   `--boost`, `--fly`, `--shot` under Xvfb/llvmpipe with per-test
   `timeout 180`,
6. runs the deliberate negative test and **fails the job if it exits
   0**,
7. runs a smoke `--benchmark` to a temp path (never overwriting the
   committed baseline), uploads logs on failure and the benchmark JSON
   on success.

Every step above was executed locally in this environment with the
same engine/pin/commands and the results in §5/§9. **Not verified:**
the GitHub-hosted run itself (first push/PR with this workflow) — the
ROADMAP checkbox stays open until that run is green.

## 8. Quality presets (item 6)

`scripts/quality_presets.gd` (`class_name QualityPresets`, node in
`world.tscn`, group `quality_presets`) is the single central applier.
Select with `--quality=low|medium|high` (or `--quality-low` etc.) or
`apply_preset(name)`; `get_active_settings()` returns the actual
read-back (viewport/environment/sun values plus renderer support).
Default is Medium. Presets touch only rendering: no physics tick,
movement, handling or gameplay value changes (the `--walk/--drive/
--fly` physics values are identical under the default preset, and the
preset code has no simulation hooks).

| Setting (Godot 4.7 property) | Low | Medium (today) | High |
|---|---|---|---|
| Resolution scale (`Viewport.scaling_3d_scale`; also recorded to `rendering/scaling_3d/scale`) | 0.75 | 1.0 | 1.25 |
| MSAA 3D (`Viewport.msaa_3d`; `rendering/anti_aliasing/quality/msaa_3d`) | 0 = disabled | 2 = 4× (matches `project.godot`) | 3 = 8× |
| Directional shadow atlas (`RenderingServer.directional_shadow_atlas_set_size`) | 1024 | 4096 | 8192 |
| Shadow reach (`DirectionalLight3D.directional_shadow_max_distance`) | 120 m | 260 m (world.tscn Sun) | 400 m |
| SSAO (`Environment.ssao_enabled`) | off | on (world.tscn) | on |
| Glow (`Environment.glow_enabled`) | off | on (world.tscn) | on |

Low keeps shadows, fog, sky and tonemapping — it simply renders at
lower resolution with cheaper shadows and no SSAO/glow, so it stays
visually coherent (a baseline, not the M7 Low art pass). SSAO/glow are
only applied where the renderer supports them (`forward_plus`/
`mobile`); elsewhere the applier logs a warning, forces them off, and
`get_active_settings()` reports `post_effects_supported: false` with
the actual (off) values — unsupported features are never silently
claimed active. Known API limit: Godot 4.7 has no getter for the
directional shadow atlas size, so read-back reports it as
*requested*; the `--quality-check` mode asserts requested values for
the atlas and actual read-back values for everything else (all matched
in §5). The project-wide renderer was not changed (M2 scope).

## 9. Benchmark v1 (item 7)

Command (fixed route — see `docs/benchmarks/BASELINE_V1.md` for the
full write-up): `--benchmark --benchmark-out=<path>`. It reuses the
`--drive` path (spawn car entered normally, held `move_forward`), with
120 physics frames of warm-up excluded and the remaining 180 physics
frames (nominal 3.0 s) sampled for process frame time, draw calls
(`RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME`) and memory
(`Performance.MEMORY_STATIC`, `RENDERING_INFO_TEXTURE_MEM_USED`).

Committed baseline: `docs/benchmarks/BASELINE_V1.md` +
`docs/benchmarks/benchmark_v1.json` (schema `red-dust-benchmark-v1`).
Headline row (software renderer — **not** comparable to hardware):

| Metric | Value |
|---|---|
| Environment | Godot 4.7-stable `5b4e0cb0…`, Linux, Intel Xeon 6973P-C runner, Forward+ on llvmpipe (**software**), 1280×720, Medium |
| Samples | 22 |
| Frame time avg / p95 | 133.63 ms / 141.09 ms (7.48 FPS avg) |
| Draw calls avg / max | 635.8 / 736 |
| Static memory avg | 75,761,031 B (≈72.3 MiB) |
| Texture memory reported | 215,173,888 B (≈205.2 MiB) |

All JSON fields are sampled in-process or explicitly
`unavailable`/`unknown`; nothing is estimated. The low sample count is
a direct consequence of llvmpipe's ~7.5 FPS here and is stated in the
baseline report.

## 10. Changes

| Area | Files |
|---|---|
| InputMap | `project.godot` [input] (15 actions); `player.gd`, `car.gd`, `heli.gd`, `game.gd`, `follow_camera.gd`, `dev_capture.gd` migrated |
| Assertion harness | `scripts/dev_capture.gd` (rewritten): walk/drive/boost/fly asserts + exit codes, `--quality-check`, `--contract-check`, `--benchmark`, negative-test flag, bounded watchdogs, capture failure ⇒ non-zero |
| Typed contracts | `scripts/contracts/controllable_vehicle_body.gd`, `scripts/contracts/controllable_rigid_vehicle.gd` (new); `car.gd`, `heli.gd`, `game.gd`, `follow_camera.gd`, `player.gd`, `hud.gd`, `parked_cars.gd` |
| Quality presets | `scripts/quality_presets.gd` (new); `scenes/world.tscn` (node) |
| Release gating | `project.godot` [autoload] feature-tag override; guards in `dev_capture.gd` |
| CI | `.github/workflows/validate.yml` (new; ticket runner untouched) |
| Benchmark | `docs/benchmarks/BASELINE_V1.md`, `docs/benchmarks/benchmark_v1.json` (new) |
| Docs | `README.md`, `ROADMAP.md`, `docs/ARCHITECTURE.md`, this report |

Deliberately not changed: gameplay tuning, scenes' physics/content,
renderer, export presets (none exist; M2), traffic/peds/city, chase
camera, and the OpenCode ticket-runner workflow. No test was weakened:
thresholds are ranges around measured M0 behaviour, and the harness
fails on missing nodes, failed entry, wrong direction, flipping, and
missing boost.

## 11. Remaining limitations / next steps

- **GitHub Actions:** first run of `validate.yml` must be observed
  green (it was executed locally step-for-step here, not on GitHub).
- **Release export:** produce a real export with the 4.7 templates and
  confirm DevCapture/F12 exclusion end-to-end (§4); consider also
  checking the baked PCK config.
- **Benchmark n:** llvmpipe yields only ~22 samples in the 3 s window;
  a hardware baseline (M2) will supersede these numbers — keep the
  route/window identical for comparability.
- **Godot typing limit:** the vehicle contract is two sibling bases
  (§6); consumers needing the union must go through `GameState`'s
  checked accessors.
- Touch/gamepad input, settings UI, and renderer/device quality
  defaults remain M2+ scope, as planned.
