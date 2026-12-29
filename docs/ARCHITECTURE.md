# Red Dust — Target Architecture (proposal)

Status: **proposal derived from `docs/audits/BASELINE_AUDIT.md` (Ticket 001).**
Mostly not implemented yet; this document defines the boundaries the
next tickets build toward. **M1 implemented** (Ticket 003, see
[`audits/M1_ENGINEERING_FOUNDATION.md`](audits/M1_ENGINEERING_FOUNDATION.md)):
InputMap actions, typed vehicle/game/camera contracts, the
quality-preset skeleton, the asserting dev harness with benchmark mode,
release gating for DevCapture, the headless CI workflow, and Benchmark
v1. Sections below mark those parts as implemented; everything else
remains proposal. Verdict it implements: *retain (Godot 4.7 codebase
and scaffolding) with targeted changes; replace the procedural-grid world.*
Ticket 004 added an evidence layer ([`audits/OSS_LANDSCAPE.md`](audits/OSS_LANDSCAPE.md),
[`OSS_ADOPTION_ARCHITECTURE.md`](OSS_ADOPTION_ARCHITECTURE.md),
[`OSS_INTEGRATION_ROADMAP.md`](OSS_INTEGRATION_ROADMAP.md)): §6 below separates
**confirmed decisions** (from the audit/roadmap) from **audit recommendations**
(candidate verdicts). No candidate below is an architectural dependency until
its named spike passes; unresolved choices stay deferred in §5.
**Ticket 005 (M2)** added platform evidence
([`audits/M2_PLATFORM_QUALIFICATION.md`](audits/M2_PLATFORM_QUALIFICATION.md)):
export presets/builds are now real and verified locally, GUT is integrated
dev-only, a touch prototype exists, and the SSAO/renderer feature map was
corrected from engine evidence — but the renderer/minimum-device decision
and all physical-device gates remain **open/deferred**, and M1's hosted-CI
gate is still unobserved. Sections below mark M2 additions as such; nothing
in M2 promoted a candidate to a dependency (Terrain3D and Traffic Sim both
remain deferred, for different evidenced reasons).

## 1. Principles

1. **Data-driven world.** Harare layout comes from a pinned, attributed
   geographic snapshot converted offline into runtime tiles. Code never
   invents street layout at runtime (the current `scripts/city.gd` lattice
   becomes a disposable test fixture only).
2. **Simulation is preset-independent.** Quality tiers change resolution,
   shadows, density and counts — never physics tick, lane handedness,
   routing correctness, or mission logic.
3. **Low preset is art-directed first.** The lowest tier must look coherent
   on its own (palette, fog, silhouettes); higher tiers add fidelity.
4. **One shared codebase, platform adapters at the edges.** PC and Android
   run the same GDScript/scenes; renderer choice, input devices and
   quality defaults are per-platform configuration, decided by measurement
   (Roadmap M2), not assumption.
5. **Everything scriptable.** Boot, traversal, benchmark and export smoke
   tests run headless with asserts and exit codes (extending the current
   `scripts/dev_capture.gd` harness, which today only prints logs).
6. **Metre truth, tile-local floats.** 1 unit = 1 m; geographic coordinates
   exist only in the offline pipeline. Runtime positions are relative to
   their streaming tile's origin.

## 2. System map

```
                ┌──────────────────────────────────────────────┐
  Offline       │ World-data pipeline (tools, not shipped)     │
  (per build)   │ geo snapshot → projection → road graph →     │
                │ tiles: terrain / buildings / roads / scatter │
                └───────────────┬──────────────────────────────┘
                                │ attributed tile packages
  Runtime       ┌───────────────▼──────────────────────────────┐
                │ Streaming (tiles in/out around player)       │
                │  ├─ Terrain + ground materials               │
                │  ├─ Buildings (merged meshes, facade styles) │
                │  ├─ Road meshes + lane graph (LEFT-hand)     │
                │  └─ Scatter: vegetation, furniture (MultiMesh)│
                └──────┬──────────────────┬────────────────────┘
                       │                  │
        ┌──────────────▼───┐   ┌──────────▼──────────────────┐
        │ Simulation       │   │ Gameplay                    │
        │ player, vehicles,│   │ missions, interactions,     │
        │ traffic router,  │◄──┤ world state, economy hooks  │
        │ pedestrians      │   │ (interfaces only at first)  │
        └──────────────┬───┘   └─────────────────────────────┘
                       │
        ┌──────────────▼─────────────────────────────────────┐
        │ Platform: InputMap actions (kb/mouse·touch·pad),    │
        │ camera rig, HUD/UI, audio buses, settings, save,    │
        │ quality tiers, renderer selection, debug/bench      │
        └─────────────────────────────────────────────────────┘
```

