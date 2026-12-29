# Red Dust — Open-Source Systems Landscape (Ticket 004)

Landscape and adoption audit only. **No dependency was implemented, vendored,
submoduled, or added to this project by this ticket; no gameplay code, project
settings, engine version, export configuration, or workflow was changed.**
Candidates were inspected by shallow-filtered Git clones into
`/tmp/opencode/oss-clones/` (outside this repository). No candidate was built
and no candidate test suite was run in this environment, except where a
repository's own CI configuration is cited as *configuration evidence* (what
upstream CI is set up to do — not a result observed here). Claims are labelled:

- **[Inspected]** — read in the cloned source at the pinned SHA below.
- **[CI-config]** — present in the candidate's `.github/workflows/`; the run
  itself was not observed here.
- **[Unknown/Unverified]** — could not be settled from the clone or this
  environment. Nothing below asserts Godot 4.7 or Android compatibility for
  any candidate beyond the labelled evidence.

Companion documents: [`../OSS_ADOPTION_ARCHITECTURE.md`](../OSS_ADOPTION_ARCHITECTURE.md)
(dependency architecture, contracts, pinning/fork policy) and
[`../OSS_INTEGRATION_ROADMAP.md`](../OSS_INTEGRATION_ROADMAP.md) (M1–M8 order,
gates, ranked mega-tickets).

- **Date:** 2026-12-29 (environment date)
- **Target engine:** Godot 4.7 (`project.godot:11`, `"4.7", "Forward Plus"`;
  qualified in M0 as `4.7.stable.official.5b4e0cb0f`). Not changed.
- **Repository baseline inspected:** HEAD `10ec65a7c17417c50f0401370fbed11f47d31943`.
- **Method:** full read of `README.md`, `ROADMAP.md`, `docs/ARCHITECTURE.md`,
  `docs/audits/BASELINE_AUDIT.md`, `docs/audits/M0_BASELINE_VERIFICATION.md`,
  `project.godot`, `tickets/003-engineering-foundation.md`, every script/scene/
  shader (inventory in §2); shallow filtered clones of 11 candidates (§3–§4);
  licence, build, CI and test files read in each clone. Star counts are not
  used as quality evidence and are not recorded as verdict inputs.

---

## 1. Executive findings

1. **Stop planning to build from scratch:** the offline geographic kernel
   (projection + raster/vector conversion: PROJ within GDAL), GDScript unit
   testing (GUT, dev-only), and — subject to the gates in §5.1 — the *algorithms*
   of traffic/pedestrian lane simulation. Everything else serious either needs
   a Red Dust-specific adapter too large to call "adoption" or must remain
   custom (facade/building authorship, missions, save, audio, Zimbabwean
   content).
2. **First integration (highest leverage, lowest risk):** pin GDAL/PROJ as
   **offline, build-time-only** tools for the M3 pipeline. They are the only
   inspected candidates whose job (CRS conversion, elevation/vector handling)
   is exactly the M3 job, are MIT-style licensed **[Inspected: `LICENSE.TXT`,
   `COPYING`]**, and by staying out of the shipped APK/PC build they create no
   runtime, renderer, or Android-API risk. See §4.6–4.7 and §9.
3. **Traffic Sim is the most capable simulation reference found, but it is not
   adoptable today** for three independent, evidenced reasons: (a) **no licence
   file exists at its repository root** — only bundled `third_party/` licences
   were found **[Inspected]** — so extraction would be legally baseless until
   the author grants terms in writing; (b) **right-hand traffic is embedded in
   algorithms**, not a data flag (profile ordering, yield-to-right junction
   control, keep-right lane-change bias, counter-clockwise roundabouts) —
   Zimbabwean left-hand traffic needs a parameterisation spike (§5.1);
   (c) it is a **2D (y-down) core** with no Android build target in its CI or
   SConstruct **[Inspected]**. Verdict: **DEFER** (gates named in §5.1); if the
   licence gate passes, the intended shape is **EXTRACT the C++ core**
   (`core/`), never ship its editor/game.
4. **Terrain3D is promising but blocked by M2 evidence**: MIT, C++ GDExtension,
   Android arm32/arm64 build workflows exist **[CI-config]**, and its own docs
   describe Android as working-but-experimental with texture-array caveats
   **[Inspected: `doc/docs/platforms.md`]**. But the inspected HEAD targets
   Godot **API 4.6** (`api_version 4.6`, `compatibility_minimum = 4.6`, tests
   pin Godot 4.6-stable) — Godot **4.7** compatibility is **[Unknown]** until a
   build spike, and the M2 renderer decision (Forward+/Mobile/Compatibility on
   a real low-end Android device) does not exist yet. Verdict: **DEFER** to an
   M2-gated spike (§5.3), with a custom streamed-heightfield tile renderer as
   the named fallback.
5. **Godot Road Generator must not become the road source of truth.** Its lane
   directions are explicit per-point data (`traffic_dir`, `road_point.gd`) and
   its procedural geometry (segment/intersection generation) is a candidate
   **downstream geometry stage** fed by Red Dust's authoritative lane graph —
   not an alternative to it. It is untested on Godot 4.7 in its own CI (4.4.1 /
   4.5.1 only **[CI-config]**). Verdict: **DEFER** as geometry-stage candidate
   behind the M3 graph schema (§5.4). Adopting both it *and* a sim core that
   owns lane topology would create two sources of truth (§7).
6. **Reject runtime geospatial streaming (Godotiles) for the shipped game.**
   Red Dust is a fixed, authored Harare slice (ARCHITECTURE §4.1, Roadmap M3),
   not a live-provider globe viewer. Godotiles (v0.1.3) streams provider tiles
   (Esri/Mapbox imagery, Mapzen Terrarium elevation) over the network, ships
   **no Android library** in its `.gdextension` **[Inspected]**, and synthesizes
   terrain above provider-native zoom **[Inspected: `rust/src/core/source/`]**.
   The offline GDAL/PROJ pipeline gives reproducibility and licence control
   instead. Verdict: **REJECT** for runtime; reference only (§5.2).
