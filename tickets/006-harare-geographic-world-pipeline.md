# Ticket 006 — Harare Geographic World Pipeline v1

**Milestone:** M3 — World-data pipeline v1  
**Type:** End-to-end implementation mega-ticket  
**Priority:** Next Red Dust implementation ticket  
**Status:** Ready  
**Target:** One real, reproducible Harare neighbourhood slice, generated from licensed geographic data and visualised in Godot 4.7.

## 1. Mission

Replace the procedural grid as the foundation of the actual Red Dust world with a reproducible geographic-data pipeline.

Deliver a real Harare slice containing:
- geographically correct road geometry and topology;
- a Red Dust-owned directed lane graph designed for Zimbabwean left-hand traffic;
- real building footprints with explicit source/estimated height provenance;
- elevation-derived terrain heightfield data;
- a versioned, engine-independent world-tile package;
- automated validation and deterministic regeneration;
- a Godot debug visualisation of the generated result.

This is an implementation ticket, not a research-only report. Source qualification is a required checkpoint, but the ticket is not complete until the pipeline produces and displays the slice.

The existing OpenCity-derived grid (city.gd and supporting scripts) remains a test fixture only. Do not extend it into the production world generator.

## 2. Reconciled project state and dependencies

- M0 is complete.
- M1 is complete. Hosted validation run 52565899234 on the Actions mirror succeeded in both jobs: validation 162644948786 and exports 162644948231. The run passed import/probes, GUT, quality/contracts, walk/drive/boost/fly/shot, deliberate negative assertion, benchmark smoke, Linux/Windows release exports, Android arm64 debug APK export, Linux release boot smoke, PCK exclusions and artifact upload.
- M2 is still open. The owner has reported smooth basic operation on a physical 6 GB Android phone. This is qualitative bring-up evidence, not a renderer comparison, sustained thermal qualification, minimum-device decision or completed touch acceptance test. Keep those gates open until evidence is recorded.
- M2 renderer/device gates do not block this ticket. Do not select or hard-code a final renderer, minimum device class, numeric performance budget or Terrain3D dependency here.
- Terrain3D remains DEFER. Target the Red Dust-owned terrain-height interface and custom streamed-heightfield fallback. Do not make Terrain3D region formats authoritative.
- The independent darkian-studio/rd-traffic C++ engine is being developed separately. Do not wait for it, import it or implement traffic behaviour here. Define the stable network contract it can consume later.
- The engine is not a dependency of this pipeline. All world data must be usable by Godot today and by another simulation/runtime later.

Read before implementation:
- ROADMAP.md
- docs/audits/BASELINE_AUDIT.md
- docs/audits/OSS_LANDSCAPE.md
- docs/OSS_ADOPTION_ARCHITECTURE.md
- docs/OSS_INTEGRATION_ROADMAP.md
- docs/audits/M2_PLATFORM_QUALIFICATION.md
- docs/THIRD_PARTY.md and CREDITS.md

Reconcile contradictory documentation as part of delivery. Do not reintroduce a physical-device gate on M3.

## 3. Non-negotiable architecture

### 3.1 Red Dust owns the authoritative world schema

External tools may ingest, transform or render data, but Red Dust owns:
- coordinate-frame conventions;
- tile identity and bounds;
- road/lane graph schema;
- road-user-independent network identifiers;
- building-footprint schema;
- terrain-height access contract;
- package versioning and validation rules.

GDAL/PROJ are offline/build-time tools, not runtime dependencies. Evaluate every additional OSS component under Ticket 004's adoption policy and record ADOPT / ADAPT / EXTRACT / REJECT / DEFER / UNVERIFIED with exact version/SHA, licence, platform/build implications and rationale. Do not add a dependency merely because it is convenient.

### 3.2 Coordinate system

Evaluate projected metric CRS options suitable for Harare, starting with UTM zone 36S / EPSG:32736, and confirm suitability for the selected extent. The pipeline must:
- retain original source longitude/latitude for provenance and debugging;
- explicitly declare axis order and transform direction;
- use metres for world-space distances and elevations;
- use one documented game-axis mapping (Godot X/Z horizontal, Y elevation);
- define a stable local world origin and tile-local origin;
- avoid hidden scale factors or per-script coordinate conversions.