## 3. What is preserved, refactored, replaced

| Area | Disposition (from audit §2.9) |
|---|---|
| Godot 4.7, GDScript, Forward+ desktop path | **Preserve**; pin version, add export presets (M0/M2) |
| Car/truck driving model (`car.gd` exports, `car.tscn`/`truck.tscn`) | **Preserve feel**, refactor input + enter/exit |
| Player `CharacterBody3D` + camera-relative movement | **Preserve**, repair animation clips, InputMap |
| Character GLB (Quaternius CC0) | **Preserve for prototype**; trim unused clips/assets in M5 |
| `game.gd` active-vehicle state | **Refactor** into a typed vehicle interface — **done in M1** (`ControllableVehicleBody`/`ControllableRigidVehicle` + `GameState` accessors; collision/touch still future) |
| Follow camera orbit | **Refactor**: collision, touch, explicit contract (drop `"yaw" in cam` duck-typing) — typed contract **done in M1** (`FollowCamera.yaw`); collision/touch still future |
| Facade/ground shader concepts | **Carry forward** as styles inside the new material system |
| Shared-material lamp pattern | Carry forward into scatter/MultiMesh |
| `dev_capture.gd` + `scripts/tools/` | **Preserve & extend**: asserts, exit codes, benchmark mode, release gating — **done in M1** (see §4.8) |
| `city.gd` grid generator, ground shader grid maths | **Replace** (fixture only) |
| Traffic grid router, ped rectangle loops | **Replace** with graph-based agents |
| Hard-coded `KEY_*` polling everywhere | **Replace** with InputMap actions — **done in M1** (`project.godot` `[input]`, 15 actions) |
| HUD labels | **Replace** with scalable, touch-aware UI |
| Chase camera | **Archive** (unused today) |
| Helicopter | Retain code; **out of first-release scope** pending later decision |

## 4. Subsystem design

### 4.1 World data (offline pipeline → shipped tiles)

- **Inputs:** pinned snapshots of road/building/landuse/water data and an
  elevation source, each with recorded licence + attribution (§5.5 of the
  audit; verified per-source before inclusion, recorded in a provenance
  file shipped alongside the data).
- **Projection:** local origin near Harare CBD; projected metre CRS
  (UTM 36S-class, EPSG:32736 — pin exact choice in the pipeline ticket);
  output per tile in tile-local coordinates. Lat/lon never enters scenes.
- **Road graph (the core asset):** nodes (junctions/endpoints) and edges
  (road segments) carrying width, lanes, one-way, sidewalks, crossings.
  Lane geometry is **left-hand** for Zimbabwe. Junctions merged from raw
  intersection points. Where source data lacks sidewalks/crossings, rules
  generate them and the output records that they are generated.
- **Terrain:** heightfield tiles; building/road pads flattened into the
  heightfield so vehicles/peds don't clip slopes unrealistically.
- **Buildings:** footprints extruded by source levels/height where
  present, otherwise typology-estimated heights (flagged as estimates in
  pipeline output). Each building gets: footprint, height, use/class,
  facade style id — the *authorship* layer (§4.3) costumes them.
- **Outputs:** per-tile packages — terrain mesh+collision, merged building
  meshes+collision, road meshes, scatter seeds (vegetation/furniture with
  density budgets per quality tier), graph slice, provenance/attribution.

### 4.2 Runtime streaming & world composition

- Tiles load/unload around the player (radius/size set by the M2/M4 spikes
  and device tiers); synchronous `_ready()`-builds-everything (today's
  `city.gd` pattern) is banned for world-scale content.
- Per tile: merged static meshes + merged collision (not hundreds of
  bodies), MultiMesh/instancing for lamps/trees/furniture, visibility
  ranges for LOD. Physics bodies exist only in loaded tiles.
- Identity rule: the same tile looks like the same Harare place at every
  preset; tiers change fidelity/density, never layout (§6 of audit).

### 4.3 Rendering & materials

- **Facade styles, not one shader:** a small library of Zimbabwean building
  typologies (CBD tower, low-rise brick suburbia, council flats, commercial
  edge, informal construction) combining the current procedural-facade
  technique with textured variants where budgets allow. Layout (footprint/
  height) comes from data; costume comes from style + seeded variation.
- **Ground:** landuse-driven materials (asphalt with *graph-drawn* markings
  replacing the grid-modulo shader, red earth, paving, grass, water).
- **Vegetation:** jacaranda/msasa-type trees etc. as instanced low-poly
  impostors with per-tier density; authored silhouettes first (§6.2).