7. **Godot Heightmap Plugin: REJECT** as the runtime terrain. Pure GDScript
   (no native/Android-ABI risk) but its README states it is *not in active
   development* (bug fixes only) **[Inspected: `README.md`]**, it has no CI
   workflows, and it overlaps Terrain3D, which already imports HTerrain data.
   Keep it as a mesher reference only.
8. **No candidate was verified on Godot 4.7 + Android together.** GUT's
   `godot_4_7` branch (v9.7.1) is the single inspected artefact that names
   4.7.x support **[Inspected: `gut/README.md` table, branch tip fetched]**.
   Every native candidate needs the M2 spike before any adoption claim.
9. **Custom remains correct for:** building facade/material authorship and
   typology styles, missions/objectives, save/settings schemas, audio content,
   vehicle roster content, and the tile-package format itself. No inspected
   candidate solves these Red Dust-specifically; pretending otherwise would
   import the wrong abstraction (§8, Q4).

---

## 2. Subsystem inventory (repository-grounded)

Status key: **implemented** (works in baseline), **partial**, **absent**,
**proposal only** (ARCHITECTURE/ROADMAP, no code). Line references are to the
inspected tree at HEAD `10ec65a`.

| # | Subsystem | Status today | Repository evidence | Intended capability (ROADMAP/ARCHITECTURE) | OSS leverage |
|---|---|---|---|---|---|
| 1 | Engine, platform abstraction, build/export | Partial: Godot 4.7 qualified (M0); Forward+ only; **no export presets, no `[input]`, no Android config** | `project.godot:11,15,26-28`; no `export_presets.cfg` in `git ls-files`; BASELINE_AUDIT §3 | M2: PC+Android presets, measured renderer decision | Low — Godot itself is the platform layer; no add-on replaces export templates |
| 2 | Geographic acquisition/conversion/projection/provenance | **Absent** (proposal only) | No pipeline code, no data files; ARCHITECTURE §4.1; ROADMAP M3 | Pinned attributed snapshot → projected metre CRS (UTM 36S-class) → tile-local outputs; licence verified *before* data lands | **High** — GDAL/PROJ (offline) |
| 3 | Terrain, elevation, water, world coordinates | **Absent**: one flat 322×322 m plane, y=0 | `scripts/city.gd:59-87`; ARCHITECTURE §5.6 scale problem | Heightfield tiles, pad-flattening, water by landuse | High *if* M2 spike passes (Terrain3D); else custom tiles |
| 4 | Road authoring/geometry/intersections/lanes/markings | Partial-stub: roads are gaps between slabs; markings are a grid-modulo shader | `scripts/city.gd`, `shaders/ground.gdshader:22-54` | Authoritative lane graph (left-hand), junction geometry from graph | Medium — RoadGen geometry stage; traffic-sim geometry algorithms (reference) |
| 5 | Buildings footprints/procedural/facades | Partial-stub: ≤196 RNG boxes, per-instance shader materials | `scripts/city.gd:110-157`, `shaders/building.gdshader` | Footprint+height from data; Zimbabwean facade-style library authored on top | Low — no candidate authors Zimbabwean typologies; custom |
| 6 | World partitioning/streaming/persistence/precision | **Absent**: everything built synchronously in `_ready()` | `scripts/city.gd` | Tile streaming around player, tile-local origins, merged per-tile meshes/collision | Medium — Terrain3D regions / custom streamer; Godotiles quadtree is the *wrong* shape (§5.2) |
| 7 | Static rendering, merging, instancing, culling, LOD | **Absent**: ~196 unique materials, ~392 lamp draw calls, no MultiMesh/LOD | BASELINE_AUDIT §6.1 | Per-tile merged meshes, MultiMesh scatter, visibility-range LOD | Medium — engine MultiMesh + Terrain3D instancer if adopted |
| 8 | Vegetation/scatter/biome | **Absent**: lamp posts only (`scripts/props.gd`) | ARCHITECTURE §4.3 (jacaranda/msasa impostors, M7) | Per-tier density scatter from pipeline seeds | Low-Medium — instancer plumbing only; content custom |
| 9 | Vehicle physics/controllers | **Implemented (prototype)**: `VehicleBody3D` arcade car/truck sharing `car.gd`; heli `RigidBody3D` | `scripts/car.gd`, `scenes/car.tscn`, `scenes/truck.tscn`, `scripts/heli.gd` | Preserve feel; typed contracts (M1/Ticket 003); roster v1 in M5 | **None needed** — retain baseline model; no inspected vehicle library beats keeping tuned code |
| 10 | Traffic simulation/routing/junctions/parking/transit | Partial-stub, **wrong handedness**: grid router, right-hand offset, binary-ray braking, no junction priority | `scripts/traffic.gd:60,72-88`, `scripts/traffic_car.gd` | Graph-routed left-hand traffic, yield, car-following, parking, kombi/bus types | **High** — Traffic Sim core algorithms (gated, §5.1) |
| 11 | Pedestrian simulation/navigation/avoidance | Partial-stub: rectangle sidewalk loops, no crossings/avoidance | `scripts/peds.gd`, `scripts/ped.gd` | Graph/nav routes, crossings, destinations, separation | Medium — Traffic Sim ped network (gated); Godot Navigation + Recast as alternatives |
| 12 | Player controller/animation/camera/traversal | Implemented (prototype): `CharacterBody3D`, mouse-orbit camera, verified clip names (M0) | `scripts/player.gd`, `scripts/follow_camera.gd`, M0 report §4 | InputMap (M1), camera collision, touch (M2), locomotion trim (M5) | Low — engine primitives suffice; GUT helps test it |
| 13 | Interaction framework (enter/exit, object state, events) | Partial: 4.5 m sphere enter, teleport exit with no overlap check | `scripts/game.gd:8,38-74` | Seat/door anchors, safe-exit placement, interaction registry | None found — custom (small) |
| 14 | Missions/objectives/scripting/game-state | **Absent** (interface sketch only) | ARCHITECTURE §4.5; no mission code | One objective loop in M6 | None found that fits — custom, deliberately late |
| 15 | UI/HUD/input/settings/accessibility | Partial-stub: hard-coded `KEY_*` polls everywhere, fixed-pixel HUD labels, no settings | `project.godot` (no `[input]`); `scripts/hud.gd`, `scenes/world.tscn:81-117` | InputMap actions (M1), scalable/touch HUD, settings screen (M2/M6) | Low — engine InputMap/UI; GUT for tests |
| 16 | Audio/ambience/vehicle audio | **Absent** (no buses, no assets) | no audio files; `CREDITS.md` | Bus layout + event hooks (M6); content later | None — engine buses; content licensing is an M6 task |
| 17 | Save/load/serialization/migration | **Absent** (no `user://`, `ConfigFile`, or save code anywhere) | grep-verified in BASELINE_AUDIT §2.9 | Settings store + versioned savegame, atomic writes (M6) | Low — engine APIs + custom schema; Traffic Sim's versioned-JSON *pattern* is reference only |
| 18 | Asset import/compression/optimisation/validation | Partial: GLB import only; no texture strategy, no validators | `assets/characters/*.import`; no tools besides probes | Pipeline validators (M3), per-tier import overrides/budgets (M7) | Medium — GDAL (raster validation), custom Godot validators |
| 19 | Tests/determinism/replay/profiling/benchmarks | Partial: `dev_capture.gd` logs but asserts nothing, exits 0 on error paths; no CI game job | `scripts/dev_capture.gd`; M0 §8; Ticket 003/M1 scope | Asserting headless tests + exit codes, benchmark v1 (M1) | **High** — GUT (unit, dev-only) complements the scenario harness |
| 20 | Developer tools/world editors/debug pipelines | Partial: `--shot/--walk/--drive/--boost/--fly`, `list_anims/list_mats` probes, F12 | `scripts/dev_capture.gd`, `scripts/tools/` | Extend harness: asserts, benchmark mode, tile/graph validators | Medium — GUT runner; offline pipeline tooling |

