# Ticket 007 — Harare Runtime World Construction and Tile Streaming

**Milestone:** M4 — Runtime world foundation  
**Type:** End-to-end implementation mega-ticket  
**Priority:** Next Red Dust implementation ticket after Ticket 006  
**Status:** Ready  
**Target:** Replace the procedural grid in the actual game scene with a continuously traversable, geographically authentic Harare world assembled from the Ticket 006 package, with terrain, roads, buildings, collision, and player-centred tile streaming.

## 1. Mission

Turn the validated Harare world-data package into the actual Red Dust runtime world.

Ticket 006 delivered a reproducible, engine-independent geographic package and a developer-only visualisation. It did **not** deliver a playable world. The current `world.tscn` still instantiates the old `city.gd` grid and grid-bound ambient traffic. Ticket 007 must bridge that gap.

Deliver a runtime world system that:

- loads the Ticket 006 schema through one authoritative reader;
- renders the real terrain heightfield in Godot 4.7;
- builds road surfaces and useful collision from the directed road network;
- builds real building footprints into extruded structures with collision;
- streams package tiles around the player and unloads distant runtime instances;
- preserves cross-tile topology and stable IDs;
- spawns the player and initial enterable vehicle safely on the real world;
- supports continuous walking and driving across tile boundaries;
- replaces the old grid in the production game scene without deleting it as a clearly labelled test fixture;
- keeps the runtime independent of the separate C++ Red Dust Traffic Engine.

This ticket is about **making the geographic world real and traversable**. It is not a final art pass, a complete traffic AI implementation, or the first playable mission loop.

## 2. Reconcile the current repository before implementation

Read and inspect the actual current versions of:

- `ROADMAP.md`
- `tickets/006-harare-geographic-world-pipeline.md`
- `docs/world-data/SCHEMA.md`
- `docs/world-data/PROVENANCE.md`
- `docs/world-data/VALIDATION_REPORT.md`
- `scripts/world_package_reader.gd`
- `scripts/world_data_viewer.gd`
- `scenes/world_data_viewer.tscn`
- `scenes/world.tscn`
- `scripts/city.gd`
- `scripts/game.gd`
- `scripts/player.gd`
- `scripts/car.gd`
- `scripts/traffic.gd` and `scripts/traffic_car.gd`
- `scripts/peds.gd` and `scripts/ped.gd`
- quality, camera, vehicle and touch systems;
- all current tests and the validation workflow.

Do not assume that the M3 debug viewer is suitable as production runtime code. It is a developer visualisation and currently builds broad aggregate meshes. Extract reusable logic only where the architecture and performance characteristics are appropriate.

Current verified geographic package facts (confirm against the checked-in manifest/report rather than blindly trusting this list):

- Package schema 1.0.0; 25 tiles in a 5×5 arrangement; nominal 1,000 m tile size.
- Package extent is approximately 5 km × 5 km, with a smaller source-data bbox inside it.
- EPSG:32736 projected coordinates and package-local EN metres.
- Godot mapping: X = east, Y = elevation, Z = negative northing.
- Terrain: 101×101 samples per tile at 10 m output spacing, bilinearly resampled from approximately 1-arc-second SRTM. The 10 m grid is **interpolated output spacing**, not 10 m source accuracy.
- 2,413 road segments, 5,512 directed lanes, 15,050 junction connectors, 1,827 graph nodes, 4,548 building footprints.
- 4,508 building heights are typology estimates; only 40 are sourced from explicit height/levels tags. Preserve per-building provenance; never present estimated heights as surveyed facts.
- Only 15 mapped pedestrian crossing features; no inferred sidewalks/crossings in v1.
- Ticket 006 validation reported 544,681 checks, 0 errors and 2 warnings: one connector/building-footprint overlap and one unresolved via-way turn restriction. These are known source/data limitations, not permission to silently fabricate geometry or connections.

The schema's package-wide ID resolution and tile ownership rules are authoritative. A feature may reference a lane/node/connector in another tile. Never assume all references are local to the currently loaded tile.

## 3. Architecture and ownership

### 3.1 Red Dust owns the runtime world contract

Keep the package schema authoritative and engine-independent. Godot is a consumer.

Separate responsibilities into clear components, with names matching existing project conventions where appropriate:

1. **Package/index layer** — manifest, schema version, tile metadata, global ID indexes, file validation and package paths.
2. **Tile data layer** — lazy loading and unloading of tile feature records and terrain data.
3. **World streaming manager** — player-centred desired tile set, load queue, unload queue, priorities, lifecycle and instrumentation.
4. **Runtime tile builder** — creates render meshes, collision and runtime lookup structures from package records.
5. **World coordinate service** — package EN ↔ Godot world transforms and height queries.
6. **World/game integration** — spawn placement, player/vehicle movement, camera bounds and scene lifecycle.

