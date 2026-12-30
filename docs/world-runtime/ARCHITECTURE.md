# Harare runtime world — architecture (Ticket 007, M4a–M4c)

The Ticket 006 package (`world_data/harare_slice_v1`, schema 1.0.0) is the
authoritative, engine-independent data. Godot is a consumer. This document
describes the runtime that turns it into the playable production world in
`scenes/world.tscn`. Streaming policy/tuning detail lives in
[`STREAMING.md`](STREAMING.md); measured evidence in
[`VALIDATION_REPORT.md`](VALIDATION_REPORT.md).

## Components (one responsibility each)

| Component | File | Responsibility |
|---|---|---|
| Package reader / index | `scripts/world_package_reader.gd` (`WorldPackageReader`) | The **only** Godot-side parser of package files. Manifest/schema validation, package-wide ID→tile ownership index + lightweight summaries, lazy per-tile payload load/unload, terrain decode + bilinear heights, EN↔Godot conversion. |
| Network access facade | `scripts/world_network_access.gd` (`WorldNetworkAccess`) | Documented read/query contract for future simulation consumers (see below). No traffic semantics. |
| Tile builder | `scripts/world_tile_builder.gd` (`WorldTileBuilder`) | Pure geometry (`build_geometry`: triangle soups in tile-local coords) + node construction (`build_tile_node`: 4 mesh instances + ≤3 static bodies per tile, shared materials). |
| Streamer | `scripts/world_streamer.gd` (`WorldStreamer`) | Player-centred desired set, priority queue, per-tick budget, hysteresis unload, stale-token guards, diagnostics. |
| Runtime integration | `scripts/world_runtime.gd` (`HarareWorldRuntime`) | Boot sequence, deterministic spawn search, player/car/heli placement, package-edge boundary, safe-exit/respawn services, `validate_runtime()`. |
| Game integration | `scripts/game.gd`, `scripts/follow_camera.gd` | Exit placement via runtime candidates; on-foot respawn via runtime; camera building-occlusion clamp. |

The developer viewer (`scripts/world_data_viewer.gd`) is unchanged in role:
it still consumes the reader's back-compatible eager `load_package()` and is
excluded from release exports. It is **not** production runtime code.

## Reader / index design

`load_index(dir)` (new, Ticket 007):

1. Reads and validates `manifest.json`: schema major must be `1.x`
   (1.0.0 shipped), tile list non-empty.
2. Builds `tile_index` (tx/ty, bounds, neighbours) in manifest order.
3. Scans each tile JSON **once**, retaining only: `feature_owner`
   (feature ID → owning tile, for every node/segment/lane/connector/
   building/pedestrian ID), and lightweight summaries — lane endpoints in
   travel order + length, segment class/width/oneway/level, node position/
   level/kind, building centroid/bounds/height + provenance + hole count,
   connector→from/to-lane links. Full records and terrain arrays are
   discarded after the scan.

`load_tile(tid)` loads one tile's JSON + `.f32bin`/`.nodata.u8bin`,
validating `samples_x × samples_y` against actual binary sizes before use
(float32-LE decoded via `decode_s32` bit patterns → IEEE-754, endianness
safe). Loading a resident tile is an idempotent, counted no-op.
`unload_tile(tid)` removes exactly that tile's records from the resident
dictionaries and arrays; the index (identity/ownership) survives, so
`get_lane_rec`/`get_segment_rec`/… and `WorldNetworkAccess` resolve IDs
**package-wide across tile boundaries**, loading the owning tile on demand
(`ensure_feature_loaded`). References are never assumed tile-local
(SCHEMA §3).

`load_package(dir)` keeps Ticket 006 eager semantics (index + all tiles) for
the viewer and `tests/test_world_package.gd`.

### Height queries and the no-data policy

`height_at_local(x, y)` implements SCHEMA §6 bilinear semantics and returns
`NAN` for: no-data corners, outside the package, or **owning tile not
resident**. It never invents 0. `ensure_height_at_local` loads the owning
tile first (used by placement queries). The exact package-max edge
(x=5000 / y=5000) resolves to the last tile's 101st sample.
`godot_pos()` retains its Ticket 006 visualisation fallback (0 on NAN) for
the dev viewer only; production code uses strict paths. Per-geometry
policy is documented on `WorldTileBuilder`: terrain quads touching no-data
are skipped (counted); road corners fall back centreline → previous valid
corner, else the quad is skipped (counted); a building whose
`base_elevation_m` is null uses the minimum finite footprint height, else
it is skipped (counted). The shipped slice has 0 no-data samples, so these
paths are exercised only by unit tests/fixtures, not by the package.

## Coordinate service

