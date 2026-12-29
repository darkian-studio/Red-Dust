# Red Dust — OSS Adoption Architecture (Ticket 004)

Status: **architecture recommendation derived from
[`docs/audits/OSS_LANDSCAPE.md`](audits/OSS_LANDSCAPE.md).** Nothing here is
integrated yet. Confirmed decisions (Godot 4.7, PC+Android target, Harare
setting, left-hand traffic, replace-grid direction) come from `ROADMAP.md`
and `docs/ARCHITECTURE.md`; every third-party choice below is gated by the
spikes in [`OSS_INTEGRATION_ROADMAP.md`](OSS_INTEGRATION_ROADMAP.md) and must
not be read as an existing dependency.

## 1. Principles

1. **Red Dust owns the contracts; third parties fill slots behind them.**
   Road graph, lane topology, tile packages, terrain height access, and the
   simulation tick are Red Dust-owned interfaces. An upstream system that
   cannot sit behind such an interface without becoming the owner of another
   system's data is rejected or reduced to reference, however capable it is.
2. **One source of truth per concern.** Roads/lanes: the M3 lane graph.
   Terrain heights: the M3 heightfield tiles (or Terrain3D regions *fed by*
   those tiles, never authored independently). Simulation state: one sim
   core. Any candidate creating a second truth (Road Generator as author,
   Godotiles provider cache as world) is disqualified from that role.
3. **Offline before runtime.** GIS conversion belongs in build-time tools
   (GDAL/PROJ, pinned, never shipped). Runtime dependencies must earn their
   place against the M2 device evidence; GDScript-only and engine-built-in
   options are preferred over native extensions when capability is equal.
4. **No unpinned `main`.** Every adopted component is pinned by
   tag/commit SHA + licence text + build recipe (Godot API version, CI job)
   before first use. HEAD-of-main inspection (as in the landscape audit) is
   discovery evidence, never an integration recommendation.
5. **Reversible by design.** Each adoption names its replacement path and the
   adapter surface that makes replacement a bounded change (§7).

## 2. Dependency classes (runtime vs offline)

| Class | Contents | Ship? | Current recommendation |
|---|---|---|---|
| **A. Shipped runtime** | GDExtensions/native libs in PC/Android builds | Yes | **None adopted yet.** Terrain3D (candidate, M2-gated) and a Traffic-Sim-core extraction (candidate, licence+handedness+Android-gated) are the only contemplated entrants. |
| **B. Build-time / offline content tools** | GDAL (+PROJ inside it), pipeline scripts | **No** | **ADOPT** (pin a stable GDAL release in M3; verify EPSG:32736 axis order with `projinfo` then). Produces attributed tile packages; tools and intermediate rasters never enter the APK. |
| **C. Editor/dev-only** | GUT (pinned `godot_4_7`/v9.7.1 line), Terrain3D editor *if* Terrain3D is adopted | Editor only | **ADOPT GUT** for unit tests alongside Ticket-003's scenario harness; ensure release exports exclude test addons (verify in M1/M8). |
| **D. Test/validation** | GDAL-based tile validators, custom headless Godot validators, upstream test suites run against pinned forks | No (reports committed) | Build in M3/M4; run upstream suites (e.g. doctest/RoadGen GUT tests) only against a pinned fork during its spike. |
| **E. Reference only** | Traffic Sim (until gates pass), Godotiles core ideas, HTerrain mesher, Tippecanoe output format | No | Read, cite, learn; do not copy code without a licence (Traffic Sim has none today). |

## 3. Target dependency architecture

```
OFFLINE (build machine, never shipped)
  geo snapshot (pinned, provenance file per source)
      └─ GDAL/ogr2ogr + PROJ ──► projected metre CRS ──► M3 pipeline (custom)
              │                        │
              │                        ├─► lane graph (AUTHORITATIVE: nodes/edges,
              │                        │    lanes, junctions, crossings, left-hand)
              │                        ├─► heightfield tiles + pad rules
              │                        └─► building footprints/heights + style ids
              ▼
        attributed tile packages (Red Dust format, versioned) ── provenance/

RUNTIME (PC + Android, same codebase)
  Tile streamer (custom; loads tile packages around player)
      ├─ Terrain adapter ──► [Terrain3D regions | custom heightfield meshes]  (M2 spike decides)
      ├─ Buildings/roads meshes + collision (merged per tile; RoadGen geometry
      │    stage may feed this IF the M3 spike adopts it — graph stays truth)
      └─ Scatter (MultiMesh; Terrain3D instancer only if Terrain3D adopted)

  Sim adapter (Red Dust-owned tick API, §4.3)
      └─ [extracted sim core | custom lane-following agents]  (M4, licence-gated)
            ▲ poses (lane id, s, speed) — no Godot types inside the core

  Gameplay (custom): player, vehicles (VehicleBody3D, retained), interaction,
  missions, save/settings, audio buses, HUD/InputMap (M1/M2/M6)

DEV-ONLY: GUT unit tests · dev_capture scenario harness (Ticket 003) ·
          benchmark harness · pipeline/graph/tile validators
```