### 2.1 Contradictions and stale statements found (not rewritten here)

- ARCHITECTURE §4.4 says traffic will be "kinematic movement with physical
  collision" while its §5 defers "Traffic model fidelity (kinematic agents vs
  physical)" to M4 — the proposal both assumes and defers the same choice.
  The OSS evidence (§5.1) favours a *lane-graph kinematic core* (Traffic Sim
  shape) with rendering/collision adapters, which resolves the deferral in
  favour of kinematic agents; recorded as a recommendation, not a decision.
- ARCHITECTURE §3 preserves the helicopter "out of first-release scope" while
  ROADMAP M4 says "helicopter explicitly out of the way (no bounds work unless
  scoped in)" — consistent in effect, but the helicopter remains fully
  simulated in the baseline (`scripts/heli.gd`, unbounded flight per
  BASELINE_AUDIT §2.2); its scope status should be settled once, in one place.
- BASELINE_AUDIT §2.1/§4 (animation names, "no Godot binary") is superseded by
  `M0_BASELINE_VERIFICATION.md` (clips resolve; M0 closed). The audit is kept
  as the Ticket-001 record; ROADMAP already reflects M0 completion.
- `CREDITS.md` still says "OpenCity's code"; `project.godot` was renamed in
  M0, `CREDITS.md` deliberately left (M0 report §7). Naming only; no scope impact.
- ARCHITECTURE §4.6 reserves audio/save hooks "in vehicle/player" while §4.5
  puts world state in a future owner — the seam owner (vehicle vs world-state)
  is unstated. M6 must pick one; no OSS candidate decides it.

---

## 3. Candidate catalogue — summary verdicts

Inspected commit = shallow clone HEAD at audit time (2026-12-29). "Latest tag"
is from `git ls-remote --tags` at the same time. These are discovery pins,
**not** adoption pins (adoption architecture §6.3).

| Candidate | URL | Inspected SHA (branch) | Latest relevant tag | Verdict |
|---|---|---|---|---|
| Traffic Sim | github.com/czoka/traffic-sim | `f99a90187989627326d4bc39767809f4918b1756` (main) | none | **DEFER** — licence + handedness + Android gates (§5.1); intended shape if gates pass: EXTRACT `core/` |
| Terrain3D | github.com/TokisanGames/Terrain3D | `2d1bf6272afee3fc11f05051eb8289544d6cf922` (main) | v1.1.0-stable | **DEFER** — M2 + Godot 4.7 build spike (§5.3) |
| Godot Road Generator | github.com/TheDuckCow/godot-road-generator | `7cbefde04e57a84499c5d8ba636c9cb4fd7d22c0` (main = v0.9.5) | v0.9.5 | **DEFER** — geometry-stage spike behind M3 graph (§5.4) |
| Godotiles | github.com/ziv/godotiles | `0f6f7d408f6adec581822bd1280cafb9842be390` (main = v0.1.3) | v0.1.3 | **REJECT** (runtime; reference only, §5.2) |
| Godot Heightmap Plugin (HTerrain) | github.com/Zylann/godot_heightmap_plugin | `49887ff956f02263d9013006fa1994d34643a199` (master) | none fetched | **REJECT** (runtime terrain; reference only) |
| GDAL | github.com/OSGeo/gdal | `81d920ebf805b216d57ca04ad7aa93d6aea7783e` (master) | v3.13.4 stable (3.14 betas exist) | **ADOPT** — offline/build-time only, pinned stable at M3 |
| PROJ | github.com/OSGeo/PROJ | `150a9441203a02d7fce0cf2b104323baf2813289` (master) | 9.9.1 (see §4.7) | **ADOPT** — offline, via GDAL; never shipped |
| Tippecanoe | github.com/felt/tippecanoe | `a888304b19cf1ed144341a8218a9421f47248d4e` (main) | none stable fetched | **REJECT** (game tiles; optional debug-viz only) |
| GUT | github.com/bitwes/Gut | `cf45f668709d988346e766afee916d4169a9283b` (main, Godot 4.6 line); `godot_4_7` tip `aeb5d4f3f7f0a6c9b5e178876d6c99b791fda605` fetched | v9.7.1 (godot_4_7) | **ADOPT** — dev/test only, pinned godot_4_7 line |
| RecastNavigation | github.com/recastnavigation/recastnavigation | `b4acaf060c35b1358733a6476f511097c87743f8` (main) | v1.6.0 | **DEFER** — M4 ped-nav comparison only |
| Osmium-tool | github.com/osmium-tool/osmium-tool | clone failed, exit 128 (§8) | — | **UNVERIFIED** |
| SUMO, QGIS (as wholes) | eclipse-sumo/sumo; qgis/QGIS | not cloned in this run | — | **UNVERIFIED** (see §8; QGIS need is covered by GDAL/PROJ kernel) |