Do not mix EPSG:4326 degrees with game metres. Add known-point transform tests and round-trip tolerances.

### 3.3 Left-hand traffic is structural

Zimbabwe drives on the left. Encode this in lane geometry and directed connectivity; it is not a renderer toggle or runtime preference.

For every two-way road segment, define direction-specific carriageway/lane centre-lines and stable lane IDs. Define travel direction, lateral offset, lane order, predecessor/successor connectivity and legal turn connectors. The graph must not assume right-hand traffic.

Handle:
- one-way roads and OSM directionality;
- divided roads and dual carriageways;
- junctions and multi-arm intersections;
- roundabouts with correct circulation and entry/exit connectivity;
- T-junctions and complex intersections;
- mapped turn restrictions where available;
- bridges, tunnels and OSM layer/elevation distinctions;
- road classes and access restrictions.

Do not create at-grade junctions merely because 2D line geometries cross. Use source-node topology and level/layer semantics. Flag ambiguous or malformed topology for review rather than inventing connections.

### 3.4 Engine-independent package

Define a versioned tile package before coupling it to Godot. Its manifest must declare:
- schema version and pipeline version/commit;
- source snapshot IDs, acquisition timestamps and SHA-256 hashes;
- CRS, axis order, units, world origin and tile bounds;
- tile dimensions and neighbour relationships;
- data layer names and encoding;
- feature counts and validation summary;
- provenance/licence/attribution references;
- estimated, inferred, missing or degraded data.

The runtime-facing schema must not contain Godot Node, Resource, Vector3 or other engine-specific serialised types. Use documented numeric primitives and stable IDs. Prefer compact binary runtime layers plus readable JSON metadata and optional GeoJSON debug exports. Do not build a general-purpose GIS database engine.

## 4. Source acquisition and licence gates

### 4.1 OpenStreetMap

Use a dated Zimbabwe OSM extract from Geofabrik as the initial source candidate:
- https://download.geofabrik.de/africa/zimbabwe-latest.osm.pbf
- OSM data is licensed under the Open Database License (ODbL); include required attribution and applicable database/share-alike notices.
- The URL is not immutable. Record exact acquisition timestamp, source URL, byte size and SHA-256. Reproducible builds must use the pinned snapshot, never silently fetch a newer latest dataset.
- Clip the country extract to the selected Harare slice. Do not commit the entire country extract. Commit the clipped source snapshot if reasonably sized; otherwise provide deterministic acquisition/clip tooling, an immutable source reference and checksum, and document the reproducibility trade-off.
- Preserve OSM object IDs and relevant tags in intermediate/source layers. Do not discard source identifiers during conversion.

OSM attribution must be visible in repository documentation and eventual shipped credits. Include the required OpenStreetMap copyright and ODbL notice. Do not claim OSM geometry is survey-grade or perfectly current.

### 4.2 Elevation

Use the public Terrain Tiles SRTM source as the first candidate:
- Registry and attribution: https://registry.opendata.aws/terrain-tiles/
- HGT endpoint pattern: https://s3.amazonaws.com/elevation-tiles-prod/skadi/{latitude-band}/{tile-name}.hgt.gz
- Derive the required 1-degree tile name from the actual selected bounds. Do not hard-code a guessed tile without checking coverage.
- Preserve the source attribution guidance: global SRTM terrain data courtesy of the U.S. Geological Survey.
- Record exact URL, acquisition timestamp, checksum, tile dimensions, sample spacing, vertical units and no-data handling.

SRTM is relatively coarse. Do not imply it captures kerbs, road crowns, drainage channels or building pads. Preserve measured elevation and separately document any road/building conformance operations. Never fabricate elevation values to hide missing coverage.

If the selected SRTM tile is unavailable or its terms cannot be validated, evaluate Copernicus DEM GLO-90 as an alternative using its public AWS registry and licence terms. GLO-30 Public may be used only after confirming Harare coverage in its published tile list; do not assume every GLO-30 tile is public.

### 4.3 Source gate

Before source or derived data is committed:
- write docs/world-data/PROVENANCE.md with each source, provider, URL, snapshot/date, checksum, licence/terms, attribution text, transformations and known limitations;
- include applicable OSM and elevation attribution in credits/third-party records;
- inspect actual licence/terms, not merely a search result;
- exclude data whose terms cannot be established.

