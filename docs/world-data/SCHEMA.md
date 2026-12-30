# Red Dust world-tile package schema — v1.0.0

Owner: Red Dust (Ticket 006). This schema is engine-independent: no Godot
types, no EPSG codes at runtime beyond the provenance block, no
Terrain3D region formats. Godot and any other runtime (including the
in-development C++ traffic engine) consume it through the reader
contract in §9.

## 1. Package layout

```
world_data/harare_slice_v1/
  manifest.json                  # schema/package/source/counts/file hashes
  validation_report.json         # machine-readable validator output (pinned in CLI: docs/world-data/VALIDATION_REPORT.md summarises it)
  tiles/t{tx}_{ty}.json         # per-tile graph/building/pedestrian features
  terrain/t{tx}_{ty}.heightfield.f32bin   # float32 LE, row-major (see §6)
  terrain/t{tx}_{ty}.nodata.u8bin         # uint8, 1 = no-data (see §6)
  debug/*.geojson                # roads/lanes/connectors/buildings in WGS84 for GIS overlay
```
Generated files are never hand-edited; rebuild with
`tools/world_pipeline/build_harare.sh`.

## 2. Coordinate frames (no hidden conversions)

| Frame | Definition |
|---|---|
| Source | EPSG:4326, **axis order longitude/latitude** (`always_xy=True` in PROJ calls). OSM stores lon/lat. Degrees are never mixed with metres. |
| Projected | EPSG:32736 WGS 84 / UTM zone 36S, axis 1 = Easting (m), axis 2 = Northing (m). Harare (lon ≈ 31.0–31.1) sits near the zone's 33°E central meridian side... zone 36 spans 30°E–36°E, so Harare is inside it. |
| Package local (EN) | `x = Easting − E0`, `y = Northing − N0`, metres. `(E0,N0)` is the projected SW corner of the slice bbox, recorded in the manifest with its source lon/lat. x east, y north, right-handed map plane (CCW positive). |
| Godot world | `GodotX = x`, `GodotY = elevation_m`, `GodotZ = −y` (so +Z is south, −Z is north, matching Godot convention). Tile-local origin in Godot = tile's EN origin mapped the same way. |
| Tiles | 1000 m squares in EN local frame: tile `t{tx}_{ty}` covers `[tx*1000,(tx+1)*1000) × [ty*1000,(ty+1)*1000)`. The last row/column is padded to a full tile (package bounds in manifest may extend <1000 m past the geographic bbox east/north) so every terrain grid is exactly 101×101. Neighbours: `east/west/north/south` tile ids or null. |

Precision: JSON coordinates are rounded to 0.001 m (1 mm). Rebuilds from
the same pinned source + pipeline version are byte-identical
(verified by SHA-256 comparison in CI/build script). No timestamps are
embedded in generated files; acquisition metadata is pinned in
`tools/world_pipeline/config.json` and copied into the manifest.

Known-point check (pinned in tests): lon/lat (31.033, −17.825) →
EPSG:32736 (291530.290, 8028079.896) ±0.01 m, inverse round-trip <1e-9°.

## 3. Stable IDs

IDs are pure functions of source IDs + geometry, sorted construction
(nothing depends on dict/hash iteration order):

- Graph node: `n{osm_node_id}` (+ `_l{level}` when level≠0, level `-1` →
  `m1`), or `b{12 hex}` = first 12 hex of SHA-256 of
  `"{way_id}|{x_mm}|{y_mm}|{level}"` for synthetic boundary nodes.
- Segment: `s{osm_way_id}_{start_node_id}_{end_node_id}` (canonical
  direction = start→end as stored).
- Lane: `{segment_id}/F{index}` (travel = canonical) or `/R{index}`
  (travel = reverse). Index 0 = leftmost lane in the direction of travel.
- Connector: `c{seq:06d}` assigned in canonical sorted order
  (node, from-lane, to-lane).
- Building: `bld:{way|rel}:{source_id}` (+ `#p{part}` when clipping
  splits a footprint).
- Tile: `t{tx}_{ty}`.

Cross-tile rule: graph nodes, segments and lanes are global objects
listed in exactly one tile (segment tile = tile of its midpoint point;
node tile = its own coords; connector tile = its junction node).
References cross tile boundaries freely by global ID — adjacent tiles
share boundary topology because a boundary OSM node is a single global
graph node, never duplicated per tile. Consumers must resolve IDs
package-wide, not tile-locally.

