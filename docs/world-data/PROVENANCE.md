# Red Dust — Geographic source provenance (Ticket 006, M3)

Gate rule (ROADMAP M3 / Ticket 006 §4.3): **no geographic source or derived
data is committed before its licence/terms are inspected and recorded here.**
This file was written and source-gated before the clipped snapshot and tile
package were generated. Tool versions used to produce the package are in
§5 and `tools/world_pipeline/requirements.txt`.

## 1. OpenStreetMap — Zimbabwe extract (Geofabrik)

| Field | Value |
|---|---|
| Provider | Geofabrik GmbH download server, distributing OpenStreetMap data |
| Immutable snapshot URL | `https://download.geofabrik.de/africa/zimbabwe/zimbabwe-261229.osm.pbf` (the dated file that `zimbabwe-latest.osm.pbf` currently redirects to; the dated URL is the pinned reference — `latest` is never fetched silently) |
| Latest URL (reference only) | `https://download.geofabrik.de/africa/zimbabwe-latest.osm.pbf` |
| Acquired (UTC) | 2026-12-30T06:38:47Z |
| Size | 182,808,573 bytes |
| SHA-256 | `85f636ce9e6752fd693a087fcb1a1fafe9b7ffa9a66603e01a5eac31d2d35788` |
| Licence (inspected) | Open Database License (ODbL) 1.0 — Geofabrik extract page states "License: ODbL 1.0" linking opendatacommons.org/licenses/odbl/; licence text inspected at opendatacommons.org/licenses/odbl/1-0/ during this ticket |
| Required attribution | **© OpenStreetMap contributors, available under the Open Database License.** Must appear in repository documentation (this file, CREDITS.md) and in shipped credits (M8). ODbL share-alike applies to derivative *databases*; this package records source IDs/provenance and the ODbL notice in its manifest so downstream distribution can comply. (Legal advice is not claimed; the notice and attribution strings are carried in the package manifest.) |
| Transformations | Clipped to the slice bbox expanded by a buffer (deterministic clip, `tools/world_pipeline/clip_source.py`, output committed as `tools/world_pipeline/snapshots/clipped_harare.json.gz` with SHA-256 pinned in `config.json`), projected EPSG:4326 → EPSG:32736, normalised into the Red Dust-owned schema (`docs/world-data/SCHEMA.md`). Source OSM node/way/relation IDs and relevant tags are preserved in intermediate and package provenance fields. |
| Known limitations | Community-mapped geometry: not survey-grade; completeness/currency vary by feature (building coverage is dense in the CBD slice but heights/levels are sparse; some service roads and informal paths are missing). Road `width`/`lanes`/`maxspeed` tags are frequently absent — see SCHEMA.md for the documented defaults and per-feature provenance flags. |

The full 182 MB country extract is **not** committed. The clipped snapshot
(slice + buffer) is committed and hash-pinned; the acquisition/clip tooling
reproduces it byte-identically from the pinned PBF (verified by
`build_harare.sh --full-source`).

## 2. Elevation — SRTM via Mapzen Terrain Tiles (AWS)

The ticket's endpoint pattern was checked against the live bucket:
keys are upper-case, e.g. `skadi/S18/S18E031.hgt.gz` (the pattern in the
ticket is lower-case in prose; the actual S3 keys were enumerated via the
bucket listing API before downloading — no tile name was guessed).

Tile naming verified against the data: `S18E031` covers
lon 31°E–32°E, lat 18°S–17°S; its 3601×3601 grid samples Harare
(31.033°E, −17.825°) at **1488 m**, consistent with Harare's known
~1480 m elevation, and the adjacent `S17E031` tile (lat 17°S–16°S)
contains no Harare samples. The slice (lat −17.848°…−17.812°) lies
entirely inside `S18E031`.

| Field | Value |
|---|---|
| Registry | https://registry.opendata.aws/terrain-tiles/ (inspected during this ticket) |
| Object URL | `https://s3.amazonaws.com/elevation-tiles-prod/skadi/S18/S18E031.hgt.gz` |
| Bucket listing (Last-Modified) | 2016-04-26 (object is immutable in practice; hash below is the pin regardless) |
| Acquired (UTC) | 2026-12-30 (see config.json) |
| Size | 10,358,047 bytes (gzip) |
| SHA-256 | `9ee939f56ae1e039e5bcc4e6806219a8ad8593471767c091420fd9323bc23d9d` |
| Grid | 3601 × 3601 samples at 1 arc-second (~30 m) spacing, int16 big-endian metres inside `.hgt.gz`, −32768 = no-data. Row 0 is the north edge (lat −17), column 0 the west edge (lon 31). |
| Attribution / terms (inspected) | Mapzen attribution page (tilezen/joerd `docs/attribution.md`, fetched during this ticket) lists the global SRTM source as: **"Global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey."** SRTM/USGS data are U.S. Government works in the public domain. The same page states the user is responsible for following each provider's terms; for this tile the applicable line is the USGS/SRTM courtesy attribution above. |
| Transformations | Bilinear resampling of the 1-arc-second grid to the package 10 m tile heightfield; no-data preserved as a mask (SCHEMA.md §terrain). Raw values are never overwritten by any conformance surface (none is generated in v1). |
| Known limitations | ~30 m posting cannot represent kerbs, road crowns, drainage or building pads. Heights are terrain-surface (radar) elevations as distributed; they are **not** flattened to roads/buildings in v1. Vertical datum is the SRTM-distributed datum (EGM96-referenced as distributed by USGS/Mapzen); no orthometric conversion is applied. |