A source that fails its gate must be replaced or explicitly left out. Do not block the entire implementation on an optional source if the OSM road/building slice can still be delivered; clearly mark a missing layer and never fabricate it.

## 5. Select the first Harare slice

Inspect available OSM coverage and choose one compact, contiguous neighbourhood-scale area around Harare. It must be varied enough to include:
- at least one arterial or major distributor;
- local streets and multiple road classes;
- several real intersections, including at least one non-trivial junction;
- a meaningful set of actual building footprints;
- enough terrain variation to exercise elevation sampling if the source supports it.

Prefer a transition between urban forms (for example CBD/commercial and nearby residential fabric) rather than a featureless block grid. Select bounds from the data, not an arbitrary fixed square. Record bounds in WGS84 and projected metres, explain the selection, and keep the extent small enough for deterministic CI and Godot debug loading.

Do not attempt all of Harare or Zimbabwe in this ticket. Design the pipeline to scale, but qualify one well-chosen slice.

## 6. Pipeline implementation

Build a reproducible command-line pipeline under a clearly named directory (suggested: tools/world_pipeline/). It must run headlessly on Linux CI and a developer machine.

Required stages:

1. **Acquire / verify** — download or locate pinned source snapshots; verify hashes; never silently replace a pinned source with a newer latest dataset.
2. **Clip** — clip source data to documented bounds while preserving needed topology and source IDs.
3. **Project** — transform all geometry into the declared projected CRS and documented local world frame.
4. **Normalise** — map source tags to Red Dust-owned road/building classifications; preserve original tags/source IDs.
5. **Road topology** — build graph nodes, road segments, directed lanes and junction connectors; apply left-hand traffic semantics.
6. **Building extraction** — generate valid closed footprints, classify where possible, retain known heights/levels and mark estimates.
7. **Terrain ingestion** — ingest elevation source, transform/resample it to tile-local heightfield data and preserve no-data masks.
8. **Tile generation** — emit versioned tile package(s), manifest, debug vector layers and summary metadata.
9. **Validation** — run graph, geometry, elevation, provenance and determinism checks before declaring success.
10. **Visual inspection** — load generated package in Godot debug viewer and save reproducible evidence.

Provide one documented clean-rebuild command, such as tools/world_pipeline/build_harare.sh or equivalent. It must fail loudly on missing tools, source hash mismatch, invalid geometry, unsupported schema, missing mandatory layers or failed validation.

The pipeline must be idempotent. Separate immutable source snapshots, intermediates and generated outputs. Never hand-edit generated tile output.

## 7. Road graph requirements

The road graph is the primary downstream contract for the traffic engine.

Each graph node must have:
- stable deterministic ID;
- projected and local coordinates;
- source OSM node/reference where applicable;
- elevation/sample status;
- junction classification and layer/bridge/tunnel metadata.

Each road segment must have:
- stable deterministic ID;
- source way ID(s);
- road classification and access/one-way metadata;
- ordered centreline geometry;
- width/lane-count source and confidence;
- speed-limit value only when sourced or explicitly inferred by a documented rule;
- lane IDs and directed connectivity;
- provenance flags.

Each lane must have:
- stable ID and parent road segment;
- travel direction;
- centreline geometry or deterministic offset from canonical reference;
- width and width provenance;
- predecessor/successor lane IDs;
- legal turn/connector relationships;
- left/right adjacency where applicable;
- explicit direction and side-of-road semantics consistent with left-hand traffic.

Junction connectors must be explicit geometry, not inferred at runtime by joining nearest endpoints. Do not generate impossible turns through buildings, medians or opposing traffic lanes. Preserve source turn restrictions. Where source data is insufficient, record inferred rules and confidence.

Sidewalks and crossings:
- use mapped sidewalk/crossing data when present;
- generate inferred sidewalks only under documented road-class/width rules;
- generate inferred crossing connectors only where topology supports a safe connection;
- mark every inferred feature distinctly from mapped source data;
- do not invent pedestrian infrastructure on controlled-access roads.

This ticket does not implement vehicle AI, car-following, lane-changing, signal timing or pedestrian behaviour. It produces spatial network and static infrastructure attributes only.

## 8. Buildings and terrain