## 4. Road graph semantics (left-hand traffic is structural)

Zimbabwe drives on the **left**. For every segment the builder emits
direction-specific lanes; handedness is encoded in geometry + offsets,
never a runtime toggle.

- Segment: canonical centreline (`geometry_local`, EN metres, start→end
  graph node), `source_way_ids`, `road_class` (Red Dust normalised),
  `oneway` ∈ `none|forward|reverse` (**forward/reverse relative to the
  canonical direction**, which follows OSM way order unless GIS clipping
  reversed the part — the sign is recorded), `travel_sign` redundancy for
  one-way segments, `width_m` + `width_provenance`, `speed_limit_kmh`
  (only when `maxspeed` is mapped; otherwise null — never invented),
  `access`, `level` (bridge/tunnel/layer key), `surface` if mapped.
- Lane: `direction` = `forward` (travel along canonical) or `reverse`;
  `offset_m` = signed distance from segment centreline along the
  segment's **left normal** (CCW perpendicular of canonical direction,
  EN plane). **Left-hand invariant:** forward lanes have `offset_m > 0`
  (left side of a forward traveller); reverse lanes have `offset_m < 0`
  (left side of a reverse traveller; odd total lane counts produce one
  flagged `centre_lane` at offset 0 — the single documented exception).
  One-way segments centre their
  lanes on the carriageway (offsets symmetric about 0; index 0 is
  leftmost for the traveller). `lane_index` 0 = leftmost in travel
  direction. `width_m`, `geometry_local` (offset centreline),
  `start_node`/`end_node` in **travel** direction,
  `left_lane_id`/`right_lane_id` (same-direction neighbours; null at
  carriageway edges — the neighbour across the centre is the oncoming
  lane of the opposite direction, intentionally not linked),
  `predecessors`/`successors` = lane IDs reachable via junction
  connectors at the start/end node (reciprocal by construction).
- Width/lane-count rules (provenance recorded per segment):
  `source` (width+lanes tags) > `source_width` (lanes derived
  `round(width/3.4)`, min 1; two-way forced ≥2) >
  `source_lanes` (width = lanes×3.4 m) > `class_default`
  (table in config.json). Odd lane counts on two-way roads: extra lane
  assigned to the canonical (forward) direction, flagged
  `ambiguous_lanes` in segment provenance.
- Junctions form **only** where segments share an OSM node **and** the
  same level key. 2D crossings at different levels (bridge over road,
  tunnel) never create a junction — the graph node is split by level.
  Ambiguous topology (missing nodes after clipping, via-way turn
  restrictions, disconnected parts) is counted and reported, never
  silently connected.
- Connectors: explicit sampled cubic-Bézier centrelines between an
  incoming lane end and an outgoing lane start at a junction node.
  U-turns (same segment both sides) are never emitted. Mapped OSM turn
  restrictions (via-node relations) forbid/allow pairs and are recorded
  in `turn_restrictions`. Roundabout junctions: entry→exit direct
  connectors are forbidden (traffic must circulate); circulation follows
  the mapped one-way direction of the ring — for left-hand traffic that
  is clockwise in the EN plane; a counter-clockwise mapped ring is
  flagged `roundabout_counterclockwise_source` by the validator (source
  preserved, anomaly reported).
- Pedestrian layer (`pedestrian` per tile): mapped sidewalk tags on
  roads → offset centrelines (`provenance=mapped_sidewalk_tag`); mapped
  `highway=sidewalk` ways and crossing ways/nodes → source geometry
  (`mapped_way`/`mapped_node`). **No inferred crossings are generated in
  v1** (a safe crossing needs junction geometry that v1 does not claim);
  inferred sidewalks are likewise not generated — only documented rules
  could add them (road class ≥ residential, width ≥ 6 m, never on
  controlled-access classes) and that is deferred until junction
  geometry exists. Everything inferred, when added, must carry
  `provenance=inferred_*` distinct from mapped.

Excluded from the drivable graph: footway/path/cycleway/track/
construction classes, and segments with `access=no` or
`motor_vehicle=no` (counted in the validation report as
`excluded_*`). Sidewalk/path ways may still appear in the pedestrian
layer.

## 5. Buildings