No candidate receives ADAPT today: every ADAPT-shaped need found (handedness
in Traffic Sim, editor-to-pipeline in Terrain3D) sits behind a spike that
must first prove the base system adoptable at all.

## 4. Candidate evidence

Evaluation dimensions (ticket §5) are compressed per candidate as
Capability / Correctness / Godot-4.7 / PC / Android / Performance-arch /
Extensibility / Maintainability / Licence / Overlap, each **Pass /
Conditional / Fail / Unknown** with the evidence path. Shared contract,
fork and test requirements are in `OSS_ADOPTION_ARCHITECTURE.md` §4–§6 and
are not repeated verbatim per candidate; each entry names its boundary.

### 4.1 Traffic Sim — DEFER (EXTRACT `core/` only if all gates pass)

- **What it is [Inspected]:** a complete 2D road-editor + city/traffic/ped
  simulation *application* (`game/`, GL Compatibility, y-down metres) around a
  genuinely Godot-independent C++ core: `grep godot core/` hits only two
  comments; core includes only `tsim/*`, Clipper2, nlohmann/json and stdlib.
  ~19,800 lines core src+headers. Subsystems: editable `RoadMap` (nodes/
  segments/profiles/turn rules/no-change zones) → `RoadGeometry` → compiled
  `Network` (lanes/connectors/conflict points) → `Traffic` simulation
  (IDM car-following, MOBIL-style lane changes, junction grants, signals,
  roundabouts, parking, buses/coaches/bikes, pedestrians with crossings and
  bus riding, plus M5–M7 economy/city layers Red Dust does not need).
- **Capability:** Cond/Pass for traffic+peds *algorithms*; Fail for 3D
  rendering, terrain/elevation beyond discrete levels (5 m steps, grade-
  limited ramps), player physics, missions/save as game features.
- **Correctness:** Pass-by-inspection — 105 doctest `TEST_CASE`s across
  `tests/test_*.cpp`, per-milestone golden state hashes (e.g.
  `GoldenScenario::kExpectedHash` in `core/include/tsim/sim.h`,
  `TrafficGolden` in `traffic_run.h`), determinism rules documented in
  `core/include/tsim/types.h` (no libm transcendentals in tick, `-ffp-contract=off`).
  **[CI-config]** `.github/workflows/ci.yml` builds desktop (Linux/Win/macOS)
  + web, runs `scons tests bench`, Godot 4.7.2 smoke tests. Not run here.
- **Godot:** Pass (desktop) — SConstruct `api_version 4.7`, extension bridge in
  `extension/src/` separate from `core/`. **Android: Fail (evidence)** — no
  android platform in SConstruct/CI/README; arm64 buildability Unknown until S3.
- **Licence: Fail (blocking).** No root `LICENSE`/`COPYING` in the clone;
  only `third_party/clipper2/LICENSE` (BSL-1.0), `third_party/nlohmann/LICENSE.MIT`,
  `third_party/doctest/LICENSE.txt` (MIT). Absent a licence the core is
  all-rights-reserved by default: **reading/reference is fine, extraction is not.**
- **Boundary if licensed:** EXTRACT `core/` (network/traffic/peds + tests)
  behind adoption-architecture §4.3; avoid `game/`, `extension/` editor code,
  economy layers. Red Dust changes: handedness flag (§5.1), 2D→3D pose map,
  elevation sampling, sim↔Godot-physics seam. Fork: pinned fork, handedness
  patch listed upstream. Alternatives: custom agents (fallback, same adapter
  tests); RoadGen agents rejected for sim role (editor-path following, no
  junction-conflict model inspected).

### 4.2 Terrain3D — DEFER (M2 spike S2 decides adopt-vs-custom)

- **What it is [Inspected]:** C++ GDExtension terrain system (`src/`, ~11,500
  lines) + GDScript editor addon (`project/addons/terrain_3d/`): clipmap-style
  multi-LOD terrain regions, heightmap import (incl. HTerrain/Gaea/etc. per
  README), sculpting/painting, foliage instancing with LOD/impostors,
  collision (`Terrain3DCollision`), navigation baking docs. MIT
  (`LICENSE.txt`, © TokisanGames contributors). Godot-cpp submodule pinned
  (`7d69bf21…`, not initialised in the filtered clone).
- **Capability:** Pass for terrain rendering/collision/foliage *plumbing*;
  Conditional for Red Dust's fixed authored-tile model (its centre of gravity
  is an editable terrain, hence the importer boundary in adoption §4.4).
- **Correctness:** **[CI-config]** builds Win/Linux/macOS/iOS/**Android
  (arm32+arm64)**/web; `tests.yml` runs `tests/test_*.cpp` inside the demo on
  **Godot 4.6-stable**. Not run here.
- **Godot 4.7: Unknown.** Inspected HEAD: SConstruct `api_version 4.6`,
  `terrain.gdextension` `compatibility_minimum = 4.6`, project features
  `"4.6"`. A 4.6-API GDExtension *may* load on 4.7 — that is exactly what
  spike S2 must prove by building, not by assertion.
- **PC:** Pass-by-CI-config (desktop builds). **Android:** Conditional —
  binaries/workflows exist, but upstream `doc/docs/platforms.md` (written for
  0.9.1/Godot 4.2, stale vs HEAD) calls Android "still a bit experimental",
  prescribes `max_regions` 64–256 and ETC2/ASTC, and warns some devices may
  not fully support texture arrays. Renderer support claims there
  (Forward+/Mobile/Compatibility "fully supported") predate any 4.7 evidence.
