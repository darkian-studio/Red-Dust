# Red Dust — Roadmap (from qualified baseline to first playable release)

Derived from `docs/audits/BASELINE_AUDIT.md`. Milestones are
**dependency-ordered**: each lists why it comes when it does, concrete
acceptance criteria, and the evidence that proves it. Nothing is labelled
done unless it already exists in the repository and was verified in the
audit (grep/parse-level checks are marked as such). M0 has since been
verified at runtime on Godot 4.7 — see
`docs/audits/M0_BASELINE_VERIFICATION.md`. M1 is complete (hosted
validation run 52565899234 passed both validation and export jobs; see
`docs/audits/M2_PLATFORM_QUALIFICATION.md`);
Ticket 005 added the M2 platform-qualification evidence and spikes
(export presets/builds produced, GUT adopted dev-only, touch prototype,
Terrain3D/Traffic Sim verdicts — see
`docs/audits/M2_PLATFORM_QUALIFICATION.md`). M2 is **not** complete: its physical-device renderer/touch gates remain
open. The owner has reported smooth basic operation on a physical 6 GB
phone, but renderer comparison, sustained thermal qualification and the
full touch acceptance flow remain outstanding. M3 proceeds in parallel
without hard-coding unresolved platform choices.

Strand tags: **[Foundation]** engineering · **[World]** Harare construction ·
**[Visual]** quality/art · **[Gameplay]** systems · **[Platform]** readiness.

**Open-source adoption policy (Ticket 004).** Red Dust reuses proven
open-source systems behind Red Dust-owned contracts (lane graph, tile
packages, simulation tick, terrain height access) instead of building
everything from scratch — but nothing is a dependency until it passes its
gate. Current recommendations: GDAL/PROJ as pinned **offline** pipeline tools
(M3) and GUT as dev-only tests (M1 line) are adoption candidates; Terrain3D
and Godot Road Generator (geometry stage only, never road truth) remain
deferred behind their named qualification gates. The former Traffic Sim
source remains deferred by its licence/handedness findings; the independent
Red Dust Traffic Engine is now being developed in darkian-studio/rd-traffic.
Godotiles (runtime) and the HTerrain plugin are rejected for the shipped game. Evidence, verdicts and pinned SHAs:
[`docs/audits/OSS_LANDSCAPE.md`](docs/audits/OSS_LANDSCAPE.md); contracts and
pinning/fork policy: [`docs/OSS_ADOPTION_ARCHITECTURE.md`](docs/OSS_ADOPTION_ARCHITECTURE.md);
sequencing, gates and ranked mega-tickets: [`docs/OSS_INTEGRATION_ROADMAP.md`](docs/OSS_INTEGRATION_ROADMAP.md).
This policy changes no milestone acceptance criteria below.

**Definition of "first meaningful Red Dust playable release"** (end of M8):
a PC + Android build in which a player can spawn in a recognisable Harare
slice, walk, enter and drive vehicles on left-hand traffic among
pedestrians, complete at least one objective loop, adjust quality/input
settings, and quit/resume — at a coherent low preset on the chosen minimum
devices, with attributions shipped. Everything before that is foundation or
vertical-slice work, however polished pieces look.

---

## M0 — Qualify the baseline **[Foundation]** *(complete)*

*Why first:* every later milestone assumes the checked-in game runs as its
README says. The M0 qualification has now verified a clean Godot 4.7 import,
resolved the animation-name question against Godot's imported data, and run
all five documented modes plus both probes successfully. M1 builds on that
qualified baseline by replacing hard-coded input with InputMap actions,
turning the capture harness into asserting tests, and adding reproducible
engineering and performance measurements.

M0 is complete: see `docs/audits/M0_BASELINE_VERIFICATION.md` for the
runtime evidence (Godot 4.7.stable.official, clean import, all five modes
plus both probes, exit 0). The animation question is closed — Godot's
importer strips the raw GLB's `_Loop` suffixes, so every clip `player.gd`
references exists under its coded name; no code repair was needed. The
project proceeds on the repository's MIT licence as the working assumption;
upstream-provenance investigation is not part of M0.