- **Vehicles/characters:** greybox → authored models later; collision
  proxies stay simple boxes/capsules independent of visual fidelity.
- **Lighting:** ProceduralSky/DirectionalLight retained as the base; fog
  and palette art-directed at the low tier; day-cycle is a later decision
  (today's always-lit windows/lamps would need to follow it).

### 4.4 Simulation

- **Fixed physics tick** (`project.godot` gravity 14.0 retained initially —
  everything is tuned against it); quality tiers never alter the tick.
- **Player:** `CharacterBody3D`, camera-relative, animation state machine
  driven by verified clip names with blend times (repair first, M0/M5).
- **Vehicles:** player vehicles stay physical `VehicleBody3D` (wheels,
  suspension as in `car.tscn`); a typed interface replaces duck-typing:
  `active`, `get_speed_kmh()`, `boosting` (optional), enter/exit anchors,
  safe-exit placement with overlap/ground checks. Truck-style reuse via
  exported tuning is the model for new vehicle types (incl. kombi-class
  minibuses when content arrives).
- **Traffic agents:** graph-routed (origin→destination path on the lane
  graph, left-hand), kinematic movement with physical collision (keeping
  today's stun/recover idea), junction yield rules, car-following via
  perception (not a single binary ray), wheels/steering animated.
  Agent counts scale by tier/distance; routing correctness does not.
- **Pedestrians:** graph/navmesh routes (sidewalks, crossings, destinations),
  local avoidance/separation, population spawned around the player;
  reaction to vehicles/punch kept as a simple state (`knock()` seam).
- **Camera:** orbit rig with collision raycast/pull-in, touch orbit,
  explicit target-yaw API consumed by the player (no duck-typing).

### 4.5 Gameplay (interface-first; content later)

- World-state owns: player possession (on-foot ↔ vehicle, as `game.gd`
  today), mission/objective state, interaction registry (enter vehicles,
  pickups, ramp-type toys later), time/resources hooks.
- First playable slice (Roadmap M6): spawn → on-foot → enter vehicle →
  drive a route → complete an objective → reset/save. No mission system
  is designed in detail until the world slice exists to put it in.

### 4.6 Platform, input, UI

- **InputMap actions** — **M1 implemented** for keyboard/mouse:
  `move_forward/back/left/right`, `run`/`boost`/`descend` (SHIFT per
  context), `jump`/`brake`/`climb` (SPACE per context), `interact`,
  `punch`, `respawn`, `screenshot`, `release_cursor`, all in
  `project.godot` `[input]` with the pre-M1 physical bindings unchanged.
  dev_capture synthetic input sends the same actions, so tests exercise
  the player path. **M2 touch prototype implemented**
  (`scripts/touch_controls.gd`): left virtual stick, right-side look-drag
  (`FollowCamera.apply_look_delta`), context buttons (jump/brake/climb,
  run/boost/descend, enter/exit, punch, pause) — all through the same
  InputMap actions, safe-area-aware layout, inputs released on focus
  loss/pause. Verified at adapter/unit level (GUT) and by emulator
  launch-smoke only; the on-device acceptance flow remains open (M2 audit
  §C3). Gamepad remains future work.
- **UI:** anchored/scalable HUD (Godot containers/anchors, safe-area
  margins), settings screens (quality, input), attribution/credits screen
  carrying MIT + CC0 + geo-data attributions into shipped builds.
- **Audio:** bus layout + procedural/licensed audio later; no assets now
  (none exist). Engine/footstep/ambience hooks reserved in vehicle/player.
- **Persistence:** two separate stores — *settings* (quality, input,
  volume; written immediately, device-local) and *savegame* (player
  position/possession, mission state; versioned schema, atomic write).
  Neither exists today; schema designed with M6, not before.

### 4.7 Quality tiers & renderer strategy

- Tiers: **Low / Medium / High** — **M1 skeleton implemented**
  (`scripts/quality_presets.gd`: resolution scale, MSAA, shadow
  atlas/reach, SSAO/glow; Medium = today's look; `--quality=…` to select,
  read back via `--quality-check`), with per-platform defaults (Android and
  PC may default differently, M2) and per-tier knobs as in audit §6.2:
  resolution scale, MSAA, shadow distance/atlas, SSAO/glow/reflection
  probes, texture-size caps (import overrides), vegetation/particle
  density, LOD distances, streamed-tile radius, agent counts.
- Renderer per platform is an **M2 spike decision** with three candidates
  (Forward+ / Mobile / Compatibility) measured on real target devices;
  the codebase must not hard-depend on Forward+-only features (SSAO/glow)
  without a graceful low-tier fallback. Godot stays the engine either way
  (§3.4 of audit). **M2 update:** measured on Godot 4.7 that the Mobile
  renderer has **no SSAO** (engine warning), while Forward+ and
  Compatibility do, and glow drew no warning on any renderer; the preset
  applier now degrades per-feature against that map and `--quality-check`
  asserts it. The Android export template defaults to the Mobile renderer
  on device. Export presets (Linux/Windows release, Android arm64
  debug-signed APK) exist and build reproducibly — the platform is
  *exportable* — but no renderer or minimum-device decision is made until
  physical-device measurement exists (M2 audit §F).
- Benchmark harness (§4.8) gates every tier claim: no preset ships
  without a measured device row.

### 4.8 Debug, test & benchmark tooling

- Extend `dev_capture.gd`: assert-based modes (speed/position/upright
  predicates), non-zero exits on failure, JSON/plain log output, a
  benchmark route mode; gate the autoload out of release exports
  (debug flag) while keeping F12-style capture in debug builds.
  **Implemented in M1** (walk/drive/boost/fly asserts + negative test,
  `--benchmark` JSON, `template_release` feature-tag gating). **M2
  update:** a real release export was produced and boot-smoked locally
  with DevCapture inert (see `audits/M2_PLATFORM_QUALIFICATION.md` §A2);
  GUT v9.7.1 (pinned `aeb5d4f3…`, MIT) is vendored as a dev-only additive
  unit-test layer (`tests/`, excluded from release exports, verified in
  produced PCKs); the first hosted GitHub CI run remains the outstanding
  M1 gate.
- Headless CI job (new): pinned Godot 4.7 import/parse + script checks +
  tool probes (`list_anims`, `list_mats`) on every change — the repo today
  has no game CI, only the ticket-runner workflow.
  **Added in M1** as `.github/workflows/validate.yml` (runs the same
  checks plus all assertion modes, the negative test, and a smoke
  benchmark; first GitHub-hosted run still to be observed).
- Keep `scripts/tools/` probes; extend with tile/graph validators
  (pipeline outputs checked headlessly before they ship).

## 5. Decisions deferred to spikes (do not guess now)

| Decision | Spike | Gate |
|---|---|---|
| Renderer per platform (Forward+ vs Mobile vs Compatibility) | M2 on real low Android + PC iGPU | measured frame-time/thermal rows + feature-loss list |
| Tile size / stream radius / pop-in budget | M4 | hitch metrics on benchmark route |
| Traffic model fidelity (kinematic agents vs physical) | M4 | junction behaviour + perf at target counts |
| Pedestrian navigation (graph vs NavigationMesh) | M4 | crossing/avoidance behaviour in dense tile |
| Terrain resolution & pad-flattening rules | M3 | road/building conformance visual check |
| Geo/DEM source selection & licence text | M3 | written per-source provenance |
| Day/night & helicopter in first release | M6/M7 | scope decision with playable slice evidence |

## 6. Confirmed decisions vs Ticket-004 audit recommendations

**Confirmed** (audit/roadmap decisions this proposal implements): Godot 4.7
retained; PC+Android one codebase; grid world/traffic/peds replaced by a
data-driven Harare world; left-hand traffic mandatory; metre truth with
tile-local floats; quality tiers preset-independent simulation-wise.

**Recommendations from the Ticket-004 OSS landscape** (not decisions; each
needs its spike/gate in `OSS_INTEGRATION_ROADMAP.md`): adopt GDAL/PROJ as
pinned offline pipeline tools and GUT (Godot-4.7 line) as dev-only tests;
defer Terrain3D behind an M2 Godot-4.7/Android-device spike — the spike
has since run its desktop fixture (collision/height/drive-over PASS
headless + Compatibility; Forward+/Mobile Vulkan segfault on llvmpipe
at the pinned build, real-GPU status open; see M2 audit §D) and remains
**deferred, not adopted** (custom heightfield tiles are the fallback
for the same terrain-height interface);
defer any Traffic Sim core extraction behind a written licence, a
left-hand-traffic parameterisation spike, and an Android build probe
(upstream currently embeds right-hand conventions and ships no root licence);
treat Godot Road Generator, if used at all, only as a downstream geometry
stage fed by the authoritative lane graph — never as the road source of
truth; reject Godotiles runtime streaming and the HTerrain plugin for the
shipped game. If Traffic Sim's licence gate fails, traffic/pedestrian agents
for M4 are custom implementations behind the same simulation-tick adapter.

## 7. Non-goals of this proposal

No engine migration, no Harare content, no facade art, no mission design,
and no performance numbers are asserted here. Numerical budgets (triangles,
draw calls, memory, frame times) are set only from M1/M2 measurements.