- Footprints: source polygons (OSM way, or multipolygon relation outer/
  inner assembly), validated with Shapely; invalid polygons repaired by
  the single deterministic rule `buffer(0)` and flagged
  `repaired_buffer0`; still-invalid polygons are dropped and counted.
  Clipped to the geographic slice rect; holes preserved; outer ring
  oriented CCW in EN (interiors CW, per shapely `orient`).
- Fields: `footprint_local`, `holes_local`, `area_m2`, `centroid_local`,
  `base_elevation_m` (terrain sample at centroid; null if no-data),
  `height_m`, `height_provenance`, `height_confidence`,
  `building_class` (source `building` value), `levels_source`,
  `source_ids`, `source_tags` (subset), `clipped` flag.
- Height rules (never one arbitrary height for all):
  `source_height` (mapped `height`, confidence high) →
  `levels_estimate` (`building:levels × 3.0 m`, confidence medium) →
  `typology_estimate` (per-class fallback table in config.json,
  confidence low). Every estimate names its method.
- No interiors, façades or styles are invented in v1.

## 6. Terrain heightfield

Per tile: `101×101` samples, spacing **10 m**, float32 little-endian,
row-major **north→south** (row 0 = tile north edge), columns west→east.
Sample (row r, col c) sits at local EN
`(tx*1000 + c*10, ty*1000 + (100−r)*10)`. Units: metres (SRTM-distributed
vertical datum, see PROVENANCE.md). Resampling from the 1-arc-second
source grid: bilinear; if any bilinear corner is source no-data the
sample is no-data. No-data = value `NaN` in the `.f32bin` **and** mask
byte `1` in `.nodata.u8bin` (mask is authoritative). This raw layer is
the only terrain surface in v1: **no road/building pad flattening is
applied** (a future conformance surface must be a separate derived
layer with its own documented algorithm — never an overwrite).

Height query contract (implemented identically by the Python builder,
the validator tests and the Godot reader): bilinear interpolation
between the four surrounding samples of the owning tile; outside the
package → no-data; any no-data corner → no-data (no silent neighbour
substitution).

## 7. Provenance flags vocabulary

`source` (mapped in OSM, e.g. width tag) · `class_default` ·
`inferred_roundabout_direction` · `mapped_sidewalk_tag` · `mapped_way` ·
`mapped_node` · building heights: `source_height` /
`levels_estimate` / `typology_estimate`. Confidence (buildings):
`high|medium|low`.

## 8. Package manifest

`manifest.json` declares: schema + pipeline version, slice identity,
WGS84 bbox, projected bounds, local origin (lon/lat + UTM E/N),
Godot axis mapping (§2), tile size + tile list with bounds/neighbours,
layer list (name, encoding, file, SHA-256), source snapshots
(URL, acquired-at, bytes, SHA-256, licence, attribution for OSM and
elevation), feature counts, and the validation summary. The pipeline
version string is the embedded version (not a git SHA) so rebuilds stay
byte-identical; the exact repository commit that produced a committed
package is recorded in `docs/world-data/VALIDATION_REPORT.md` (a git
SHA cannot be embedded in a file committed by that same commit).

## 9. Consumer contract (Godot today, traffic engine later)

A consumer needs package-wide ID resolution (§3) and then:
nodes (coords, level, elevation, junction kind), segments (centreline,
width, class, oneway, speed/access), lanes (geometry, width, travel
direction, start/end node, left/right neighbours), connectors
(geometry + from/to lanes = legal movements), turn restrictions,
buildings (footprint + height + provenance), terrain (`height_at(x,y)`
per §6). All numbers are JSON primitives / IEEE float32-LE terrain —
no engine types. The Godot reader is `scripts/world_package_reader.gd`;
this schema, not any one implementation, is authoritative.

## 10. Compatibility policy

Schema is semver-major.minor.patch in `manifest.schema_version`
(`1.0.0` here). Patch: documentation/corrigenda, no layout change.
Minor: additive fields/files only; readers must ignore unknown fields.
Major: breaking layout/semantics change; old packages must still
validate under their declared version (validator checks the declared
version and fails loudly on unknown majors). Field additions must be
announced in this file. Feature IDs (§3) are stable across rebuilds
from the same pinned source + pipeline version; they may change when
the source snapshot or schema major changes — consumers must not
hard-code IDs across snapshots.