- [x] Install/pin **Godot 4.7** (version already declared in
  `project.godot` `config/features`); record `godot --version` output in
  the verification report. Verified: `4.7.stable.official.5b4e0cb0f`.
- [x] Headless import/parse clean; script errors and missing resources = 0.
- [x] Run `scripts/tools/list_anims.gd`; record imported clip names.
- [x] Fix or confirm player locomotion clip names (`Idle` vs `Idle_Loop`
  etc.) against the imported list; re-run. Confirmed: importer strips
  `_Loop`; `Idle/Walk/Jog_Fwd/Sprint/Jump/Punch_Jab` all resolve.
- [x] Run `--shot`, `--walk`, `--drive`, `--boost`, `--fly`; record exit
  codes, speed/position logs (drive Z negative, cross-axis pinned), and
  regenerated screenshots for comparison with committed ones. All exit 0
  (drive/boost X pinned at 23.0, Z negative; walk X pinned at 26.0).
- [x] Rename in-engine project (`project.godot` `config/name`) to Red Dust.
  Done in M0 and re-verified (clean re-import + all five modes re-run).

**Acceptance (met):** a committed verification log
(`docs/audits/M0_BASELINE_VERIFICATION.md`: commands, versions, exit
codes, key output lines) showing import + all five modes run; animation
question closed with evidence.

## M1 — Engineering foundation: input, tests, quality skeleton **[Foundation]**

*Depends on M0. Why now:* input actions and asserting tests are prerequisites
for touch (M2), the benchmark (M1/M7) and every gameplay test after. Quality
*knobs* come before quality *art* so art (M7) is tuned against measurements.

**Status: COMPLETE (2026-12-29).** The implementation and local
verification are documented in
[`docs/audits/M1_ENGINEERING_FOUNDATION.md`](docs/audits/M1_ENGINEERING_FOUNDATION.md).
Ticket 005 added release-export verification and the dev-only GUT unit
layer. Hosted run 52565899234 on the Actions mirror passed both jobs:
validation (162644948786) and release exports (162644948231). This
closes the final M1 gate; see
[`docs/audits/M2_PLATFORM_QUALIFICATION.md`](docs/audits/M2_PLATFORM_QUALIFICATION.md) §A1.

- [x] Introduce InputMap actions; migrate every `KEY_*` poll in
  `player.gd`, `car.gd`, `heli.gd`, `game.gd`, `follow_camera.gd`; keep
  keyboard/mouse defaults identical to today's controls. (15 actions in
  `project.godot` `[input]`; scenario physics values identical to M0.)
- [x] Point `dev_capture.gd` synthetic input at the same actions; add
  assertions (speed/position/upright predicates per mode) and non-zero
  exit codes on failure; keep the log format humans already read.
  (Negative test `--walk --test-invert-direction` exits 1, verified.)
- [x] Gate the capture autoload out of release exports (debug flag/path);
  keep F12 in debug builds. (Implemented in M1; **verified end-to-end in
  Ticket 005:** a real Linux release export was produced with the pinned
  4.7 templates, booted under Xvfb/llvmpipe, and logged
  `DevCapture: disabled in release (template_release) build` with the main
  scene loaded and `--walk` running no test. Debug/editor behaviour
  unchanged.)
- [ ] Add a headless CI job: pinned Godot import/parse + `list_anims`/
  `list_mats` probes. (Added as `.github/workflows/validate.yml` and run
  step-for-step locally; **the first GitHub-hosted run is still to be
  observed green**.)
- [x] Typed vehicle/game contracts replacing duck-typing
  (`active`/`get_speed_kmh()`/`boosting`/`yaw`-in-cam checks) — minimal,
  behaviour-preserving. (`ControllableVehicleBody` /
  `ControllableRigidVehicle` contracts; `GameState` checked accessors;
  `--contract-check` passes.)