Avoid a single giant script that reads JSON, builds meshes, owns the player, and schedules streaming.

### 3.2 Keep the separate traffic engine independent

The C++ engine in `darkian-studio/rd-traffic` is being developed independently. It is not available as a stable dependency yet.

- Do not import, clone, vendor, or depend on rd-traffic in this ticket.
- Do not create a second sophisticated car-following/lane-changing simulation in GDScript as a substitute.
- Preserve the lane graph, stable IDs, lane geometry, legal connector relationships and route-ready metadata so the traffic engine can consume them later.
- Define a small, documented Godot-side world/network access interface that a future traffic adapter can use. This interface should expose stable IDs, lane/connector geometry, successors, restrictions, coordinate conversion and agent placement/query operations without leaking package file layout.
- The adapter must not claim to implement OTS/rd-traffic semantics.
- Existing grid-bound traffic and pedestrian scripts must not continue running in the production Harare scene. They may remain as fixtures or be disabled with explicit comments. Do not spawn grid traffic over the geographic map.

This ticket must not block on the engine's current audit or implementation progress.

## 4. Package reader and streaming data access

The current `WorldPackageReader.load_package()` eagerly loads all 25 JSON tiles, all terrain arrays, and all feature records into dictionaries/arrays. That is acceptable for the small developer viewer but is not an acceptable assumed architecture for a scalable streamed world.

Implement a reader/index design that:

- validates the manifest and supported schema version;
- builds or loads a lightweight package-wide index of tile bounds, neighbour IDs, file paths and feature ownership;
- supports loading one tile's records and terrain on demand;
- supports unloading tile payloads without invalidating package-wide identity/ownership metadata;
- resolves global feature IDs across tile boundaries without requiring every tile's full geometry to remain resident;
- avoids loading the same tile more than once;
- handles missing/corrupt files with explicit errors and a safe failure state;
- validates binary terrain byte sizes and mask dimensions before use;
- preserves little-endian float32 decoding and the schema's no-data semantics;
- supports bilinear height queries at tile edges and corners without reading an unloaded tile accidentally;
- provides deterministic tile enumeration and deterministic load/unload behaviour for a given player path and configuration.

Do not silently return elevation 0 for missing/no-data terrain. The current debug reader's `godot_pos()` fallback to 0 is for visualisation convenience only; production geometry must have an explicit no-data policy. For a missing height sample, either reject that geometry, use a documented adjacent valid sample policy where mathematically justified, or use a clearly flagged fallback surface. Do not invent terrain values without provenance.

### 4.1 Tile residency and loading

Implement a configurable streaming policy:

- player position determines the current tile;
- a configurable load radius selects neighbouring tiles;
- a configurable unload margin/hysteresis prevents rapid load/unload oscillation at boundaries;
- current tile and immediate movement-ahead tiles receive priority;
- tile loads are budgeted per frame or performed off-thread where safe;
- scene-tree object creation/destruction occurs on the main thread;
- asynchronous work must not access freed nodes or mutate scene-tree objects off-thread;
- duplicate requests, stale completions and player teleport/respawn are handled safely;
- shutdown cancels or safely drains outstanding work.

Do not invent a final minimum-device or frame-time promise. M2 renderer/device qualification is still open. Instrument the system and make the policy configurable so it can be tuned once representative content exists.

### 4.2 Streaming observability

Add developer-visible diagnostics for:

- current player tile;
- resident tile count and IDs;
- tiles queued/loading/ready/unloading;
- feature counts resident by category;
- time spent reading/parsing/building each tile;
- terrain/mesh/collision creation counts;
- load failures and retries;
- peak resident memory estimate if a defensible estimate can be computed.

Provide a headless diagnostic mode and/or deterministic test harness. Do not rely on visually observing the scene as the only evidence.

## 5. Runtime terrain construction

Build actual terrain meshes from the package heightfield:

- respect tile-local row/column orientation and Godot axis mapping;
- sample the raw source heightfield without silently altering it;
- generate correct normals and triangle winding;
- avoid cracks, gaps or z-fighting at adjacent tile boundaries;
- use deterministic vertex/index ordering;
- build collision suitable for player and vehicle traversal;
- ensure collision is removed when a tile unloads;
- avoid a single enormous mesh/collision object for the full package if that defeats streaming.

The package contains raw terrain only. Do not overwrite or destructively flatten it to fit roads/buildings.

