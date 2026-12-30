# Red Dust — Third-party register

Register of third-party code present in, shipped with, or formally evaluated
for this repository. Nothing is labelled "shipped" unless it is actually
integrated into the project **and** present in a produced export. Discovery
pins (from Ticket 004) are recorded for candidates; a discovery pin is not an
adoption pin.

Project licence: Red Dust's own code is MIT (see `LICENSE`), the working
assumption since M0. Third-party obligations below are additional.

## Shipped / integrated

### GUT — Godot Unit Test (dev/test only; NOT shipped in release exports)

| Field | Value |
|---|---|
| Upstream | https://github.com/bitwes/Gut |
| Pinned commit | `aeb5d4f3f7f0a6c9b5e178876d6c99b791fda605` (branch `godot_4_7`, v9.7.1 — never the mutable branch head, never `main`, which tracks a different Godot minor) |
| Licence | MIT — "Copyright (c) 2018 Tom \"Butch\" Wesley"; full text in `addons/gut/LICENSE.md` (inspected at the pinned commit before vendoring) |
| Version | v9.7.1 (`addons/gut/plugin.cfg`) |
| Installation method | Vendored copy of `addons/gut/` from a clone checked out at the exact pinned commit above (2026-12-29, outside this repository, then copied in). No changes made to vendored files. To re-pin: clone upstream, checkout the new exact commit, replace `addons/gut/`, re-run the tests below, and update this entry in the same change (adoption architecture §6.5). |
| Use | Additive unit tests only (`tests/`, 3 scripts, 10 tests): vehicle contracts, quality presets, InputMap/touch adapter, camera look. The Ticket-003 scenario harness (`scripts/dev_capture.gd`) remains the end-to-end layer; GUT does not replace it. |
| Editor enablement | Deliberately **not** enabled in `project.godot` `[editor_plugins]`: the headless cmdln runner works without it, and disabling it keeps `plugin.cfg` out of release exports (measured, below). Enable manually in a desktop editor if the GUT panel is wanted. |
| Run command | `godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit` (exit code is non-zero when a test fails — verified locally: exit 1 with a deliberately failing suite, exit 0 when green) |
| Local result (M2, 2026-12-29) | 10 tests, 75 asserts, all passing, exit 0 (Godot 4.7.stable.official.5b4e0cb0f, headless). Also wired into CI (`.github/workflows/validate.yml`, "GUT unit tests" step); the hosted run itself is the A1 gate and is not claimed here. |
| Release-exclusion proof | Export presets set `exclude_filter="addons/gut/*,tests/*"`. Verified against a produced Linux **release** export: `strings` over the `.pck` contains **0** occurrences of `addons/gut` and **0** of `tests/test_` (M2 local run; CI re-checks both release PCKs on every run). One residual found during M2 and fixed: with the plugin enabled in `project.godot`, its `plugin.cfg` was force-included by the exporter; disabling the plugin (above) removed it. |
| Ships in game? | **No.** Editor/CI only. No runtime dependency in PC or Android builds. |

### Godot engine export templates (build-time only; not redistributed here)

| Field | Value |
|---|---|
| Artefact | `Godot_v4.7-stable_export_templates.tpz` from the official `4.7-stable` GitHub release |
| SHA-256 (recorded after download, M2) | `9714459dc071907c0f3d5f17d608faf69e7cda21331fc5d39c4503ffa4e99eec` (computed locally from the downloaded asset; pinned in CI where it is re-verified on every run) |
| Engine pin | Godot `4.7.stable.official.5b4e0cb0f`; editor zip SHA-256 `0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c` (M0/M1 pin) |
| Use | Build-time only. Templates are **not** committed to this repository; CI and `tools/export_builds.sh` require them locally. |

## Candidates — evaluated, NOT integrated, NOT shipped

### Terrain3D (TokisanGames/Terrain3D) — DEFER (M2 spike S2)

