# Harare traversal & vehicles (Ticket 008, M5)

Player locomotion, the initial vehicle roster, safe LHT entry/exit and
per-category cameras on the production Harare runtime world
(`scenes/world.tscn`, Tickets 006–007). This document records what was
implemented and verified headlessly; §6 lists what still needs manual /
physical-device inspection. No renderer, minimum-device or frame-rate
claim is made (M2 remains open), and no traffic/pedestrian simulation is
introduced (M4d / rd-traffic remains separate).

## 1. Locomotion states & transition rules

Implemented in `scripts/player.gd` (`OnFootPlayer`) as an explicit state
enum evaluated every physics frame from **actual motion** (horizontal
speed, floor contact, vertical velocity) plus the `run` intent only where
noted — never from button state alone (`refresh_locomotion()` /
`compute_locomotion_state()`; unit-testable without physics timing).

| State | Enter condition | Clip (Godot-imported name) |
|---|---|---|
| `IDLE` | grounded, horizontal speed < 0.5 m/s | `Idle` (loop) |
| `WALK` | grounded, ≤ `walk_speed + 0.5` m/s (4.2 m/s walk) | `Walk` (loop) |
| `JOG` | grounded, faster than walk but (below sprint speed **or** `run` released while decelerating) | `Jog_Fwd` (loop) |
| `SPRINT` | grounded, speed ≥ `run_speed − 1.2` m/s **and** `run` held | `Sprint` (loop) |
| `JUMP` | airborne, `velocity.y > 0.8` m/s (rising) | `Jump` |
| `FALL` | airborne otherwise | `Jump` (no dedicated fall clip exists in the UAL library; state is distinct so a future clip drops in) |
| `LAND` | grounded contact after ≥ 0.12 s airborne **and** ≤ −2.0 m/s fall speed, for the `Jump_Land` clip length (clamped 0.2–0.6 s) | `Jump_Land` (one-shot) |

Rules that prevent stale/flickering animation:

- Acceleration through the jog band shows `Jog_Fwd` on the way up to
  sprint and on the way down after releasing SHIFT (velocity-driven).
- Direction reversal changes heading (camera-relative, `turn_speed`
  lerp) but not the speed state — no idle flicker mid-reversal.
- `floor_snap_length = 0.5` keeps contact on sloped/terrain-seam ground
  (10 m heightfield spacing) instead of false airborne frames;
  `safe_margin = 0.08`, `floor_block_on_wall = true` unchanged otherwise.
- Landing requires a genuine fall; kerb-height steps do not trigger it.
- Punch (`Punch_Jab`) is a one-shot that locomotion does not override
  while it plays (pre-existing contract preserved).
- `reset_locomotion()` (zero velocity, clear airborne/land/punch timers,
  `IDLE`) is called on respawn (`world_runtime.gd`), vehicle exit and
  entered-vehicle cleanup (`game.gd`), so no stale airborne/land state
  survives a control-mode change or teleport.

Clips were verified against Godot's **imported** `AnimationPlayer` in
`assets/characters/UAL1_Standard.glb` (43 clips; `scripts/tools/list_anims.gd`):
`Idle`, `Walk`, `Jog_Fwd`, `Sprint`, `Jump`, `Jump_Land`, `Punch_Jab` all
resolve under their coded names (the importer strips raw-GLB `_Loop`
suffixes — the M0 finding, re-confirmed for this ticket).

**GLB trimming:** the source GLB (7.3 MB, 43 clips, 7 used) was left
intact. Godot's scene importer does not expose a reproducible,
non-destructive per-clip strip in the committed `.import` params that we
verified end-to-end in this environment, and hand-editing import
subresources risks breaking referenced clips; the ticket permits leaving
assets intact with this recorded reason. Trimming remains a possible
future optimisation (measure import/load impact there first).

Character asset licence unchanged: Quaternius UAL1, CC0
(`CREDITS.md`, `assets/characters/LICENSE-Quaternius-UAL.txt`).

## 2. Vehicle roster & configuration schema

One data source: `scripts/vehicle_roster.gd` (`VehicleRoster.CONFIGS`),
keyed by stable type id. Scenes carry only `vehicle_type_id`;
`car.gd._apply_roster_config()` applies tuning in `_ready()` (single
controller for all categories — no per-class branches). The helicopter
(`ControllableRigidVehicle`) is unchanged and not part of the roster.