- **Boundary/max risk:** region data must stay *generated from M3 tiles*, or
  Terrain3D becomes a second height truth. Overlaps HTerrain plugin (choose
  at most one terrain system) and partially Godotiles (rejected).

### 4.3 Godot Road Generator — DEFER (downstream geometry stage only, spike S4)

- **What it is [Inspected]:** pure-GDScript editor plugin (`addons/road-generator/`,
  MIT, plugin v0.9.5 = inspected main) generating 3D road meshes at
  intersections from authored `RoadPoint`/`RoadSegment`/`RoadContainer` nodes,
  plus `RoadLane`/`RoadLaneAgent` lane-following demo agents. Procedural core:
  `procgen/segment_geo.gd`, `procgen/intersection_ngon.gd` (~7,200 lines in
  nodes+procgen), incl. a `connectors/terrain3d_road_connector.gd`.
- **Capability:** Pass for *geometry generation from a lane model*;
  Conditional/Fail as traffic simulation (agents follow lanes; no junction
  conflict/grant model was found in the inspected nodes) and Fail as an
  authoritative graph for Red Dust (its container *is* its truth — adopting
  it as truth would fork lane topology away from M3, §7).
- **Godot:** README table claims 4.4+; demo project features `"4.4"`;
  **[CI-config]** GUT tests (`test/unit/test_*.gd`, 11 files) run only on
  Godot 4.4.1/4.5.1. **4.7: Unknown** until a smoke import+test run (cheap:
  GDScript-only). **Android:** no native code, so no ABI risk; runtime cost is
  generated-mesh/node cost, to be measured in M4 — but Red Dust would ship
  *baked pipeline meshes*, not live editor generation, by design.
- **Handedness:** lanes are explicit data — `traffic_dir` per `RoadPoint`
  with validation "list all REVERSE lanes before FORWARD lanes"
  (`road_point.gd:273`), lane ordering documented left-to-right in top-down
  orientation. A left-hand cross-section is therefore *representable* at data
  level; whether intersection lane-matching (`test_match_lanes.gd` etc.) and
  agent side assumptions behave under a left-hand profile is **[Unknown]** —
  that is spike S4, not an assumption.
- **Boundary:** consume §4.1 graph → emit meshes/markings/connectors that
  must agree with the graph (adoption §4.1 test). Retain candidate code:
  `procgen/`; avoid: editor UI, demo agents, container-as-truth.

### 4.4 Godotiles — REJECT (runtime); reference only

- **What it is [Inspected]:** Rust GDExtension (`rust/`, godot crate
  `api-4-4`, `compatibility_minimum = 4.4`) streaming real-world terrain:
  quadtree LOD, worker-thread downloads, on-disk tile cache, large-world
  shifting. Dual MIT/Apache-2.0 (`LICENSE-MIT`, `LICENSE-APACHE`). Demo
  targets Godot 4.4+ "developed on 4.7"; **[CI-config]** Linux CI runs
  `cargo test` + Godot **4.7.1** headless smoke (`tests/godot/smoke.gd`).
- **Android: Fail (evidence)** — `.gdextension` lists only macOS/Linux/Windows
  libraries; no Android workflow. Building arm64 Rust is possible in
  principle but is new-work against a v0.1.3 codebase.
- **Fit: Fail for Red Dust's requirement** (§5.2): provider downloads at
  runtime (Esri/Mapbox imagery, Mapzen Terrarium elevation in
  `rust/src/core/source/`), synthesized terrain above native zoom, provider
  terms unverified here, network/cache behaviour unwanted in a shipped
  fixed-slice game. Its zoom-9–22 global model solves a problem M3
  explicitly does not have.
- **Retain as reading:** tile-cache/store and shifting arithmetic
  (`rust/src/core/store.rs`, `lod.rs`) for the custom streamer. That is
  reference, not extraction (no boundary needed that GDAL+custom tiles lack).

### 4.5 Godot Heightmap Plugin (HTerrain) — REJECT (runtime)

- **What it is [Inspected]:** pure-GDScript heightmap terrain editor/runtime
  (`addons/zylann.hterrain/hterrain*.gd`, mesher/chunk/collider/detail
  layers), MIT-style (`LICENSE.md`, © Marc Gilleron). README: **Godot 4.6+**,
  and crucially *"not in active development… only bug fixes"*; no CI workflows
  in clone (templates only), no test suite found.
- **Godot 4.7: Unknown** (4.6+ claim, no CI); **Android:** no native barrier,
  GDScript mesher cost unmeasured. **Overlap:** directly competes with
  Terrain3D, which already imports HTerrain data — adopting both would be two
  terrain truths; adopting HTerrain *instead* trades a tested C++ mesher +
  Android builds for an unmaintained GDScript one. REJECT; keep
  `hterrain_mesher.gd` as mesher reference for the custom-tile fallback.

### 4.6 GDAL — ADOPT (offline/build-time only)

- **What it is [Inspected]:** OSGeo geospatial raster/vector library + CLI
  (`apps/ogr2ogr_*`, `gdalwarp_*`, `gdal_translate_*`, `gdalinfo_*` in clone),
  CMake build, extensive CI incl. Docker/Alpine/conda **[CI-config]**.
  Licence: MIT-style with per-driver notices (`LICENSE.TXT` — read the whole
  file at adoption; some drivers carry additional terms). Latest stable tag
  observed: v3.13.4 (3.14 betas exist — pin stable, never HEAD).
- **Fit:** Pass for M3's exact jobs: snapshot reprojection to a pinned metre
  CRS, DEM raster handling/resampling, vector (GeoJSON/shapefile/…) conversion,
  format validation. Android/PC runtime relevance: **none by design** — it
  never ships (adoption class B). Godot compatibility is irrelevant offline;
  output contract is §4.2 tile packages.
