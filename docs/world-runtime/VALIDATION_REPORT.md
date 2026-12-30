# Harare runtime world — validation report (Ticket 007, M4a–M4c)

Runtime evidence for the production Harare world (Ticket 007). Package
facts are the Ticket 006 ones (schema 1.0.0, `harare_slice_v1`: OSM
snapshot `zimbabwe-261229`, SRTM `S18E031` — see
[`../world-data/VALIDATION_REPORT.md`](../world-data/VALIDATION_REPORT.md));
this report covers only the **runtime** built on that package.

## Environment

- Godot: `4.7.stable.official.5b4e0cb0f` (pinned, checksum-verified
  download as in CI), Linux x86_64.
- Rendering for captures/smoke runs: Xvfb + Mesa llvmpipe software Vulkan
  (CI-identical setup). **No frame-rate or minimum-device claim is made**
  from software rendering; M2 device qualification remains open.
- Focused GUT/headless assertion runs used `--headless` (dummy rendering)
  where no capture is involved.

## Spawn (deterministic search result)

`HarareWorldRuntime._find_spawn()` selected lane
`s345302563_n281619039_n282833190/F0` (secondary road, tiles t3_0→t3_1):

- Player spawn EN ≈ (3308.3, 977.4), Godot (3308.3, terrain+0.4, −977.4) —
  terrain-finite, outside all footprints, 55 m northward walk corridor clear.
- Vehicle on the lane ≈35 m (arc-clamped to 3 m) before the y=1000 tile
  boundary, heading along lane travel (left-hand lane geometry from the
  package; heading ≈1.6° east of north).
- Helicopter pad ≈14 m east of the player spawn, clear disc checked.

Boot print (example run): `HARAREWORLD boot ok index_ms=~435 ...` —
index build (manifest + 25-tile ID scan) took ~0.44 s locally.

## Streaming measurements (local smoke runs, llvmpipe/headless)

| Moment | Resident | Features resident | Est. resident payload bytes |
|---|---|---|---|
| At spawn (t3_0, package south edge) | 6 tiles (t2_0–t4_1) | 943 segments / 2,113 lanes / 5,892 connectors / 1,613 buildings | ~6.28 MB |
| After stream-check teleports (t3_3) | 12 tiles (radius 1 + hysteresis band) | 1,312 / 3,143 / 9,715 / 2,176 | ~9.91 MB |

Per-tile load+build timings are recorded live in streamer diagnostics
(`last_load_ms`); the headless checks assert they exist and print totals.
They are smoke numbers on CI-class software rendering, not budgets.

## Headless modes run (all exit 0 unless noted)

| Command | Result |
|---|---|
| `godot --headless --path . -- --world-runtime-check` | PASS — index counts == manifest, spawn supported/outside buildings, vehicle on lane, resident == desired, terrain edge agreement, safe-exit + respawn exercised, legacy grid nodes absent |
| `godot --headless --path . -- --world-stream-check` | PASS — 120 m boundary crossing streams in; 3-tile teleport unloads origin tile; no duplicate tile nodes; queue drains |
| `xvfb godot --path . -- --world-drive-check` | PASS — entered car via interact path, drove north, `crossed=true` (t3_0→t3_1), forward 63.9 m, max 75.7 km/h |
| `xvfb godot --path . -- --walk` | PASS — forward 40.4 m, cross 0.00 m (crosses y=1000 boundary on foot) |
| `xvfb godot --path . -- --drive` | PASS — forward 63.9 m, cross 2.13 m (lane heading; tolerance adapted 2.0→3.0 m, documented in harness) |
| `xvfb godot --path . -- --boost` | PASS — forward 116.7 m, cross 3.55 m (tolerance 3.0→5.0 m, documented), max 139.9 km/h, boost engaged |
| `xvfb godot --path . -- --fly` | PASS — helicopter entry + climb, forward 102.5 m, climb 30.0 m |
| `xvfb godot --path . -- --shot` | PASS (production scene capture) |
| `godot --headless --path . -- --quality-check` / `--contract-check` | PASS |
| `godot --headless --path . -- --walk --test-invert-direction` | correctly exits 1 (negative control) |
| `godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit` | **41/41 tests pass**, 43,988 asserts, exit 0 |
| `godot --headless --path . scenes/world_data_viewer.tscn -- --world-check` | PASS (Ticket 006 viewer still works on the refactored reader) |
| `xvfb godot --path . -- --benchmark --benchmark-out=<temp>` | PASS (smoke artifact only; committed baseline untouched) |

GUT coverage added by this ticket (26 new tests):
`test_world_reader_lazy.gd` (8), `test_world_streaming.gd` (6),
`test_world_geometry.gd` (7), `test_world_gameplay.gd` (5). Existing 15
tests unchanged and passing.

## Screenshots (production scene, `--world-shot`)

Committed captures from `scenes/world.tscn` runtime (not the debug
viewer), in `screenshots/world_runtime/`:

- `overview.png` — oblique view over spawn area: real terrain/roads/buildings.
- `street.png` — street-level player view along the spawn road.
- `vehicle.png` — car on its real lane.
- `boundary.png` — on the t3_0/t3_1 boundary crossing of the spawn lane.
- `junction.png` — nearest ≥3-way junction node to spawn.
- `hole.png` — nearest hole-bearing building footprint (courtyard hole).

Renderer note: llvmpipe software Vulkan via Xvfb; screenshots prove
geometry/composition, not performance.

## Known issues / unresolved

- **M4d not started (by design)**: no traffic/pedestrian agents run in the
  Harare scene. Grid traffic/pedestrian scripts are fixtures only.
  Dependency: rd-traffic's audited public contract + Red Dust adapter.
- **Synchronous tile builds hitch**: 1 tile/tick budget bounds steady
  movement, but a single tile's JSON parse + geometry build is main-thread
  work (ms recorded in diagnostics). Async loading is contract-guarded
  (generation tokens) but not implemented in v1.
- **Terrain collision is HeightMap** (fast, exact samples); no-data tiles
  (none in this package) would fall back to concave trimesh.
- **Road/building conformance** is runtime-derived lifts only — no kerbs,
  crowns, drainage or pads (documented in ARCHITECTURE.md). Ribbons are
  densified to 10 m stations; on sharp terrain crests a small terrain
  poke-through patch can still appear between stations (visible in
  `boundary.png` at distance) — cosmetic at v1 lifts, collision unaffected
  (terrain heightmap is the traversable surface).
- **Connector/building overlap (1, source data)**: untouched; no fabricated
  route. **Via-way restriction (1)**: stays unresolved.
- **Building heights**: 4,508/4,548 are typology estimates (flagged).
- **Package edge**: invisible boundary walls; slice is not all Harare.
- **llvmpipe smoke only**: frame times here say nothing about the owner's
  Android device class; M2 gates remain open.

## Files

Runtime: `scripts/world_package_reader.gd` (refactored),
`scripts/world_network_access.gd`, `scripts/world_tile_builder.gd`,
`scripts/world_streamer.gd`, `scripts/world_runtime.gd`;
integration: `scripts/game.gd`, `scripts/follow_camera.gd`,
`scripts/dev_capture.gd` (new modes), `scenes/world.tscn`;
tests: `tests/test_world_{reader_lazy,streaming,geometry,gameplay}.gd`;
docs: `docs/world-runtime/{ARCHITECTURE,STREAMING,VALIDATION_REPORT}.md`.