### Buildings
- Preserve actual footprint polygons and holes.
- Validate closure, self-intersection and winding; repair only with a deterministic documented rule.
- Preserve source height, building:levels and relevant tags.
- If height is absent, optionally estimate from levels or documented typology fallback; every estimate must be tagged with method and confidence.
- Do not invent interiors, façades or architectural styles.
- Do not extrude every building to one arbitrary height.
- Store source IDs and provenance flags.

### Terrain
- Produce a heightfield tile with dimensions, sample spacing, origin, vertical units/datum and no-data mask documented.
- Use deterministic resampling and record the method.
- Preserve raw-source values separately from any derived conformance surface.
- Do not silently flatten terrain to roads/buildings. Any road alignment or building-pad adjustment must be a separate derived layer with documented algorithm and bounded tolerances.
- Implement terrain-height query semantics in a small library/tool test so the runtime terrain streamer can reproduce them.
- Keep output compatible with the custom streamed-heightfield fallback; do not emit Terrain3D-specific region data.

If source resolution is too coarse for a local feature, record that limitation rather than synthesising high-frequency detail.

## 9. Tile package and integration contract

Document the schema in docs/world-data/SCHEMA.md. Specify:
- package layout and schema version;
- tile coordinate/ID convention and neighbour rules;
- CRS, axis mapping, units and origin;
- geometry encoding, precision and endianness;
- stable feature-ID derivation;
- lane graph semantics and left-hand traffic convention;
- terrain sample layout and interpolation;
- missing-data representation;
- source/derived/inferred/estimated provenance flags;
- compatibility policy for future schema changes.

Add an engine-independent reader/validator or shared schema tests. Do not duplicate schema rules between pipeline and Godot viewer.

The C++ Traffic Engine integration contract is a consumer contract, not a dependency. It must be possible for the engine to load or receive:
- nodes and directed lane graph;
- lane geometry and widths;
- junction connectors and legal movement relationships;
- static road metadata and speed/access attributes;
- stable IDs and tile boundaries.

Define stable IDs across rebuilds from the same pinned source and pipeline version. Document how adjacent tiles share boundary nodes/lanes without duplicate or disconnected topology.

## 10. Godot visualisation

Add a developer-only world-data viewer/debug scene or mode that loads the generated Harare package and displays:
- terrain surface from generated heightfield;
- road centre-lines and lane direction/centre-lines;
- junction connectors;
- building footprints and height extrusions;
- tile boundaries and world origin;
- optional source/debug overlay with source feature IDs.

The viewer must use the package reader/contract, not a second independent parser. It must not replace the normal game scene or ship development-only content in release exports. Gate debug-only tools appropriately.

Provide:
- top-down overview screenshot;
- oblique/ground-level screenshot;
- road/lane-direction visualisation demonstrating left-hand traffic;
- source-overlay comparison screenshot.

These screenshots prove geometry/topology inspection, not final art quality.

## 11. Validation and tests

Create automated tests for at least:

### Source and determinism
- source hash mismatch fails;
- missing source/licence metadata fails;
- identical pinned source + tool versions + pipeline config produce byte-identical outputs, or a documented canonical comparison if the format embeds nondeterministic metadata;
- stable IDs do not depend on iteration or hash-map order.

### CRS and geometry
- known Harare coordinate transforms to expected projected/local coordinates within declared tolerance;
- inverse transform round-trip passes;
- no degree/metre confusion;
- all emitted coordinates are finite;
- polygons are valid or explicitly rejected;
- tile bounds and clipping are correct;
- shared tile boundaries match within declared precision.

### Graph topology and handedness
- every lane references existing parent segment and nodes;
- predecessor/successor references are reciprocal and directionally valid;
- connectors join valid lane endpoints;
- no dangling references;
- one-way direction is respected;
- representative two-way roads place traffic on the left;
- roundabout circulation is correct for left-hand traffic;
- crossing 2D geometry at different layers does not create an at-grade junction;
- mapped turn restrictions are respected;
- no connector makes an illegal U-turn or crosses a median/building;
- graph traversal follows a connected route across the slice.

### Buildings and terrain
- footprints remain inside or are correctly clipped to slice;
- height source/estimate flags are correct;
- heightfield dimensions, units, no-data and interpolation are validated;
- terrain queries agree with known source samples within declared tolerance;
- derived conformance never overwrites raw elevation.