### 5.1 Terrain conformance layer

Roads and building bases will not always sit perfectly on raw 10 m interpolated SRTM terrain. Implement a separate runtime conformance strategy or a clearly versioned derived layer, without mutating the source heightfield:

- road surface geometry must follow sampled terrain sufficiently to avoid obvious floating/embedded sections;
- building bases must use a consistent local base elevation;
- transitions must not introduce visible cliffs or discontinuities;
- preserve the original raw elevation values and provenance;
- document how the conformed surface is derived and what it does not represent (e.g. no survey-grade kerbs, drainage or road crowns).

If a robust conformance solution requires an additive package schema change, document the proposal and compatibility impact first. Do not silently break schema 1.0.0. Prefer runtime-derived data for this ticket unless package-level evidence makes that inappropriate.

## 6. Road geometry and collision

Generate production road surfaces from package road segment geometry and lane graph data.

Requirements:

- use source road centreline geometry and mapped width/provenance;
- build consistent joins at segment endpoints and intersections;
- avoid obvious gaps, overlapping z-fighting ribbons and unbounded spikes at acute bends;
- preserve the authoritative lane graph separately from render mesh topology;
- respect bridges/tunnels/level-separated roads and never connect them merely because their 2D projections cross;
- support one-way and two-way geometry without changing left-hand lane placement;
- road markings are a separate visual layer and must not alter topology;
- create collision surfaces that vehicles and player can traverse;
- ensure collision at junctions and connectors does not create impossible steps or holes;
- handle the known connector/building overlap as a diagnostic: do not silently move source features or fabricate a route. Where the overlap causes a physical collision problem, record and apply a narrowly scoped, reversible runtime treatment with explicit source-ID provenance.

Do not assume that drawing every lane connector as a full road-width ribbon produces correct junction surfacing. Use the segment/connector topology to construct a coherent junction surface or document and test the selected geometry strategy.

### 6.1 Graph access

Expose runtime access to:

- stable segment/lane/node/connector IDs;
- directed lane geometry and direction;
- lane width and mapped speed limit where available;
- predecessor/successor and legal connector relationships;
- one-way, road class, access and level semantics;
- mapped turn restrictions;
- coordinate conversion and terrain-height queries.

The graph must remain authoritative and independent of mesh generation. A render mesh may be merged, split, simplified or streamed; none of those operations may change graph identity or legal movement.

## 7. Building geometry and collision

Convert real building footprints into runtime structures.

- Preserve footprint rings and holes from the package.
- Generate extruded geometry using each building's height and base elevation.
- Correctly triangulate roof polygons, including holes; do not fill courtyards/holes merely because a convenient polygon triangulator only accepts a single ring.
- Generate walls with consistent winding/normals and no missing faces.
- Avoid non-manifold/self-intersecting geometry where the source footprint is valid.
- Generate collision appropriate for static buildings.
- Use deterministic geometry and stable source IDs for debugging.
- Keep height provenance available to diagnostics and future visual styling.
- Buildings with missing/no-data base elevation must follow an explicit documented policy; do not silently set all bases to sea level.
- Keep building mesh/material batching and collision granularity suitable for tile streaming. Avoid one Node3D per wall/triangle.
- Do not add detailed windows, interiors, façades, furniture or authored local architecture in this ticket. That belongs to later visual/content work.

Where an OSM footprint has holes, preserve them in the actual roof geometry and collision. A debug-only outline is not sufficient.

## 8. Replace the production grid world

Update the actual game scene so the player enters the Harare package world.

- The production `world.tscn` must instantiate the new world runtime/streaming manager rather than `city.gd`.
- `city.gd` may remain in the repository as an explicitly labelled test fixture, but must not be used by the production scene.
- Remove or disable all old grid-dependent props, parked-car, pedestrian and traffic spawners from the production scene until they have a valid geographic implementation. Do not leave scripts using the old 46 m/7×7 coordinate assumptions active over Harare.
- Keep the existing player, enterable vehicle, HUD, camera, input and touch contracts working where possible. Refactor only the integration points required to place and traverse the new world.
- Spawn the player at a documented valid location in the slice, on terrain, not inside a building or road collision.
- Spawn the initial enterable vehicle at a safe location with valid road access and correct Zimbabwean left-hand lane placement.
- Keep camera follow/collision behaviour stable in the denser real world; avoid arbitrary camera clipping through buildings.
- Respawn must return the player to a valid world spawn, not old grid coordinates.
- Vehicle exit placement must test candidate positions for terrain support and collision overlap. Do not assume a fixed offset is safe in the denser building/road geometry.
- Ensure no old grid boundary walls or artificial world bounds obstruct traversal.