Overlaps are resolved by construction: Terrain3D-vs-custom-terrain is *one*
adapter slot; RoadGen-vs-traffic-core lane topology is *not* two slots — the
graph is upstream of both, and only the graph writes lane truth.

## 4. Interface contracts (adapter surfaces)

### 4.1 Lane graph (owned in M3; consumed by geometry + sim + agents)

Minimum data the graph must publish (exact schema is an M3 deliverable; this
is the contract any candidate must be able to consume or produce):

- Nodes: stable id, tile-local position, junction control kind
  (yield/priority/stop/signal/roundabout), signal plan reference where any.
- Edges: stable id, centreline curve (sampled polyline + tangents in
  tile-local metres), width, surface/landuse class.
- Lanes per edge: ordered cross-section with per-lane type
  (general/bus/bike/turn/parking/sidewalk), **travel direction relative to
  edge orientation**, width, and the **handedness flag for the whole graph**
  (Zimbabwe = left) from which lane side assignment is *derived*, never
  hand-authored per edge twice.
- Junctions: per-approach turn rules (allowed/forbidden/pocket), crossing
  kind + refuge where generated, connector lane ids between approaching and
  departing lanes (the sim's routing primitive).
- Vehicle/pedestrian spawn–sink points and routes references (bus/combi
  stops as graph-attached entities, not sim-internal state).

Acceptance test for any sim/geometry candidate: a builder that walks this
contract and emits (a) drivable connectors satisfying left-hand routing and
(b) meshes whose markings agree with the same lanes. Disagreement between
(a) and (b) is a spike failure, by definition (§2 rule 2).

### 4.2 Tile package (owned in M3; consumed by streamer)

- Versioned package per tile: terrain heightfield (+control/landuse layers),
  merged building meshes + collision + facade style ids, road meshes or
  geometry-stage inputs, scatter seeds + per-tier density budgets, graph
  slice (nodes/edges intersecting the tile, with cross-tile ids stable),
  provenance block (source ids + licence references, per BASELINE_AUDIT §5.5 —
  completed in M3 before any data is committed).
- Tile-local origin in metres; no lat/lon, no EPSG codes at runtime.
- Deterministic build: same snapshot + same pinned tool versions → byte-stable
  or documented-diff outputs (Roadmap M3 acceptance).

### 4.3 Simulation tick (owned adapter; candidate core behind it)

- Fixed-step tick (the candidate's own step is acceptable internally —
  Traffic Sim uses 10 Hz with a documented determinism rule — but the
  *adapter* owns calling it from Godot physics/process frames and mapping
  ticks↔frames).
- In: lane graph (§4.1), spawn/demand description, per-vehicle driver
  parameters (desired speed etc. as data, seeded).
- Out per tick: for each agent — lane id, arc position `s`, speed, pose
  (position + heading) in tile-local/world metres, state flags
  (stopped/crossing/boarding…). **No Godot types cross this boundary**; the
  2D→3D pose mapping (x, −y) → XZ plus elevation sampling is adapter work.
- Player-vehicle interaction seam (Red Dust physics stays authoritative for
  the player's `VehicleBody3D`): proximity/ram → agent stun/recover signals
  at the adapter, preserving today's concept (`traffic.gd` stun/recover)
  without letting the sim core own player physics.

### 4.4 Terrain height access (one slot, two possible fillers)

- `get_height(world_pos) -> float`, `get_normal(world_pos)`, and tile
  load/unload notifications — whether backed by Terrain3D collision or by
  custom heightfield meshes + collision. Vehicle suspension, ped placement,
  building pads, and camera ground checks consume only this interface.
- If Terrain3D is adopted: M3 tiles are *imported into* Terrain3D regions by
  an offline importer; region data is generated output, and the tile package
  (§4.2) remains the committed source. Terrain3D's editor sculpting is a
  dev-only tool over generated data — edits must round-trip through the
  pipeline or be treated as disposable, never as a second height truth.

## 5. Per-candidate boundary summary

| Candidate | Verdict (landscape §4) | Boundary in this architecture | Retain / avoid |
|---|---|---|---|
| GDAL/PROJ | ADOPT (offline) | Class B: snapshot → projected tiles | Retain CLI tools pinned; avoid shipping libs, avoid live downloads at build time |
| GUT | ADOPT (dev-only) | Class C/D: unit tests beside scenario harness | Pin `godot_4_7` v9.7.1 line; exclude from release exports |
| Traffic Sim | DEFER (licence + handedness + Android gates) | §4.3 slot, *if* gates pass: EXTRACT `core/` only | Retain (post-licence): network/traffic/pedestrian core + tests; avoid: editor, game scenes, economy/city layers initially |
| Terrain3D | DEFER (M2 + Godot 4.7 spike) | §4.4 slot | Retain: mesher/collision/instancer + heightmap import; avoid: treating editor regions as authored truth; mobile texture-array settings per its docs |
| Godot Road Generator | DEFER (M3 schema + 4.7 smoke) | Downstream of §4.1: geometry stage only | Retain candidate: `procgen/` geometry; avoid: `RoadContainer` graph as truth, demo agents |
| Godotiles | REJECT (runtime) | Class E reference | Retain: large-world shifting/quadtree ideas as reading; avoid: provider streaming, Rust runtime dep |
| HTerrain plugin | REJECT (runtime) | Class E reference | Retain: mesher concepts; avoid: second terrain system beside Terrain3D/custom |
| Tippecanoe | REJECT (game tiles) | Class E (debug visualisation only, optional) | Avoid: vector-tile runtime format for game geometry |
| RecastNavigation | DEFER (M4 comparison) | §11 alternative behind Godot nav first | Only if 3D navmesh proves insufficient for peds |
| Osmium-tool, SUMO, QGIS-as-a-whole | UNVERIFIED | — | Targeted follow-up only if M3/Osmium need or offline-traffic reference is wanted (§7 of landscape) |

## 6. Provenance, pinning, and fork policy

1. **Third-party register.** Before any adoption lands, add a register
   (proposed: `docs/THIRD_PARTY.md` + per-data-source provenance files under
   the M3 data directory) recording, per component: canonical URL, pinned
   tag/commit SHA, licence name + full text location, copyright holders,
   transitive dependencies (e.g. Traffic Sim's Clipper2/BSL-1.0 and
   nlohmann-json/MIT if ever extracted; Terrain3D's godot-cpp pin), Godot API
   version built against, platforms/binaries shipped, and attribution strings
   that must appear in-game (credits screen, M8) or in packages.
2. **Data provenance is separate from code provenance.** Geographic datasets,
   elevation sources, imagery, and reference photos each carry their own
   terms (BASELINE_AUDIT §5.5). No dataset is committed before its per-source
   licence is verified and recorded (Roadmap M3 gate). Code licences being
   permissive says nothing about data licences.
3. **Pinning.** Adopt by vendoring a release tarball/tag (or submodule pinned
   to SHA) — never `main`, never "latest". Record the upstream tag → commit
   mapping at adoption time (landscape §3 gives the discovery-time mappings;
   adoption-time pins are re-verified then, since upstreams move).
4. **Forks stay thin.** Red Dust changes to an adopted component live in the
   adapter (§4) first; in-fork patches only where the boundary cannot express
   the need (expected example: handedness parameterisation inside a sim core).
   Every in-fork patch is listed in the register with its upstreaming status.
   Prefer contributing generic fixes upstream over carrying divergence.
5. **Updates.** Re-pinning is a deliberate, single-purpose change: run the
   component's own tests + Red Dust adapter/validator/scenario tests +
   benchmark row, update the register, and keep the previous pin until the
   new one passes. No opportunistic upgrades bundled with feature work.
6. **Notices ship.** MIT/BSL/Apache/Zlib notice obligations (per component
   licence text inspected at adoption) are satisfied via the in-game credits/
   attribution surfaces (M8) and included licence files — verified at release,
   not assumed now.
7. **Project licence assumption unchanged.** The repository's MIT licence is
   the working assumption per owner direction (M0). Third-party obligations
   above are *additional* and handled per component; nothing here reopens the
   upstream-provenance question parked in M0.

## 7. Replacement / exit paths

| If this turns out wrong… | …replace it by |
|---|---|
| Terrain3D fails the 4.7/Android spike | Custom heightfield tile meshes behind §4.4 (mesher is the bounded fallback; height *data* format is Red Dust-owned either way) |
| Traffic-core extraction licence/hand-edness/Android fails | Custom lane-following agents implementing §4.3 over the same §4.1 graph (the graph investment is not lost; spike test maps become fixtures) |
| RoadGen geometry stage disagrees with graph | Drop it; generate meshes in the M3 pipeline/custom geometry stage from §4.1 directly |
| GUT ecosystem stalls | Scenario harness (Ticket 003) already covers integration tests; GUT is additive, removal is deleting `addons/gut` + tests |
| GDAL pin ages | Offline tools are re-pinnable per build; committed *outputs* (tile packages) insulate the game entirely |

## 8. What this architecture deliberately does not decide

Renderer per platform (M2), tile size/stream radius (M4), traffic fidelity
beyond the adapter shape (M4 spike), ped navigation stack (M4),
terrain resolution/pad rules (M3), DEM/geo source selection (M3), day/night
and helicopter scope (M6/M7). Each remains a named spike with a gate in
[`OSS_INTEGRATION_ROADMAP.md`](OSS_INTEGRATION_ROADMAP.md); this document
ensures that whichever way a spike lands, the losing candidate was never
allowed to become a second source of truth in the meantime.