- **Boundary:** pinned stable release + recorded invocation recipes in the
  pipeline; provenance per *dataset* still governed by M3 licence checks
  (GDAL's licence does not licence the data passed through it).
- **Alternatives:** QGIS (GUI suite over the same kernel — UNVERIFIED as a
  whole, unnecessary), raw PostGIS/GeoPandas stacks (more moving parts for
  the same kernel jobs). GDAL+PROJ is the smallest sufficient kernel.

### 4.7 PROJ — ADOPT (offline, inside GDAL)

- **What it is [Inspected]:** coordinate-transformation library + `projinfo`/
  `cs2cs` apps (`src/apps/`), MIT-style (`COPYING`). Latest-tag family observed
  via ls-remote includes 9.9.1 as highest `X.Y.Z` (older `proj_4_*` naming
  also present); adoption pins one stable release and verifies behaviour.
- **Fit:** Pass — this is the CRS authority: pinned CRS choice (UTM 36S-class,
  EPSG:32736 candidate per ARCHITECTURE §4.1), axis-order/datum checks via
  `projinfo` before any tile is cut. No runtime role; Godot never sees
  EPSG/lat-lon (ARCHITECTURE principle 6).
- **Risk note:** the M3 ticket must *verify* EPSG:32736 axis order/units in
  the pinned build rather than trusting this audit's naming.

### 4.8 Tippecanoe — REJECT (game tiles)

- **What it is [Inspected]:** BSD-3-style (`LICENSE.md`, Protomaps/Mapbox)
  C++ tool building **Mapbox vector tilesets** (MVT/`pbf`) from
  GeoJSON/FlatGeobuf/CSV — a web-map rendering format with zoom-based
  generalisation, not game geometry/meshes.
- **Verdict basis:** wrong output abstraction for §4.2 (runtime would need an
  MVT decoder + mesh builder — strictly more work than GDAL→tile packages).
  Optional M3 debug visualisation only; no adoption action planned.

### 4.9 GUT — ADOPT (dev/test only)

- **What it is [Inspected]:** GDScript unit-test framework for Godot
  (MIT, `addons/gut/LICENSE.md`). Inspected clone `main` is the Godot-4.6
  line (project features `"4.6"`); its README version table maps
  **v9.7.1 (`godot_4_7` branch) → Godot 4.7.x**, and the branch tip
  `aeb5d4f3…` (== v9.7.1) was fetch-verified. Road Generator vendors a GUT
  copy and runs it in CI — independent evidence the framework fits headless
  Godot testing **[CI-config]**.
- **Fit:** Pass for subsystem-19 unit tests (contracts, validators, graph
  logic) *alongside* Ticket-003's `dev_capture` scenario asserts — different
  levels, not competitors. Ship rule: editor/test only, excluded from release
  exports (verify with Ticket-003 §3.3 mechanism in M1; M8 re-verifies).
- **Boundary:** pin the `godot_4_7` v9.7.1 line — never `main` (which tracks
  a different Godot minor). Record tag→SHA in the register at adoption.

### 4.10 RecastNavigation — DEFER (comparison only)

- **What it is [Inspected]:** dependency-free C++98 navmesh library
  (Recast/Detour/DetourCrowd/TileCache), permissive custom licence
  (`License.txt`, © Mikko Mononen — read fully at any adoption), CMake,
  `Tests/` + CI **[CI-config]**, latest tag v1.6.0.
- **Fit:** Conditional for ped navigation *if* Godot's built-in
  NavigationMesh/Agent3D fails M4's dense-tile crossing/avoidance acceptance.
  Godot already provides navmesh baking/agents in-engine (no clone needed to
  know the baseline ships them — the M4 spike compares behaviour, not brochures).
  Costs if adopted: C++ integration (GDExtension or offline bake), Android
  build, streamed-tile navmesh memory — all unjustified until a demonstrated need.
- **Boundary if ever used:** offline navmesh bake per tile behind the same
  ped-route interface; DetourCrowd only on demonstrated avoidance need.

### 4.11 Unverified candidates

- **Osmium-tool — UNVERIFIED.** Clone of
  `https://github.com/osmium-tool/osmium-tool` failed in this environment:
  `fatal: could not read Username for 'https://github.com': terminal prompts
  disabled`, exit 128 (also on `git ls-remote`). No source was inspected;
  nothing is claimed about it. Smallest follow-up: retry the clone from a
  networked dev machine during M3 tool selection (only if OSM-extract
  handling beyond GDAL's OSM driver is actually needed).
- **SUMO (Eclipse SUMO) — UNVERIFIED.** Not cloned (large tree; offline
  traffic reference whose OD/network tooling overlaps Traffic Sim's core
  with heavier deployment). If MT-3 fails, a *timeboxed* SUMO-as-offline-
  validator look is the follow-up — Red Dust would not ship SUMO runtime.
- **QGIS as a whole — UNVERIFIED and unnecessary.** Its kernel is GDAL/PROJ
  (§4.6–4.7, adopted); the GUI suite adds no pipeline capability M3 needs.

---

## 5. Deep dives on the ticket's architectural questions

### 5.1 Traffic Sim as simulation foundation — DEFER; EXTRACT `core/` iff gates pass

Evidence from the inspected clone at `f99a9018…` (paths relative to clone root):

- **Core independence: Pass.** `core/` has no Godot includes (only comments
  mention Godot); the bridge is `extension/src/`; native tests/bench build
  without godot-cpp (`SConstruct` "Native tests and benchmark" section).
  Build deps: godot-cpp submodule (`507ed9d8…`, fetchable), Clipper2 +
  nlohmann-json vendored with licences, doctest for tests, Python/SCons.
- **Data model is the right shape.** Editable `RoadMap`
  (`core/include/tsim/road_map.h`: nodes, segments, `Profile` cross-sections,
  `TurnRule`s, no-change zones, crossings, fences, stops/depots/routes,
  spawners with OD weights, versioned JSON in `road_map_json.h`, current
  `kRoadMapVersion = 7`, byte-stable round-trip) compiles via
  `road_geometry.h`/`network.h` into lanes+connectors+conflict points consumed
  by `Traffic` (`traffic.h`) and pedestrians (`ped_network`, crossings,
  signal walk phases). Tick API: `Simulation::tick()`/`Traffic` fixed-step
  (10 Hz), poses exposed for interpolation (`sim.h`). This maps cleanly onto
  adoption §4.1/4.3 — which is precisely why extraction (not the editor app)
  is the interesting shape.
- **Coverage vs Red Dust:** junction priority/signals/roundabouts
  (`JunctionControl`, `SignalPlan`, `Roundabout` — all present), car-following
  (IDM), lane changes (MOBIL-style), parking (parallel/angle/perpendicular),
  buses/coaches + stops/depots/routes, pedestrians + crossings + bus riding,
  bikes. Gaps: 3D/elevation only as levels+ramps, no player-vehicle physics
  (by design — adapter seam), economy/city layers unwanted, **no Android**.
- **Handedness: FAIL as-is, embedded.** No global handedness flag exists
  (grep over `core/` for handedness/keep-right concepts). Right-hand traffic
  is baked into at least: `Profile` valid lane ordering
  `[sidewalk/parking…][backward…][forward…][parking/sidewalk…]` looking
  from→to (`road_map.h`); junction default `JunctionControl::RightHand`
  ("yield to the right", ibid.); lane-change bias
  `gain += left ? -0.1 : 0.1; // keep right unless overtaking`
  (`core/src/traffic.cpp:1630`); roundabouts "circulate counter-clockwise
  (right-hand traffic)" (`road_map.h` `Roundabout`); `right_on_red` EU rules
  (`SignalPlan`); `Vec2::right()` semantics (`types.h`). Mirroring the world
  (negate one axis at import) is **not** a safe shortcut: it would flip
  geometry handedness vs Godot 3D, break crossing/fence side conventions and
  every golden fixture. Correct path = one explicit `handedness` parameter
  threaded through profile derivation, yield side, lane-change bias and
  roundabout circulation, proven by new left-hand golden fixtures (MT-3/S5).
  Until that spike exists, "supports left-hand traffic" is unclaimed.
- **2D→3D:** core coordinates are Godot-2D (x right, y down, metres;
  `types.h`). Adapter must define (x, y₂d) → Godot XZ mapping, sample terrain
  elevation per pose (levels alone are insufficient on Harare heightfields),
  and decide grade handling for ramps vs heightfield. Bounded, but real work.
- **Determinism: Pass (design)** — documented tick rules + per-milestone
  golden hashes + CI across desktop platforms. Red Dust value: the *pattern*
  (seeded RNG, state hash, golden fixtures) is adoptable even if the code
  licence fails (patterns/ideas, written fresh, are not the code).
- **Verdict path:** G-LIC licence → EXTRACT `core/` (pinned fork, thin
  handedness patch) behind §4.3. No licence, or S5 failure ⇒ REJECT code,
  keep fixtures/patterns as tests for custom agents. The editor/game is
  rejected in all branches.

### 5.2 Offline GIS pipeline vs runtime geospatial engine — offline wins decisively

Red Dust's requirement (ARCHITECTURE §4.1, Roadmap M3) is a **fixed, pinned,
attributed Harare slice**, reproducibly built — not "anywhere on Earth at
runtime". Against that requirement: live/provider streaming (Godotiles,
§4.4) imports network dependence, provider terms, cache management, and
synthesised-zoom fidelity loss, while solving none of M3's problems; the
offline route (GDAL/PROJ → §4.2 tile packages) gives byte-reproducible
outputs, per-source licence control *before* data lands, tile-local origins
for float safety, and zero runtime GIS weight on Android. Runtime needs are
only tile streaming around the player (custom streamer, M4) — a local-file
problem, not a provider problem. **Decision shape: ADOPT offline (§4.6–4.7),
REJECT runtime geospatial (§4.4).**

### 5.3 Terrain3D vs custom streamed terrain — DEFER to spike S2 (M2)

Terrain3D (evidence §4.2) brings a maintained C++ mesher, multi-LOD regions,
collision and foliage instancing, with Android build *workflows*. Against
adoption: inspected HEAD is Godot-API **4.6** (4.7 Unknown), its docs' Android
status is self-described experimental with texture-array caveats, and its
editor-first model must be subordinated to M3 tile truth (§4.4 adapter).
A custom streamed-heightfield renderer (per-tile merged meshes + collision,
MultiMesh scatter — ARCHITECTURE §4.2's existing proposal) has zero
native/API risk and likely suffices for a fixed Harare slice, at the cost of
owning LOD stitching/terrain-shader work. Spike S2 (adoption roadmap)
decides on measured 4.7-build + on-device evidence; this audit does not
pre-decide it. Renderer interaction: Terrain3D claims Forward+/Mobile/
Compatibility support in docs written pre-4.7 — treat as hypotheses for the
S2 matrix, never as M2 substitutes.

### 5.4 Road generation role — downstream geometry stage candidate, never authority

ROADMAP/ARCHITECTURE already make one asset authoritative: the M3 lane graph
("this graph is both the visual road builder's input and traffic's router",
BASELINE_AUDIT §5.3). Godot Road Generator's container graph would be a
*second* lane truth the moment it is authored in — hence: **not authoritative;
not visual-only either** (its geometry value is real: segment/intersection
mesh generation with lane-accurate markings). Recommended role if S4 passes:
**geometry-generation stage downstream of §4.1** in the M3 pipeline (offline,
baked into tile packages), with graph↔mesh↔connector agreement as its
acceptance test. Its editor workflow and demo agents stay unused. If S4
fails, custom geometry generation from the same graph (Traffic Sim's
`road_geometry` is a second reference for that generator) replaces it.

### 5.5 Runtime vs offline classification (summary)

| Tool | Class (adoption §2) | Ships? |
|---|---|---|
| GDAL/PROJ | B offline content tools | No |
| GUT | C/D dev+test | No (editor/CI only) |
| Terrain3D (if S2 passes) | A runtime + C editor | Yes (PC+Android binaries, if adopted) |
| Traffic Sim core (if gates pass) | A runtime (extracted core) / E reference until then | Yes, only post-licence extraction |
| Road Generator (if S4 passes) | B pipeline geometry stage (procgen code at build time) | Baked meshes ship; plugin does not |
| Godotiles / HTerrain / Tippecanoe | E reference (Tippecanoe: optional M3 debug viz) | No |
| RecastNavigation | E today; possible B (offline bake) only if M4 proves need | No (unless DEFER lifts) |

---

## 6. Overlap and incompatibility map

- **Terrain slot (one only):** Terrain3D vs HTerrain plugin vs custom tiles
  vs Godotiles-as-terrain. Compatible pairs: none as co-runtimes. Terrain3D
  imports HTerrain *data*, which makes HTerrain a format reference, not a
  co-dependency.
- **Lane-topology slot (one only):** M3 graph (truth) → {RoadGen procgen
  geometry, sim-core connectors}. RoadGen-as-author + Traffic-Sim-core is
  the explicitly incompatible pairing (two lane truths).
- **Geo slot:** GDAL/PROJ (adopted offline) vs Godotiles providers (rejected
  runtime) vs Tippecanoe MVT (rejected format). These are alternatives, not
  complements, at runtime.
- **Ped-nav slot:** Godot Navigation vs Traffic-Sim ped network vs Recast —
  decide at M4 by behaviour; at most one owns ped routing (the sim adapter
  consumes whichever route source the spike picks).
- **Test slot:** GUT (unit) + dev_capture asserts (scenarios) are
  complementary layers; neither replaces the other.

## 7. Final synthesis (ticket §9)

1. **Stop building from scratch:** CRS conversion & raster/vector handling
   (GDAL/PROJ), GDScript unit-test framework plumbing (GUT).
2. **Adopt/adapt/extract first:** ADOPT GDAL/PROJ offline (MT-1, M3) and GUT
   dev-only (MT-7, M1). First *code-system* extraction candidate is Traffic
   Sim `core/` — gated, see Q8.
3. **Blocked by M2 platform evidence:** Terrain3D (4.7 build + Android device
   + renderer matrix), any Traffic-Sim Android claim, RoadGen 4.7 smoke
   (cheap but still unrun), Recast Android cost. Desktop-looking demos settle none of these.
4. **Remain custom:** lane-graph & tile-package formats/schemas, building
   facade/typology authorship, missions/game-state, save/settings, audio
   content/events, interaction framework, Zimbabwean content, tile streamer,
   sim adapter (§4.3) regardless of core choice.
5. **Most valuable first integration:** pinned GDAL/PROJ offline kernel
   (MT-1). Evidence: exact M3 job fit; MIT-style licences inspected in-clone;
   mature CLI surface (`ogr2ogr`/`gdalwarp`/`projinfo`) inspected; zero
   runtime/Android/renderer coupling by construction; unblocks every
   downstream world decision. (GUT is equally safe but lower leverage —
   additive test plumbing, hence MT-7's rank despite being easy.)
6. **Dependency order:** M1 harness/GUT → M2 spikes (S2/S3) + renderer
   decision → M3 GDAL/PROJ pipeline + graph/tile contracts (+S4/S5 spikes)
   → M4 terrain slot + sim adapter production → M5–M8 custom gameplay/release.
   Full plan: `OSS_INTEGRATION_ROADMAP.md`.
7. **Lock-in / second-truth risks:** RoadGen container as author (avoided by
   §5.4), Traffic Sim `RoadMap` JSON as persisted truth (graph stays Red
   Dust-owned; sim consumes a compiled form), Terrain3D regions as authored
   heights (tile packages stay truth), Godotiles provider cache (rejected),
   GUT suites coupling to addon internals (keep tests at Red Dust APIs).
8. **Top unresolved questions needing targeted spikes:**
   (a) Will Traffic Sim's author licence `core/` permissively? (G-LIC — ask first, cheapest blocker)
   (b) Can handedness be reduced to one tested flag in that core? (S5)
   (c) Does Terrain3D build and run correctly at Godot API 4.7 on arm64 Android? (S2)
   (d) Does RoadGen procgen agree with an external left-hand graph at fixtures? (S4)
   (e) Does the Traffic core build for Android arm64 at all? (S3)
   (f) Which EPSG:32736 axis-order/unit facts hold in the pinned PROJ build? (M3 verification step)
   Ranked mega-tickets with gates/out-of-scope: `OSS_INTEGRATION_ROADMAP.md` §3 (MT-1…MT-7).

## 8. Verification performed for this ticket

- Repository inventory re-derived from source (`git ls-files`, line counts,
  greps for `KEY_*`/`InputMap`/export/nav/save/audio) — §2. No Godot binary
  exists in this environment (`godot: command not found`), so **no Godot
  runtime check was run or is claimed**; M0's qualified baseline is cited,
  not re-executed.
- Clones: 11 successful shallow-filtered clones (SHAs in §3) + 1 GUT branch
  fetch (`godot_4_7`); Osmium-tool clone failed exit 128 (exact error in
  §4.11) and is marked UNVERIFIED. No candidate was built; no candidate test
  suite was executed — upstream CI is cited as configuration only.
- Deliverable checks actually run: local markdown link/path resolution over
  the three new docs + edited `ROADMAP.md`/`docs/ARCHITECTURE.md` (all
  relative links resolve); verdict/SHA presence grep over this file;
  `git diff --check` (exit 0); `git status` review confirming changes are
  limited to the three new docs + `ROADMAP.md` + `docs/ARCHITECTURE.md`
  (pre-existing untracked `opencode.jsonc` is workflow-generated, not ours).
  Upstream URLs were **not** link-checked (headless rule); only repo paths were.
- No dependency was added to the project (no `addons/`, no manifests, no
  submodules); no gameplay/settings/workflow/ticket files were modified.
- Outstanding, stated plainly: the landscape is **not fully qualified** —
  Traffic Sim licensing, all Godot-4.7/Android runtime questions, Osmium,
  and SUMO remain open exactly as flagged in §4.11 and §7-Q8.