### Runtime package
- manifest schema version is recognised;
- corrupted/truncated package fails safely;
- missing mandatory layer is reported clearly;
- Godot viewer loads required layers and renders without script/resource errors.

Tests must run headlessly in CI. Add compact synthetic fixtures for edge cases; the real Harare dataset must also pass the validator.

## 12. CI and reproducibility

Extend or add CI so that:
- required pipeline tool versions are pinned or recorded;
- source downloads are checksum-verified;
- the committed/pinned slice can be rebuilt without fetching a moving latest dataset;
- schema and graph tests run on relevant changes;
- real-slice validation runs in CI;
- deterministic build check compares generated outputs or canonical hashes;
- CI uploads generated visual evidence and validation reports where practical.

Do not make every CI run download the full Zimbabwe extract. CI should use the clipped/pinned source snapshot or a cached immutable artifact with verified hash. Keep full acquisition/clip reproducible separately.

The pipeline must not rely on interactive GIS software, manual GUI editing, web search or human-only steps. Do not commit machine-specific absolute paths.

## 13. OSS adoption and engineering discipline

Before adding dependencies:
1. inspect existing code and Ticket 004 audit;
2. evaluate GDAL + PROJ as the already-approved offline pipeline candidates;
3. determine whether GDAL's OSM driver preserves the topology/tags required; add an OSM-specific extraction tool only if evidence shows it is needed;
4. record exact versions/SHAs, licences, build instructions and rationale;
5. keep all such dependencies out of the shipped runtime unless separately approved.

Do not mechanically port GIS or graph code from another project. Do not add a second geometry stack without justification. Keep the pipeline modular enough to replace a source provider without changing the world schema.

## 14. Explicit non-goals

Do not:
- build all of Harare or Zimbabwe;
- implement traffic simulation or pedestrian AI;
- integrate the in-development C++ Traffic Engine;
- implement mission/gameplay systems;
- replace player/vehicle controllers;
- build final building art, interiors or vehicle assets;
- select final renderer, minimum device class or numeric frame-time budget;
- adopt Terrain3D or lock the package to its format;
- create a general-purpose GIS editor;
- extend the old procedural grid into the production world;
- fabricate source data, licences, elevation, heights or validation results.

## 15. Delivery checklist

Complete only when all applicable items are committed and verified:

- [ ] Source selection and slice bounds documented.
- [ ] OSM and elevation source licence/provenance/attribution verified and recorded.
- [ ] Immutable source snapshot(s) pinned by timestamp and checksum; clipped Harare source reproducible.
- [ ] GDAL/PROJ and additional OSS dependencies evaluated and pinned.
- [ ] Reproducible end-to-end pipeline implemented.
- [ ] Red Dust-owned versioned world-tile package and schema documented.
- [ ] Real Harare road geometry and directed left-hand lane graph generated.
- [ ] Junction connectors, one-way rules, roundabout direction and level separation validated.
- [ ] Real building footprints generated with source/estimated height provenance.
- [ ] Elevation-derived heightfield generated, or a clearly documented source-availability blocker with no fabricated substitute.
- [ ] Deterministic IDs and output reproducibility verified.
- [ ] Automated geometry, CRS, graph, handedness, terrain, provenance and package tests pass.
- [ ] Godot 4.7 debug viewer loads the generated package.
- [ ] Required screenshots and machine-readable validation report committed or uploaded.
- [ ] README, ROADMAP, provenance, third-party and credits documents updated.
- [ ] CI passes; git diff --check is clean.
- [ ] No unrelated gameplay, renderer or Traffic Engine work mixed into this ticket.

## 16. Required final report

Report:
- exact source URLs, dates, checksums, licences and attribution;
- selected geographic bounds and selection rationale;
- exact tool versions/SHAs;
- generated package layout and schema version;
- feature counts (roads, segments, lanes, junctions, connectors, buildings, terrain samples/tiles);
- left-hand traffic validation results and unresolved topology cases;
- terrain source/resolution/vertical limitations;
- deterministic rebuild evidence;
- Godot viewer evidence;
- tests and CI run IDs;
- known limitations and exact next integration dependency for M4.

Do not claim completion if only a pipeline skeleton, synthetic fixture or plan exists. The deliverable is a generated, validated, real Harare slice visible in Godot.