- [x] Quality-preset skeleton: Low/Medium/High setting groups (resolution
  scale, MSAA, shadows, SSAO/glow toggles) with today's look as the
  starting Medium; no visual redesign yet. (`scripts/quality_presets.gd`;
  actual values read back by `--quality-check`.)
- [x] Benchmark v1 on the current 322 m map: fixed drive route via the
  extended harness; record frame-time percentiles, draw calls, memory.
  (`docs/benchmarks/BASELINE_V1.md` + `benchmark_v1.json`; software-
  renderer baseline, labelled as such.)

**Acceptance:** `walk/drive/boost/fly` pass headlessly with asserts +
exit 0 on the dev machine/CI; deliberately breaking a predicate (e.g.
wrong expected Z direction) yields exit ≠ 0; all controls behave as before
per README table; benchmark v1 table committed. (Met locally and hosted: run 52565899234 passed both validation and export jobs, closing the final M1 gate.)

## M2 — Platform & renderer spike: PC + Android decision **[Platform]**

*Depends on M0, M1. Why now:* renderer and touch feasibility gate all
content budgets. Audit §3.3: today Forward+-only + keyboard-only + no
export presets means Android is unaddressed, not merely untested.

- [x] Create export presets: PC (Windows/Linux as targeted) and Android
  (debug APK/AAB), pinned Godot templates; `project.godot` renderer left
  switchable. (Ticket 005: Linux/Windows release + Android arm64
  debug-signed APK presets in `export_presets.cfg`; reproducible builds via
  `tools/export_builds.sh` and CI; all three produced locally. No AAB —
  no properly configured release/signing path, and none is claimed.)
- [ ] On one real low-end Android device + one integrated-GPU PC, measure
  the same benchmark scene under Forward+, Mobile, and Compatibility
  candidate configurations: frame-time avg/p95, draw calls, memory,
  10–15 min sustained/thermal behaviour, feature losses (SSAO, glow,
  shadow quality) per renderer. No device? Procure/designate before this
  milestone — emulator numbers do not close it. (**Ticket 005 status:
  no formal renderer matrix run.** The owner has separately reported
  smooth basic operation on a physical 6 GB Android phone; this is
  qualitative bring-up evidence, not benchmark/thermal evidence. Only
  llvmpipe software-renderer smoke rows exist (`docs/benchmarks/M2_PLATFORM_MATRIX.md`); the APK was
  installed/launched on an x86_64 emulator as build smoke only, with
  SwiftShader presentation failures recorded. This item stays open.)
- [ ] Decision record: renderer per platform (or one shared), minimum
  device classes, per-tier defaults handed to M1's skeleton. (**Ticket 005
  records the decision as explicitly deferred**: no renderer/minimum-device
  decision is evidence-backed yet; see M2 audit §F for what is proven
  — exportability, SSAO-on-Mobile absence — vs blocked.)
- [x] Touch prototype: look-drag camera + on-screen move/interact controls
  through InputMap; safe-area HUD scaling on a phone-class resolution.
  (Ticket 005: implemented as `scripts/touch_controls.gd`, verified at
  adapter/unit level; **on-device acceptance flow still open** — see the
  operator checklist in the M2 audit §C3.)
- [x] Shared-codebase check: identical gameplay scenes run on both exports
  with only platform config differing. (Ticket 005: same `world.tscn` /
  scripts in Linux, Windows and Android exports; platform differences are
  export presets, the ETC2/ASTC import flag, the Android template's
  default Mobile renderer, and the touch adapter. Walk/drive scenarios
  re-verified after the config changes.)

