# Harare runtime world — streaming policy & diagnostics (Ticket 007)

Implemented by `scripts/world_streamer.gd` (`WorldStreamer`) over
`WorldPackageReader`. Architecture context: [`ARCHITECTURE.md`](ARCHITECTURE.md).

## Policy (defaults, all exported/configurable)

| Knob | Default | Meaning |
|---|---|---|
| `load_radius_tiles` | 1 | Desired resident set = tiles within Chebyshev distance 1 of the player's current tile (≤9 tiles; fewer at package edges). |
| `unload_margin_tiles` | 1 | Hysteresis band: a resident tile unloads only beyond Chebyshev distance `load_radius + unload_margin` (=2) from the current tile, preventing boundary load/unload oscillation. |
| `tiles_per_tick` | 1 | Max tiles loaded+built per `_process` tick (main-thread work budget). |
| `package_dir` | `res://world_data/harare_slice_v1` | Package root. |

Deterministic priority for missing desired tiles: current tile first,
then the tile in the direction of recent velocity (movement-ahead), then
`(Chebyshev distance, ty, tx)`. For a given player path and configuration
the load/unload sequence is reproducible (asserted in GUT).

## Lifecycle

- `_process` (in production) asks `GameState` for the active subject
  (player or driven vehicle) and advances one streaming step per tick.
- Each step: unload out-of-band tiles first (mesh **and** collision freed
  with the tile node; reader payload unloaded), rebuild the priority
  queue (dropping no-longer-desired entries), then load up to the budget.
- **Initial load**: `load_tiles_around_now(pos)` synchronously loads the
  whole desired set around the spawn before gameplay (used once at boot
  and by screenshot setup). Steady-state movement then only ever loads
  the newly-entered ring at ≤1 tile/tick.
- **Synchronous on the main thread by design**: JSON parse, terrain
  decode and scene-node creation all happen on the main thread, so no
  off-thread scene mutation is possible in v1. The contract is guarded
  for a future async loader: every load carries a generation token bumped
  on teleport/unload/shutdown; a completion with a stale token (or while
  shutting down) is discarded and its payload unloaded, never built.
- **Teleport/respawn**: `notify_teleport()` clears the queue and bumps
  generations; priorities rebuild next tick. Duplicate requests for
  resident/queued tiles are no-ops (reader-side loads are idempotent and
  counted).
- **Shutdown**: `_exit_tree`/`shutdown()` invalidate tokens, clear the
  queue and unload resident tiles.
- **Failures**: a failed tile load increments failure counters, is
  retried once on a later tick, then dropped from the queue (no infinite
  retry loop); the error is printed with the reader's `load_error`.

Concurrency note: because loads are synchronous and budgeted, a single
tile build can still hitch (measured per-tile ms in diagnostics and the
validation report). No frame-time or minimum-device promise is made for
v1 — M2 qualification remains open; the knobs above are the tuning surface.

## Diagnostics

`WorldStreamer.get_diagnostics()` / `print_diagnostics()` (boot + headless
checks print a `WORLDSTREAM` line) reports:

- current tile; resident tile IDs/count; queued tile IDs;
- resident feature counts by category (segments/lanes/connectors/
  buildings/graph nodes) summed from resident payloads;
- live mesh-instance and collision-shape counts under streamed tiles;
- per-tile last load+build milliseconds (`last_load_ms`) and total;
- failure/retry counts; reader stats (loads, unloads, duplicate requests,
  load failures);
- `estimated_resident_bytes`: sum over resident tiles of (serialised-JSON
  size estimate + terrain binary sizes). This is a defensible payload
  estimate, **not** process RSS: it excludes Godot mesh/GPU/physics memory,
  dictionaries' runtime overhead and the package index summaries (kept
  resident by design: ~29k lightweight ID/summary entries).

Headless observability (no eyeballing required):

```
godot --path . -- --world-runtime-check   # index counts, spawn validity, resident==desired
godot --path . -- --world-stream-check    # scripted boundary crossings + far unload, dup-node assert
godot --path . -- --world-drive-check     # drive across a tile boundary, asserted
```

## Observed behaviour (this ticket's runs)

See `VALIDATION_REPORT.md` for the measured table (boot index time,
per-tile load ms, resident bytes at spawn and after a 3-tile teleport).
Key behaviours asserted headlessly: walking north crosses t3_0→t3_1 in
the `--walk` run; driving crosses the same boundary (`--world-drive-check`
tile-crossing assertion); the stream check teleports 3 tiles north and
verifies the origin tile unloads while no duplicate tile nodes exist.