Package-local EN metres `(x east, y north)` ↔ Godot
`(X = x, Y = elevation, Z = −y)`. Tile node origin = Godot tile origin
`(tx·1000, 0, −ty·1000)`; tile-local vertex for EN `(x, y)`:
`(x − tx·1000, h, −(y − ty·1000))`. Helpers: `tile_id_at_local/godot`,
`godot_pos_strict`, `WorldNetworkAccess.en_to_godot/godot_to_en/
height_at_godot/tile_at_godot`.

## Runtime geometry (per tile, streamed)

All geometry is built per tile (never one package-sized mesh), in
tile-local coordinates, from the owning tile's payload records only —
a segment whose centreline crosses into a neighbour is drawn whole by its
owning tile, so boundary continuity does not depend on neighbour residency
(its heights fall back per the policy above if a neighbour is absent).

- **Terrain mesh**: full 101×101 raw heightfield, 10 m spacing, upward
  winding verified in tests, vertex colours by elevation
  (grass→dry-earth ramp over the package elevation range). Source values
  are sampled unaltered.
- **Terrain collision**: `HeightMapShape3D` fed the raw row-major values
  (orientation probe-verified: row 0 at −Z/north, col 0 at −X/west),
  node-scaled ×10 in XZ with absolute heights. Tiles containing no-data
  samples fall back to a concave trimesh of the non-skipped quads.
- **Roads**: ribbons along segment centrelines at mapped widths, miter
  clamped to ≤2.2×half-width at bends (no unbounded spikes), corners
  terrain-conformed per-vertex (+0.15 m visual). Centrelines are densified
  to ≤10 m stations before meshing: source spans can run ~200 m between
  points, and a single quad between distant corners would be buried where
  terrain bulges between them (found via the boundary screenshot).
  **Junction fans** (not per-connector ribbons): at each (node, level)
  with ≥3 incident segments of this tile, a fan through the incident
  segments' edge points fills the junction box. Level-keyed grouping
  means a bridge (level ≠ 0) never gets a ground fan — 2D crossings at
  different levels stay separate, matching SCHEMA §4.
- **Road collision**: concave trimesh of the same ribbons/fans at
  +0.07 m conformance lift (traversable, no visible step; terrain
  heightmap underneath is the fallback surface).
- **Buildings**: outer ring + every hole ring extruded as walls
  (foundation embedded 0.35 m below base), roofs triangulated with holes
  preserved (below). One concave trimesh collision per tile (walls+roofs).
  Colour encodes height provenance (`source_height` → warm brick,
  `levels_estimate` → tan, `typology_estimate` → grey) with deterministic
  per-ID variation. Estimated heights (4,508 of 4,548) remain estimates;
  provenance is never upgraded by the runtime.

### Roof triangulation with holes

`WorldTileBuilder.triangulate_polygon_with_holes(outer, holes)`:

1. **Bridged earcut (primary)**: for each hole (rightmost vertex first),
   pick the nearest ring vertex joined by a *validated* bridge segment —
   midpoint inside the outer ring and outside every hole, segment properly
   crossing no ring edge (`Geometry2D.segment_intersects_segment` checks)
   — splice the hole loop into the ring at that vertex, repeat, then
   `Geometry2D.triangulate_polygon`.
2. **Delaunay fallback**: `triangulate_delaunay` over all ring points,
   keeping only triangles whose centroid is inside the outer ring and
   outside every hole. Holes are preserved either way — never filled by
   using a single-ring triangulator on the outer ring alone.

Evidence: synthetic square-with-square-hole area test (96 = 100 − 4,
no centroid inside the hole) and the real courtyard building
`bld:rel:6105039` (t2_2) in `tests/test_world_geometry.gd`; fallback use is
counted per tile in builder diagnostics.

## Graph access contract (for a future traffic adapter)

`WorldNetworkAccess` (RefCounted facade over the reader) is the small,
stable Godot-side interface a future adapter for the **independent** C++
Red Dust Traffic Engine (`darkian-studio/rd-traffic`) would consume:

- Records by stable ID: `get_node/get_segment/get_lane/get_connector/
  get_building` (cross-tile resolving, load-on-demand), `feature_tile`.
- Directed graph: `lane_successors/predecessors`,
  `legal_connectors_from_lane/to_lane` (connector IDs; records via
  `get_connector`, endpoints via `connector_with_lanes`), `segment_lanes`,
  `turn_restrictions()` (manifest records).
- Geometry/placement: `lane_geometry_travel_order(lane_id)`,
  `place_on_lane(lane_id, t, lift)` → Godot `Transform3D` on the lane
  centreline heading along travel (placement only).
- Coordinates/heights: `en_to_godot`, `godot_to_en`, `height_at_en/godot`,
  `tile_at_godot`.