The new scene must visibly read as the actual Harare geographic slice, not as a grid with a geographic debug overlay.

## 9. Runtime visuals and quality tiers

The world should be legible and coherent at all existing quality presets.

- Keep a consistent authored visual language across Low/Medium/High; Low must not become a flat untextured diagnostic scene.
- Quality tiers may change mesh detail, shadow distance, vegetation/prop density, draw distance, texture resolution and optional effects, but must not change authoritative road topology, building footprints, terrain coordinates or collision correctness.
- Use mesh/material batching and MultiMesh where it materially reduces scene overhead.
- Avoid creating thousands of heavyweight individual nodes when a small number of mesh surfaces or instance batches can represent a tile.
- Do not add arbitrary vegetation or street furniture that obscures source geometry or makes the slice unrecognisable.
- Do not spend this ticket on a final Harare architectural art pass; use clean, readable placeholder materials and geometry.
- Existing M2 renderer choice remains open. Do not hard-code the project to Terrain3D or a single final renderer.

## 10. Automated tests and acceptance evidence

Add real tests for the new runtime components. Keep GUT dev-only and preserve existing test behaviour.

At minimum test:

### Reader/index
- manifest and schema version validation;
- tile index construction;
- lazy tile load/unload;
- duplicate load request idempotence;
- corrupt/missing tile and terrain handling;
- package-wide ID resolution across tile boundaries;
- terrain coordinate orientation and known-point height query;
- no-data handling;
- deterministic tile selection and load order.

### Streaming lifecycle
- desired resident set for representative player positions;
- hysteresis at tile boundaries;
- load/unload queue behaviour;
- stale async completion after unload/teleport;
- no duplicate runtime tile instances;
- cleanup of collision/mesh resources after unload.

### Geometry
- terrain adjacent-edge agreement and correct triangle winding;
- road widths and lane alignment against source geometry;
- junction connector continuity and bridge/tunnel separation;
- building footprint closure, hole preservation, roof triangulation, wall normals and collision bounds;
- stable deterministic mesh output/feature counts where practical.

### Gameplay integration
- player spawn is supported by terrain and does not overlap static geometry;
- vehicle spawn lies on a valid drivable lane and respects left-hand placement;
- walk across at least one real tile boundary;
- drive across at least one real tile boundary;
- no old grid scripts/spawners active in the production scene;
- vehicle exit and respawn select collision-free supported positions;
- existing input, vehicle contract, quality and capture regression tests still pass.

Create reproducible headless scenarios, for example:

- `--world-runtime-check` — load package/index and validate runtime construction.
- `--world-stream-check` — deterministic multi-tile traversal and residency assertions.
- `--world-drive-check` — scripted enter/drive path crossing a tile boundary.
- `--world-shot=...` — capture production-world viewpoints, not only the developer viewer.

Use actual assertions and non-zero exit codes on failure. Do not make tests pass by disabling collision or skipping difficult geometry.

### Visual evidence

Commit a small, useful set of production-world screenshots:
- oblique overview showing real terrain, roads and buildings;
- street-level player view;
- vehicle on a real road;
- view near a tile boundary demonstrating continuity;
- at least one non-trivial junction and one building footprint with a hole if present in the slice.

Screenshots must be from the actual production world scene/runtime, not a manually composed image or the Ticket 006 debug viewer.

## 11. Performance and device policy

Do not make the M2 renderer/device qualification a hidden blocker to implementing the world. Do not claim that a target frame rate or minimum phone has been qualified by CI software rendering.

- Instrument load times, resident tile counts, mesh/collision counts, memory estimates and frame-time samples.
- Keep tile size and load radius configurable.
- Avoid unbounded work in one frame; use bounded queues and deterministic work scheduling.
- Benchmark the real Harare scene on CI as a smoke test only, clearly labelled with renderer/backend.
- The owner has reported smooth basic operation on a physical 6 GB Android phone, but that does not qualify this 5 km geographic world or a populated scene.
- Proper renderer, minimum-device, thermal and sustained-performance decisions remain M2/M7 gates and can be completed once representative content exists.

## 12. Known M3 data limitations to preserve

Do not silently "fix" these by fabricating or rewriting the source package:

1. **Building heights:** preserve source/levels/typology provenance. Estimated heights are placeholders for massing, not survey data.
2. **Terrain resolution:** 10 m output spacing is bilinear interpolation from approximately 30 m source data.
3. **Pedestrian infrastructure:** only mapped features exist in v1. Do not invent a complete sidewalk/crossing network. If the player needs walkable areas, define a separate explicit runtime navigation/conformance policy and mark inferred geometry as inferred.
4. **Unresolved via-way restriction:** do not convert the unresolved relation into a guessed legal connector.
5. **Connector/building overlap:** retain source geometry and expose the warning; any runtime workaround must be traceable and narrowly scoped.
6. **Terrain conformance:** raw terrain must remain immutable. Derived road/building conformance must be separate and documented.
7. **Clip boundary:** the package covers one slice, not all Harare. Reaching the package edge must be handled as a world boundary/streaming limit, not an infinite world claim.

## 13. Non-goals

- Full traffic AI, IDM/LMRS, gap acceptance, junction negotiation or traffic simulation. The separate C++ engine is intended to own this.
- Godot GDExtension/C ABI integration with rd-traffic.
- Full pedestrian AI, crowd simulation or a complete inferred sidewalk network.
- Mission/objective systems, persistence or release packaging.
- Final vehicle roster, detailed car models or local architectural art direction.
- All of Harare or Zimbabwe.
- Terrain3D adoption or a renderer/minimum-device decision.
- Destructive terrain flattening or changing the Ticket 006 source package without schema/version discipline.
- Final performance qualification on the owner's minimum device.

## 14. Required deliverables

1. Production runtime world manager and tile streaming implementation.
2. Refactored/lazy package reader and package-wide ID/index access.
3. Terrain mesh and collision generation.
4. Road and junction surface mesh/collision generation.
5. Building extrusion, roof triangulation with hole preservation, and collision generation.
6. Stable graph/network access interface for future simulation consumers.
7. Production `world.tscn` migrated off the procedural grid.
8. Safe spawn, respawn, vehicle exit and camera integration.
9. Headless runtime/streaming/drive assertion scenarios.
10. GUT tests for reader, streaming, geometry and gameplay integration.
11. Production-world screenshots and runtime validation report.
12. Updated `ROADMAP.md` and relevant architecture/schema documentation.
13. Clear list of known issues, measurements and next dependencies.

Suggested documentation:
- `docs/world-runtime/ARCHITECTURE.md`
- `docs/world-runtime/STREAMING.md`
- `docs/world-runtime/VALIDATION_REPORT.md`

## 15. Roadmap update requirements

Update `ROADMAP.md` so M4 status reflects only what has been verified. Split M4 into explicit sub-gates if needed:

- M4a: package reader/index and streamed tile lifecycle.
- M4b: terrain, road, junction and building runtime geometry/collision.
- M4c: production scene migration, spawn/traversal and regression validation.
- M4d: future graph-agent integration after the independent traffic engine exposes a stable consumer contract.

Do not mark traffic-agent integration, pedestrian simulation or M2 platform qualification complete as a side effect of completing the static world runtime.

The roadmap must state the exact remaining dependency for M4d: the C++ engine's audited public interface, package-to-engine network adapter, and validated left-hand traffic integration. Do not guess when that engine will be ready.

## 16. Checkpoint strategy

Use the workflow's existing local checkpoint and periodic publication mechanism. Create coherent commits at substantial milestones, for example:

1. Reader/index and streaming lifecycle with tests.
2. Terrain and road runtime geometry/collision.
3. Building geometry/collision and graph access contract.
4. Production scene migration and traversal checks.
5. Visual evidence, final validation and roadmap update.

Do not push directly if the workflow owns publication. Do not commit temporary workflow-generated files such as `opencode.jsonc`. If the run ends early, leave a buildable, internally coherent state and update the roadmap with completed evidence and explicit pending work. Do not mark the whole ticket complete when only the reader or debug geometry exists.

## 17. Final report

Report:

- exact repository commit and Godot version tested;
- package schema and source snapshot IDs used;
- reader/index/streaming architecture and lifecycle rules;
- resident tile policy and observed load/build measurements;
- terrain/road/junction/building geometry and collision implementation details;
- hole-triangulation method and test evidence;
- graph-access contract and cross-tile ID resolution;
- production scene migration details and old grid systems disabled;
- spawn, drive, walk, respawn and tile-boundary results;
- all headless/GUT test counts and exact commands;
- CI run/job IDs and screenshots;
- renderer/backend used for CI measurements and all unqualified platform limits;
- unresolved data/geometry/performance issues;
- exact M4 sub-gates completed and the next recommended milestone.

**Completion standard:** Ticket 007 is complete only when the actual production game scene runs on the real Harare package, the player can walk and drive continuously across tile boundaries, streamed terrain/roads/buildings have valid collision, the old grid is no longer active, and automated evidence proves the behaviour. A working reader or attractive debug screenshot alone is not completion.