**Acceptance:** device-measured comparison table committed; written
renderer/minimum-device decision; touch prototype completes
walk→enter→drive on the Android device. **Gate:** if no renderer holds a
coherent low preset on the minimum device, stop and re-scope device floor
or art budgets here — do not paper over it in M7. (Not met: no physical
devices were available in the Ticket 005 environment, so M2 is **not**
complete and its renderer/device decision remains open by design — see
`docs/audits/M2_PLATFORM_QUALIFICATION.md`.)

## M3 — World-data pipeline v1: one real Harare slice **[World]**

*Depends on M0 (licence discipline) and M1 (reproducible validation).
M2 renderer/device qualification proceeds in parallel and is not a gate
for offline world-data construction. Why now:* the grid generator is
being replaced, not extended (audit §5.2); the pipeline's output schema
is the contract M4 builds runtime against. M3 must preserve the custom
streamed-heightfield fallback and avoid renderer/minimum-device assumptions.

- [x] Per-source licence verification + provenance/attribution file for
  the chosen geographic snapshot and elevation source (audit §5.5) —
  **before** any data is committed. Done in Ticket 006:
  [`docs/world-data/PROVENANCE.md`](docs/world-data/PROVENANCE.md)
  (OSM ODbL 1.0 snapshot `zimbabwe-261229` + SRTM tile `S18E031`, both
  hash-pinned in `tools/world_pipeline/config.json`).
- [x] Pipeline: snapshot → projected metre CRS (UTM 36S / EPSG:32736)
  → tile-local outputs; road centreline → lane graph with **left-hand**
  traffic, junctions, mapped sidewalks/crossings (inferred pedestrian
  infrastructure deferred to junction geometry, documented in SCHEMA §4).
  (`tools/world_pipeline/`, schema [`docs/world-data/SCHEMA.md`](docs/world-data/SCHEMA.md).)
- [x] Buildings: footprints + heights (4 source / 36 levels-estimate /
  4,508 typology-estimate, all flagged); terrain heightfield tiles from
  SRTM. **No pad flattening in v1** — raw surface only; conformance is a
  separate derived layer deferred to M4 (SCHEMA §6).
- [x] Deterministic build: same snapshot + same pipeline version →
  byte-identical tile outputs (verified `--check`); one neighbourhood-scale
  slice (31.010…31.049E, −17.848…−17.812) suitable for deterministic CI
  and later M4 streaming; runtime load radius/performance budgets remain
  M2/M4 decisions. Terrain3D remains DEFER (not used).
- [x] Validator tool (headless): graph connectivity, lane handedness,
  footprint/elevation/package checks (`validate_package.py`; 0 errors on
  the real slice — see [`docs/world-data/VALIDATION_REPORT.md`](docs/world-data/VALIDATION_REPORT.md)).

**Acceptance (Ticket 006):** slice builds reproducibly from the committed
snapshot; visual footprint/graph overlay spot-checked via Godot viewer
screenshots (`screenshots/world_data/`) and debug GeoJSON; directed graph
traversal keeps left (validator: 0 left-hand violations, 60-hop directed
route; an actual drive in the new world is M4); provenance file lists
every source + licence before the data lands. M3 v1 slice delivered;
M2 renderer/device gates remain open in parallel and were not pre-empted.

## M4 — Runtime Harare world **[World][Gameplay]**

*Depends on M3's versioned package and reader contract. M2 renderer/device
qualification remains an independent platform gate: runtime world work
must proceed without hard-coding a final renderer or minimum device.*

M4 is split into explicit gates so a completed static world does not get
mistaken for completed traffic/pedestrian simulation.

### M4a–M4c — Runtime world construction and streaming

**Execution ticket:** [Ticket 007 — Harare Runtime World Construction and Tile Streaming](tickets/007-harare-runtime-world-and-tile-streaming.md).