| id | Display name | Scene | Placeholder? | Mass | Collision proxy (W×H×L, m) | Engine force | Top / boost top km/h | Brake | Steer lock |
|---|---|---|---|---|---|---|---|---|---|
| `sedan` | Sedan | `scenes/car.tscn` (existing) | No (pre-existing greybox) | 1250 kg | 1.9×1.1×4.2 | 2600 | 175 / 265 | 45 | 0.50 rad @ 3.2 rad/s |
| `pickup` | Pickup (bakkie) | `scenes/pickup.tscn` (new) | **Yes — procedural placeholder** (cab + open bed) | 1650 kg | 2.0×1.7×5.3 | 3800 | 155 / 190 | 70 | 0.48 rad @ 2.6 rad/s |
| `kombi` | Kombi (minibus) | `scenes/kombi.tscn` (new) | **Yes — procedural placeholder** (single-box minibus) | 2300 kg | 2.0×2.2×5.6 | 5200 | 135 / 165 | 95 | 0.42 rad @ 2.2 rad/s |
| `truck` | Heavy truck | `scenes/truck.tscn` (existing) | Yes (pre-existing greybox cargo truck) | 3800 kg | 2.4×2.4×6.6 | 9000 | 115 / 150 | 120 | 0.45 rad @ 2.4 rad/s |

Schema per category (`VehicleRoster.REQUIRED_KEYS`, validated by
`validate_all()` / `validate_config()`): stable `id`, `display_name`,
`category`, `scene_path`, `placeholder` flag, `mass_kg`,
`collision_size_m` (vehicle-local metres: x = width, y = height,
z = length, −Z forward), `collision_centre_local`, `max_engine_force`,
`top_speed_kmh`, `boost_force_multiplier`, `boost_top_speed_kmh`,
`reverse_force_factor`, `max_brake_force`, `coast_brake`,
`max_steer_angle_rad`, `steer_speed_rad_s`, `high_speed_steer_factor`
(steering taper at speed), `self_right_delay_s`,
`driver_anchor_local`, `enter_distance_m`, `camera_distance_m`,
`camera_height_m`.

**Units & assumptions.** Speeds are km/h; steer angles radians, steer
rate rad/s; mass kg. Engine/brake forces are Godot `VehicleBody3D`
force units with the exact semantics `car.gd` already used — the sedan
row reproduces the pre-roster `car.tscn` exports **exactly** (regression
baseline for `--drive`/`--boost`/benchmark). Other rows are gameplay
tuning chosen so categories are measurably distinct (heavier/longer →
more force, lower top speed, slower steering, stronger brakes); they are
**not** calibrated against real vehicles and no empirical source is
claimed. Differentiation is asserted in GUT (mass/length ordering,
truck steering/top-speed below sedan, pickup ≠ renamed sedan).

Collision proxies are independent `BoxShape3D` bodies sized from the
config (asserted scene-vs-config in GUT); visuals are lightweight Godot
primitives per the project's placeholder-art policy. No branded or
authentic local models are claimed.

## 3. Entry/exit & driver-anchor policy (Zimbabwe LHT)

Zimbabwe drives on the **left** and vehicles are **right-hand drive**:
the driver sits on the vehicle's right (+X local when facing −Z).
Nothing is mirrored and road geometry is untouched.

- Each scene carries an explicit `DriverAnchor` `Marker3D` whose local
  position must match `driver_anchor_local` in the roster (warned on
  drift; asserted in GUT). Anchors: sedan (0.45, 0.35, −0.35),
  pickup (0.48, 0.45, −1.45), kombi (0.48, 0.50, −1.70),
  truck (0.55, 0.60, −2.35) — all x > 0, inside the collision footprint.
- **Entry** (`game.gd`): nearest vehicle within its per-category
  `enter_distance_m` (centre distance), entered through the normal
  `interact` path (keyboard E and touch ENTER are the same InputMap
  action). The player is placed at the driver anchor
  (`place_player_at_driver_anchor()`), locomotion is reset, on-foot
  physics/collision disabled — never simultaneous player + vehicle
  control. While driving, `GameState._process` keeps the hidden player
  body at the anchor of the moving vehicle. The entry point used by
  prompts/scripts/tests is just outside the driver door
  (`get_entry_point_global()`).