| Field | Value |
|---|---|
| Discovery SHA | `2d1bf6272afee3fc11f05051eb8289544d6cf922` (main; tag family `v1.1.0-stable` at audit time) |
| Licence (inspected at pin) | MIT (`LICENSE.txt`, © TokisanGames contributors) |
| godot-cpp pin in tree | submodule `7d69bf214ce5f4bd2a75ce9047f606bdd536e679` |
| M2 spike result | **Desktop:** built successfully for Godot API 4.7 (`scons platform=linux target=editor api_version=4.7`) at the exact discovery SHA with no source patches, and its demo project imported/ran in the Godot 4.7 editor without errors. **Android arm64:** first attempt failed on the pinned godot-cpp's exact-NDK requirement (`28.1.13356709`); after installing that NDK via `sdkmanager`, the arm64 build also succeeded unpatched (aarch64 `.so`, Android 24, NDK r28b). Both builds reproduced unpatched in the Ticket 005 re-run. **Fixture (re-run, isolated desktop project, one 256 m region): PASS headless + Compatibility** — height queries exact vs analytic, raycast-vs-height 25/25, drop-settle bodies land, wheeled body drives over a 3 m bump without fall-through/NaN, thin height adapter returns −INF outside the region. **Forward+/Mobile (Vulkan llvmpipe) segfault** reproducibly at terrain creation (3 fixture variations; preceding worker-thread `propagate_notification` error) — real-GPU status unknown. Caveats: `FULL_GAME` collision mode left missing-collision holes with code-imported data (`DYNAMIC_GAME` was complete); 0.5 m-thick bodies dropped 6 m (~11 m/s) tunnelled through the heightfield at 3/5 points. **No on-device fixture or performance measurement** (no device/real GPU here). Full evidence: M2 audit §D. |
| Verdict | **DEFER** — desktop collision evidence is now positive under Compatibility/headless, but ADOPT requires Godot 4.7 + PC + Android + collision + renderer + performance gates together (Ticket 005 D3), and the Vulkan segfault + missing on-device evidence block it. **Escalates to REJECT if the Vulkan crash reproduces on a real GPU.** Fallback if deferred again: custom streamed-heightfield tiles behind the terrain-height interface (`docs/OSS_ADOPTION_ARCHITECTURE.md` §4.4). |
| In this repo | Nothing vendored, submoduled, or copied. Spike clone lived outside the repository (`/tmp/opencode/oss/terrain3d`). |

### Traffic Sim (czoka/traffic-sim) — DEFER, licence gate G-LIC BLOCKED (M2 spike S3)

| Field | Value |
|---|---|
| Discovery SHA | `f99a90187989627326d4bc39767809f4918b1756` (main) |
| Licence (reinspected at pin, M2; re-verified in the Ticket 005 re-run) | **No root licence exists** (`LICENSE*`/`COPYING*` absent at repository root). Only bundled third-party licences were found: `third_party/clipper2/LICENSE` (BSL-1.0), `third_party/nlohmann/LICENSE.MIT`, `third_party/doctest/LICENSE.txt` (MIT). These cover their own components only, not the `core/` codebase. |
| M2 spike result | Licence gate **BLOCKED**: no written permissive licence covering `core/` and no author permission on file, so no source was copied, vendored, linked, built into this project, or adapted. Build-feasibility (E2) was therefore **not** run. Source-level handedness findings only (see M2 audit E3). |
| Verdict | **DEFER** (permission genuinely pending; REJECT only if permission is denied or unavailable after a defined enquiry — none has been sent/run in this ticket). Fallback: Red Dust-owned simulation core behind the same adapter contract (`docs/OSS_ADOPTION_ARCHITECTURE.md` §4.3). |
| In this repo | Nothing copied or derived. Spike clone lived outside the repository (`/tmp/opencode/oss/traffic-sim`); only licence presence and public-API-level handedness facts are recorded here/in the audit. |

## Offline world-pipeline tools (Ticket 006 / M3 — build-time only, NOT shipped)

| Component | Pinned version | Licence (inspected) | Verdict / use |
|---|---|---|---|
| PROJ via `pyproj` | 3.8.0 (bundled PROJ 9.8.1) | MIT | **ADOPT (offline)** — EPSG:4326 → EPSG:32736 for the Harare package. Pinned in `tools/world_pipeline/requirements.txt`; installed by CI's `world-pipeline` job. |
| python-osmium (`osmium`) | 4.4.0 | BSD-2-Clause | **ADOPT (offline)** — PBF extraction preserving shared-node topology, tags and relations (GDAL OSM driver evaluation: `docs/world-data/PROVENANCE.md` §6). |
| Shapely (GEOS) | 2.2.0 | BSD-3-Clause | **ADOPT (offline)** — geometry validity/clipping in builder + validator. |
| GDAL | — | LGPL/MIT family (Ticket 004) | **DEFER** — not installed in the pipeline environment; no current need survives the osmium+PROJ evaluation (PROVENANCE §6). Revisit only on a concrete exchange-format need. |
| Geographic data (OSM ODbL, SRTM) | snapshot hashes in `tools/world_pipeline/config.json` | ODbL 1.0 / USGS public domain | **Data, not code** — provenance/attribution in `docs/world-data/PROVENANCE.md` + `CREDITS.md`; v1 package is excluded from release exports (debug viewer only) until an M4 shipping decision carries the notices into builds. |

## Previously evaluated (Ticket 004; unchanged by M2)

| Component | Verdict (Ticket 004) | Ship? |
|---|---|---|
| GDAL / PROJ | ADOPT (offline/build-time only, pin a stable release at M3) — **refined in Ticket 006: PROJ adopted via pyproj, GDAL deferred (above)** | No |
| Godot Road Generator | DEFER (geometry-stage spike S4 behind M3 graph) | No |
| Godotiles | REJECT (runtime; reference only) | No |
| Godot Heightmap Plugin (HTerrain) | REJECT (runtime terrain) | No |
| Tippecanoe | REJECT (game tiles) | No |
| RecastNavigation | DEFER (M4 comparison only) | No |

## Existing assets

The Quaternius mannequin (CC0) and all other pre-existing assets/attributions
are listed in [`../CREDITS.md`](../CREDITS.md) and are unchanged by this ticket.