**Status: COMPLETE (Ticket 007).** Evidence:
[`docs/world-runtime/VALIDATION_REPORT.md`](docs/world-runtime/VALIDATION_REPORT.md)
(architecture: [`docs/world-runtime/ARCHITECTURE.md`](docs/world-runtime/ARCHITECTURE.md);
streaming policy: [`docs/world-runtime/STREAMING.md`](docs/world-runtime/STREAMING.md);
screenshots: `screenshots/world_runtime/`). This closes M4a (reader/index +
streamed lifecycle), M4b (terrain/road/junction/building geometry +
collision) and M4c (production scene migration, spawn/traversal, regression
validation). It does **not** close M4d, pedestrian simulation, or any M2
renderer/device gate.

- [x] Package-wide index and lazy tile reader; global stable-ID resolution,
  deterministic load/unload and validated terrain access.
  (`WorldPackageReader.load_index/load_tile/unload_tile`; cross-tile
  resolution + corrupt/missing handling in `tests/test_world_reader_lazy.gd`.)
- [x] Player-centred tile streaming with load radius, hysteresis, bounded
  work queues, safe asynchronous lifecycle and diagnostics.
  (`WorldStreamer`: radius 1 + margin 1 hysteresis, 1 tile/tick budget,
  generation-token stale guards, `get_diagnostics()`; stream check asserts
  boundary loads, far-tile unload and no duplicate nodes.)
- [x] Runtime terrain meshes/collision from raw heightfields; adjacent tile
  continuity; separate, documented road/building conformance without
  mutating source elevation.
  (HeightMap collision with concave fallback on no-data; raw adjacent-edge
  agreement asserted exactly; runtime conformance lifts documented in
  ARCHITECTURE.md.)
- [x] Road and junction surfaces/collision generated from source geometry
  and graph topology; preserve levels, left-hand lane geometry and legal
  movement graph independently from render meshes.
  (Terrain-conformed ribbons + level-keyed junction fans; graph access via
  `WorldNetworkAccess`; no connector crosses levels, asserted.)
- [x] Extruded building geometry/collision with footprint holes preserved,
  correct roof triangulation, stable IDs and height provenance.
  (Bridged-earcut roofs with Delaunay fallback — holes never filled;
  synthetic area + real courtyard-building tests; provenance colours.)
- [x] Production `world.tscn` migrated off `city.gd`; old grid traffic,
  pedestrians, parked cars and props disabled until they have geographic
  implementations.
  (Grid scripts retained only as labelled test fixtures; absence asserted
  by `--world-runtime-check`.)
- [x] Safe player/vehicle spawn, respawn, vehicle exit and camera behaviour
  in the real world; walk and drive across tile boundaries.
  (Deterministic lane-corridor spawn search; validated exit candidates;
  Harare respawn; camera occlusion clamp; `--walk`/`--world-drive-check`
  cross the t3_0→t3_1 boundary.)
- [x] Automated runtime, streaming, geometry and gameplay assertions plus
  screenshots from the production scene.
  (GUT 41/41; `--world-runtime-check`/`--world-stream-check`/
  `--world-drive-check`/`--world-shot` headless modes; existing
  walk/drive/boost/fly/quality/contract modes still pass.)

**Acceptance (met):** the actual production game scene loads the Ticket 006
Harare package; streamed terrain, roads, junctions and buildings have
valid collision; player can walk and drive continuously across tile
boundaries; the old grid is no longer active; cross-tile IDs resolve; and
headless/GUT evidence plus production-world screenshots are committed.
No renderer/minimum-device or final performance claim is implied.

### M4d — Graph-agent integration (separate follow-up gate)

- [ ] Integrate the independent C++ Red Dust Traffic Engine only after it
  has an audited, stable public contract and a verified left-hand traffic
  implementation.
- [ ] Build a package-to-engine network adapter preserving stable node,
  lane, segment and connector IDs, lane geometry, legal successors,
  restrictions, levels and speed/access metadata.
- [ ] Define simulation lifecycle, deterministic stepping, threading,
  ownership and agent-state exchange with Godot.
- [ ] Validate traffic routing and behaviour on the Harare graph, including
  junctions, roundabouts, one-way roads and tile streaming boundaries.