Copernicus DEM was **not** needed: the first-candidate SRTM tile exists,
its terms were validated, and its hash is pinned. (If a future slice
extends north of −17°, tile `S17E031` would be added the same way.)

## 3. Slice selection

Bounds (WGS84): west 31.010, south −17.848, east 31.049, north −17.812
(~4.1 km × 4.0 km). The bounds were chosen after inspecting road-class mix,
building density and junction structure in the pinned snapshot over the
wider CBD bbox (lon 31.00–31.07, lat −17.86…−17.79: 105,148 nodes,
14,017 building ways, 6 roundabout ways, arterials including Samora
Machel Avenue, Julius Nyerere Way, Nelson Mandela Avenue, Seke Road).
The slice centres the CBD commercial core and extends south/west into
residential/service fabric and east along the Samora Machel arterial —
a transition between urban forms rather than a uniform block grid.
Projected/local bounds are derived in the manifest.

## 4. Licence gate outcome

- OSM (ODbL 1.0): **PASS with obligations** — attribution + ODbL notice
  carried in this file, `CREDITS.md`, package manifest and (future) shipped
  credits. Geometry is used as a derivative database under ODbL.
- SRTM/Mapzen Terrain Tiles: **PASS** — courtesy attribution to USGS
  carried in this file, `CREDITS.md` and the manifest.
- No other geographic source is used in v1. Imagery: none. No data with
  unestablished terms is committed.

## 5. Tool provenance (offline pipeline only; nothing below ships)

| Component | Version (pinned) | Licence (inspected) | Role / verdict |
|---|---|---|---|
| PROJ (via `pyproj` wheel) | pyproj 3.8.0, bundled PROJ 9.8.1 | MIT | **ADOPT (offline)** — EPSG:4326 → EPSG:32736 transforms. Wheel is the pinned artefact; CI installs `pyproj==3.8.0` from `requirements.txt`. |
| python-osmium (`osmium`) | 4.4.0 | BSD-2-Clause (Python package metadata) | **ADOPT (offline)** — streams the PBF preserving node/way/relation topology and tags. See §6 for why GDAL's OSM driver was not used for extraction. |
| Shapely (GEOS) | 2.2.0 | BSD-3-Clause | **ADOPT (offline)** — polygon/line validity, clipping and intersection checks in builder and validator. |
| GDAL | — not installed in the pipeline environment | LGPL/MIT (per Ticket 004 audit) | **DEFER** — see §6. Revisit only if a raster/vector exchange need appears that osmium+shapely cannot serve. |
| Godot | 4.7.stable.official.5b4e0cb0f | MIT | Debug viewer only; viewer is excluded from release exports. |

Offline-only rule: none of the above is linked into or shipped with the
game. `pyproj`/`osmium`/`shapely` are build-time Python dependencies
pinned in `tools/world_pipeline/requirements.txt`.

## 6. GDAL OSM-driver evaluation (Ticket 006 §13)

Requirement: extraction must preserve (a) shared-node topology between
ways, (b) way/relation tags, (c) turn-restriction and multipolygon
relations, (d) level/bridge/tunnel tags. GDAL's OSM driver
(`OSM`/`OSMF` drivers in `ogr`) flattens the extract into separate
points/lines/polygons layers and infers polygons heuristically; shared
node identity across ways, relation roles and restriction semantics are
not preserved as first-class topology, which is exactly the information
the lane-graph builder needs (Ticket 006 §3.3, §7). Evidence-based
decision: **use python-osmium for extraction** (verified in this ticket:
full PBF read preserves node IDs, way node sequences, tags and relations
for the Zimbabwe extract), **use PROJ (via pyproj) for CRS** — which is
the GDAL/PROJ candidate's projection half — and **DEFER GDAL itself**
until a concrete exchange-format need exists (verdict recorded per the
Ticket 004 adoption policy). No second geometry stack was added:
Shapely is the single geometry library, osmium the single OSM reader.