Explicit non-goals: this facade implements **no** car-following,
lane-changing, gap acceptance, junction negotiation or OTS/rd-traffic
semantics, and no GDExtension/C-ABI binding exists. The render mesh may be
merged/split/streamed freely; graph identity and legal movement above are
independent of mesh topology (SCHEMA §9). M4d (the adapter) stays gated on
the engine's audited public contract — see ROADMAP.

## Production scene migration

`scenes/world.tscn` no longer contains `city.gd`, grid traffic, pedestrians,
props or parked cars. Those scripts remain in-repo as **labelled test
fixtures** (header notes) and are not instantiated by the production scene;
a `validate_runtime()` check asserts their nodes' absence. The new
`HarareWorld` node (runtime + `WorldStreamer` child) sits before
Car/Player in tree order, and the runtime additionally pins the car's
`_spawn_transform` explicitly so respawn can never return to placeholder
transforms regardless of sibling `_ready` order.

### Spawn selection (deterministic, no grid coordinates)

`HarareWorldRuntime._find_spawn()` searches the package-wide lane index:

- candidates: northbound (travel toward +EN north) lanes on
  trunk/primary/secondary/tertiary/residential roads, length ≥ 70 m,
  crossing a horizontal tile boundary (y = 1000…4000), sorted by
  heading-straightness, then length, then lane ID;
- reject: polyline deviating > 3 m from its axis, local heading at the
  spawn arc position ≥ ~1.7° off north (the drive harness holds only
  throttle), vehicle point without terrain;
- vehicle spawns on the lane ~35 m before the boundary crossing
  (clamped to the lane start), heading along lane travel — **left-hand
  placement is structural**: the lane geometry itself is the left-offset
  lane from the package, so the car starts in the correct Zimbabwean lane;
- player spawns at the first roadside offset (±5/8/11 m) passing: finite
  terrain, outside every building footprint (bounds-prefiltered exact
  ring tests), and a clear 55 m northward walk corridor;
- the vehicle corridor (280 m along launch heading) and a helicopter pad
  (clear disc, finite terrain) are checked the same way.

Current choice (verified in `VALIDATION_REPORT.md`): lane
`s345302563_n281619039_n282833190/F0` (secondary, t3_0→t3_1 boundary).
The search prints every rejection reason at boot (`spawn cand ...`).

### Exit, respawn, camera, boundary

- **Vehicle exit** (`game.gd` → `HarareWorldRuntime.find_safe_exit_position`):
  ten side/front/back candidates; each needs finite terrain, outside all
  building footprints, and a downward ground ray hit. The legacy fixed
  offset is only the no-runtime fallback.
- **Respawn**: R on foot → runtime teleports the player to the Harare
  spawn and reloads its neighbourhood; R in the car → `car.gd` respawn to
  the pinned Harare lane transform.
- **Camera**: desired orbit position is ray-clamped in front of any
  building/terrain between focus and camera (followed body excluded), so
  the dense city does not swallow the camera whole.
- **Package edge**: invisible static walls just *outside* the 5×5 km
  extent (plus streamer load clamping) — the slice edge is a boundary,
  not an infinite world; no traversable ground is removed and no old grid
  walls remain.

## Conformance layer (runtime-derived, documented)

Raw SRTM heightfield is immutable (SCHEMA §6). Runtime conformance is
derived per tile at build time and never written back:

- roads: corner heights bilinear at each ribbon corner, +0.15 m visual /
  +0.07 m collision lift;
- junction fans: +0.17 m visual / +0.07 m collision at node/edge heights;
- buildings: package `base_elevation_m` (or documented fallback), walls
  embedded 0.35 m.

This makes road/building surfaces sit cleanly on 10 m interpolated SRTM
terrain. It does **not** represent kerbs, crowns, drainage, pads or any
survey-grade surface, and it invents no sidewalks/crossings (only the 15
mapped pedestrian features exist in the package; they are not meshed as
walkable infrastructure in v1). No schema change was needed.

## Known data limitations preserved

1. Heights: 4 `source_height`, 36 `levels_estimate`, 4,508
   `typology_estimate` — provenance kept per building, colours encode it.
2. Terrain: 10 m output spacing bilinearly resampled from ~1″ SRTM —
   output spacing, not source accuracy.
3. Pedestrian infrastructure: mapped features only; no inferred network.
4. The unresolved via-way turn restriction stays unresolved (no guessed
   connector is created by the runtime).
5. One connector/building-footprint overlap in source data: geometry is
   left untouched; the runtime neither moves features nor fabricates a
   route (the overlap is a data warning carried from Ticket 006).
6. Raw terrain immutable; conformance is the separate derived layer above.
7. Slice boundary handled as boundary collision (§ above).

## What this is not

No traffic AI, pedestrian simulation, missions, persistence, final vehicle
roster, architectural art pass, Terrain3D/renderer decision, or
minimum-device claim. Those are M4d/M5/M6/M7/M2 gates. See ROADMAP.