- [ ] Add pedestrian navigation/sidewalk/crossing work as source data or
  explicitly provenance-tagged inferred data becomes available; M3's
  mapped-only pedestrian layer is not a complete pedestrian network.

**Acceptance:** the C++ engine consumes the Red Dust world network through
a documented adapter, traffic runs on the real Harare graph with left-hand
traffic and legal connector constraints, and deterministic integration
tests demonstrate stable stepping and cross-tile behaviour.

**Current dependency:** rd-traffic's OTS coverage audit, its resulting
implementation roadmap, a stable public C/C++ integration contract, and
the Red Dust adapter. Ticket 007 must not wait for or duplicate that work.

## M5 — Traversal polish on the new world **[Gameplay][Visual]**

*Depends on M4; animation asset trim can start at M1 once M0 confirms names.*

**Execution ticket:** [Ticket 008 — Harare Traversal, Vehicle Roster and Locomotion Completion](tickets/008-harare-traversal-and-vehicle-roster.md).

**Status: IMPLEMENTED (Ticket 008), with stated limits.** Evidence:
[`docs/gameplay/TRAVERSAL_AND_VEHICLES.md`](docs/gameplay/TRAVERSAL_AND_VEHICLES.md)
(screenshots: `screenshots/world_runtime/{pickup,kombi,truck,driver}.png`
plus the Ticket 007 set; headless `--roster-check` drives every category
on its real lane). M5 is **not** marked fully complete: junction/
roundabout driving feel and on-device touch/manual checks remain open
(see below), the GLB was intentionally left untrimmed (recorded reason
in the traversal doc), and M2/M4d gates are untouched.

- [x] Player locomotion set finished against verified clips (trim unused
  GLB animations/tracks for load/memory; keep CC0 credit).
  *(State machine done and clip-verified against the imported
  AnimationPlayer; GLB trimming deliberately not done — no verified
  reproducible non-destructive strip in the committed import params;
  7.3 MB / 43 clips recorded in the doc. CC0 credit unchanged.)*
- [x] Vehicle roster v1 as placeholder-category models (sedan,
  pickup/bakkie, kombi-class minibus, truck) reusing the `car.gd` tuning
  pattern; collision proxies independent of visuals.
  *(Single `VehicleRoster` config applied by `car.gd`; sedan values are
  the exact pre-roster baseline; pickup/kombi are new labelled
  procedural placeholders.)*
- [x] Enter/exit/seat anchors per vehicle type; driver-visible
  prompts via the new HUD (M6 UI work can consume early).
  *(`DriverAnchor` markers matching roster data, RHD (+X) for Zimbabwe
  LHT; exit candidates driver-side first, validated against terrain/
  buildings/obstacle capsule; HUD prompts name the vehicle; touch ENTER
  reuses the same `interact` action.)*
- [x] On-foot + driving feel pass *in Harare tiles* (speeds, camera
  distances, FOV) using the benchmark/test harness, not eyeballs alone.
  *(Per-category camera mounts in the roster; `--walk` 40.4 m cross
  0.04 m, `--drive`/`--boost`/`--world-drive-check` reproduce Ticket
  007 numbers exactly, `--roster-check` drives all four categories
  17.7–21.7 m along-heading upright. Manual junction/roundabout feel
  checks remain open — spawn lanes exercised are straight.)*

**Acceptance:** scripted walk/drive tests pass on Harare tiles; entering/
exiting each roster vehicle is safe (no embedded spawns in fuzzed spots);
GLB trimmed size/load time recorded.
*(Met except the GLB-trim clause above, explicitly recorded as not done
with reason; fuzzed-spot exit safety is covered by candidate validation
tests + per-category exit assertions rather than randomised fuzzing.
M2 renderer/device qualification and M4d RDTE/pedestrian work remain
open and unchanged.)*

## M6 — First playable loop **[Gameplay]**