- **Exit** (`HarareWorldRuntime.find_safe_exit_position`): ordered
  candidates from `VehicleRoster.exit_candidates()` — **driver-side
  first** (beside the anchor, scaled to the category proxy), then
  driver-side fore/aft, passenger side, far sides, front, back. Strict
  pass requires: finite terrain, outside every building footprint,
  ground within a 4 m downward ray, player capsule clear of all other
  collision (exiting vehicle excluded by RID), and outside the vehicle
  proxy. A second pass keeps terrain/footprint safety when physics
  probing is unavailable (offline queries); the legacy fixed offset is
  only the final fallback when no runtime is present, and even then the
  first candidate clear of the proxy is used.
- **Cleanup:** if the driven vehicle is freed, `GameState` clears
  `driving`, restores the player and resets locomotion (no hidden-player
  limbo). Vehicle respawn (`car.gd` R) and player respawn (Harare spawn
  + tile reload) keep their Ticket 007 behaviour; roster vehicles respawn
  to their own pinned lane transforms.

## 4. Camera behaviour

`FollowCamera.mount_for_subject()` returns per-category mounts from the
roster (sedan reproduces the legacy 9.0 m / 3.4 m exactly):
on foot 5.0 m / 1.6 m; sedan 9.0/3.4; pickup 10.0/3.9; kombi 11.0/4.4;
truck 12.0/4.8. Speed-based FOV widening, pitch clamps and the
building/terrain occlusion clamp from Ticket 007 are unchanged and apply
at every mount. Mounts are asserted in GUT and printed by
`--roster-check`.

## 5. Harare spawns & traversal notes

- Sedan spawn is **unchanged** (Ticket 007 lane
  `s345302563_n281619039_n282833190/F0`, left-hand lane geometry from the
  package — `--world-drive-check` cross-tile regression preserved).
- Pickup/kombi/truck spawn deterministically (`_find_roster_spawns()`):
  distinct nearby northbound lanes (own segments, sorted by distance to
  the player spawn, then straightness, then lane id), placed on the lane
  centreline heading along travel with 70 m terrain/building corridor
  checks and ≥15 m / ≥12 m separation from the sedan / each other. A
  same-lane-ahead fallback exists (flagged `roster_fallback_used`) but
  was not needed: current placements are separate lanes for all three.
- `--roster-check` drives **each** category 150 physics frames (≈2.5 s)
  on its real lane in the production scene: measured along-heading
  17.7–21.7 m, cross-axis ≤0.14 m, max 48–55 km/h, upright ≥1.00, safe
  exit outside the proxy each time; at least one vehicle crosses a
  streamed tile boundary during the run.
- Lanes are the package's directed left-hand lanes (SCHEMA §4); no
  wrong-way spawn is introduced by controls (vehicle forward is −Z,
  `car.gd` throttle sign convention unchanged from M0).

## 6. Known limitations & manual/device checks still required

- **Placeholder vehicles**: pickup/kombi bodies are obvious procedural
  greyboxes (labelled `placeholder: true`); sedan/truck are the
  pre-existing greyboxes. No interiors, doors, passengers, damage or
  branding (non-goals). The seated player at the driver anchor is inside
  the opaque placeholder cabin, so the `driver` screenshot shows the
  occupied sedan from outside — a visible seated figure needs a cabin/
  interior pass that is out of scope here.
- **Headless physics limits**: GUT entry/exit uses frozen fixtures (no
  ground plane in the test scene) to assert placement logic
  deterministically; real entry/exit motion, suspension settle and
  moving-vehicle entry are covered only at scene level by
  `--roster-check` / `--walk` / `--drive` under Xvfb-llvmpipe.
- **Traverse feel** (accel/brake/steer speeds, camera distances) is tuned
  by config ranges and the scripted harness, not by human judgement on
  device: a manual drive of each category (curves, junctions,
  roundabouts, one-way segments) and on-foot slope/seam checks in dense
  areas are still required. Junction/roundabout *driving* is only
  exercised insofar as spawn lanes are straight today.
- **Touch**: prompts and buttons reuse the existing InputMap adapter
  (ENTER = `interact`); on-device touch acceptance remains the open M2
  flow (adapter-level tests pass; no device claim made).
- **Screenshots** are llvmpipe software-rendered production-scene
  captures (geometry/composition evidence, not performance).
- M2 renderer/device qualification and M4d (rd-traffic) remain open;
  ambient traffic/pedestrian spawners stay disabled in production.