*Depends on M4+M5. Why now:* missions need a world and traversal worth
mission-ing in; designing them earlier would anchor to the toy grid.

- [ ] Scalable HUD/UI framework: anchored HUD, prompts, objective banner,
  pause; settings screen (quality tiers, input bindings display/touch).
- [ ] One complete objective loop in the Harare slice (deliver/reach/
  collect style — exact content chosen in the M6 ticket, sized to the
  slice): start → traverse → complete → fail/reset paths.
- [ ] Persistence v1: settings store + versioned savegame (position,
  possession, objective state), atomic writes; resume-after-quit works.
- [ ] Audio hooks: buses + placeholder/engine-agnostic event points
  (content/licensing as a separate later step; silence is acceptable v1
  only if events fire measurably in tests).

**Acceptance:** scripted + manual playthrough of the loop on PC and the
M2 Android device; save/resume verified; settings survive restart and
change measurable quality knobs.

## M7 — Visual quality tiers & performance hardening **[Visual][Platform]**

*Depends on M2 decision, M4 streaming. Why this late:* facade/vegetation
authorship is expensive and must be sized by measured budgets; doing it
before the renderer/tile pipeline exists would bake in wrong costs.

- [ ] **Low preset art pass first:** palette, fog, sky, facade contrast and
  Zimbabwean typology styles (CBD, suburbia, high-density, commercial)
  composed so Low looks intentional; Medium/High add texture detail,
  reflection/SSAO/glow quality, shadow reach, vegetation/particle density.
- [ ] Asset budgets enforced by validator: per-tile triangles, texture
  memory (per-tier import overrides), draw calls, scatter counts.
- [ ] LOD/impostor distances and stream radius tuned per tier from
  benchmark rows on minimum devices (sustained thermal protocol, audit §6.4).
- [ ] Reference-based authenticity pass: facade/material/vegetation choices
  checked against licensed local reference material gathered with its own
  provenance (audit §5.4 — footprints from data, authenticity authored).

**Acceptance:** benchmark table with a passing row per tier per minimum
device (frame-time/memory/thermal criteria set at M2 gate); Low/Medium/
High screenshots of the identical benchmark viewpoints committed;
attribution file covers imagery references if any ship.

## M8 — Release readiness: PC + Android **[Platform]**

*Depends on M2, M6, M7. Why last:* packaging/signing/store requirements are
verified against current platform rules at ship time (external facts —
checked then, not assumed now).

- [ ] Release exports: PC builds + signed Android AAB/APK per current
  target requirements; version/icon/splash/credits-attribution screens
  (MIT, CC0, geo-data attributions per M3 provenance).
- [ ] Full-loop regression: import/parse, scripted traversal tests,
  benchmark rows, save/resume, touch + keyboard paths on release builds.
- [ ] Performance soak on minimum devices (sustained sessions, thermal
  state logged); known-issue list with the shipped build.
- [ ] README/docs refresh: controls per device, minimum specs as measured
  (no RAM-only frame-rate promises), known limitations stated honestly.

**Acceptance:** release-candidate builds install and complete the M6 loop
on minimum PC and Android devices; verification log + benchmark table +
attribution bundle committed with the release tag.

---

## Sequencing at a glance

```
M0 qualify baseline ──► M1 input/tests/quality skeleton ──► M2 renderer+touch qualification
                                  │                                │
                                  │ benchmark v1                   │ (parallel; does not block M3)
                                  └──────────────────────► M3 geo pipeline v1
                                                              │
                                                              ▼
        M7 visual tiers ◄── M6 playable loop ◄── M5 traversal ◄── M4 streaming+agents
             │                  ▲                                    │
             └──────────────────┴── M8 release readiness ◄───────────┘
```

Deliberate non-sequiturs avoided: no Harare content before M3's licence +
schema work; no facade art before M2 budgets/M7; no missions before M4/M5
world+traversal; no release claims before M8's on-device evidence.
