# Red Dust — OSS Integration Roadmap (Ticket 004)

Ordered plan for adopting the systems recommended in
[`docs/audits/OSS_LANDSCAPE.md`](audits/OSS_LANDSCAPE.md), behind the
contracts in [`OSS_ADOPTION_ARCHITECTURE.md`](OSS_ADOPTION_ARCHITECTURE.md).
Milestone alignment is with `ROADMAP.md` (M0 complete; M1/M2/M3 not started).
**No integration in this plan has been performed.** Sequencing below changes
no milestone acceptance criteria.

## 1. Gates in one view

| Gate | Blocks | Evidence required to pass |
|---|---|---|
| **G-LIC** (licence) | Any Traffic Sim extraction/copying | Written permissive licence from the author covering `core/` (or a public licence file at a pinned SHA). Absent ⇒ EXTRACT becomes REJECT; §8 mega-ticket M-T2 does not start. |
| **G-M0** ✅ met | All | M0 closed (`docs/audits/M0_BASELINE_VERIFICATION.md`). |
| **G-M1** | GUT pinning in earnest; benchmark baselines for spikes | Ticket 003 delivers InputMap/asserting harness/benchmark v1. GUT adoption is *additive* and may be pinned during M1, but its value is measured against the M1 harness. |
| **G-M2** (platform) | Terrain3D adoption; any native runtime dep; renderer-dependent geometry budgets | Real low-end Android + iGPU-PC measurements (Roadmap M2 acceptance) **plus** per-candidate Godot-4.7 build + on-device smoke (spikes S2/S3 below). |
| **G-M3** (geo schema) | RoadGen geometry-stage decision; sim-core adapter build; tile-package production | M3 lane-graph + tile-package contracts (§4.1/4.2 of adoption architecture) validated on one Harare slice with provenance complete. |
| **G-M4** (streaming/agents) | Production traffic/ped integration; Recast decision | Tile streaming + agent behaviour verified on Harare tiles at target counts (Roadmap M4 acceptance). |

## 2. Milestone-ordered integration plan

### M1 — Engineering foundation (Ticket 003 scope; OSS adds one item)

- **GUT: ADOPT (dev-only), pinned to the `godot_4_7` line (v9.7.1) — not
  `main`.** Additive to the Ticket-003 scenario harness: unit tests where
  Ticket 003 wants typed contracts (vehicles/camera/input actions), scenario
  tests stay in `dev_capture`. Verify release-export exclusion (Ticket 003 §3.3
  mechanism) covers `addons/gut`. *Parallel-safe with all of Ticket 003;
  does not modify its scope.*
- Record benchmark v1 (Ticket 003 §3.7) with environment labels — this is the
  baseline every later spike compares against. No candidate benchmarks are
  imported as Red Dust numbers.

### M2 — Platform & renderer spike: where native candidates live or die

Run spikes S2–S3 *inside* the M2 measurement programme (same devices, same
benchmark scenes, plus/minus the candidate):

- **S2 Terrain3D spike.** Build Terrain3D at Godot API 4.7 (its inspected
  HEAD is API 4.6); if the 4.7 build fails, that failure is the result —
  record and fall back. On the M2 Android device + iGPU PC: heightfield tile
  import → collision drive-over test → renderer matrix (Forward+/Mobile/
  Compatibility) with its documented mobile texture settings; thermal soak
  alongside the M2 protocol. Pass bar: coherent low preset on the minimum
  device *with* Terrain3D present, no worse than the custom-tile control by
  more than the M2 gate tolerates. **No-go:** 4.7 build failure, texture-array
  failures on the target device class, or low-preset incoherence ⇒ custom
  heightfield tiles (fallback already shaped in adoption §7).
- **S3 Sim-core Android/licence-handshake probe (only if G-LIC progressing).**
  Headless Android GDExtension build of the *core only* (no editor) for
  arm64; 2D→3D pose-mapping proof on one straight + one junction test map.
  This is a build-feasibility probe, not an integration. **No-go:**
  licence refused/silent ⇒ stop, mega-ticket M-T2 converts to custom agents;
  Android build irreconcilable ⇒ core may still serve as *offline* reference/
  validator only if licensed, else dropped entirely.
- Renderer decision (Roadmap M2) proceeds independently; Terrain3D's renderer
  claims in its docs are inputs to S2's matrix, never substitutes for it.

*Parallel:* S2/S3 probes ∥ M2 touch prototype ∥ M1 closure. *Gated:* any
ADOPT beyond GUT waits for G-M2.

### M3 — Geographic pipeline v1: offline adoption + schema

- **GDAL/PROJ: ADOPT as pinned offline tools** (stable release pin recorded
  in the third-party register at adoption time; verify UTM 36S/EPSG:32736
  handling incl. axis order via `projinfo`/`ogr2ogr`). Snapshot → projection
  → tile-local outputs per Roadmap M3, with per-source provenance committed
  *before* data (Gate G-M3's licence half).
- Deliver §4.1 lane-graph and §4.2 tile-package contracts *including the
  graph handedness flag* and generated-crossing/sidewalk labelling.
- **RoadGen geometry stage: spike S4** (only now): feed one M3 junction from
  the graph into RoadGen's procgen and compare mesh/markings/connector
  agreement against the graph (§4.1 acceptance test). Pass ⇒ adopt procgen
  as a *downstream stage* (pinned, thin fork); fail ⇒ custom geometry stage;
  either way `RoadContainer` authoring never becomes truth.
- **Traffic-core handedness spike S5** (only if G-LIC passed): parameterise
  handedness behind one flag (profile order derivation, yield side,
  lane-change bias, roundabout circulation) and prove left-hand routing on
  fixture junctions (priority, signal, roundabout, zebra) with the core's
  golden-hash test style adapted to left-hand expectations. This spike is
  the make-or-break for EXTRACT; budget for it as *forking* work, not
  configuration.
- Tippecanoe: only if a debug-map visualisation need materialises in M3
  validation; otherwise skip (REJECT stands).

### M4 — Runtime world: streaming + agents

- Tile streamer + §4.4 terrain slot filled per S2 outcome.
- Sim adapter (§4.3): extracted core if S3+S5 passed, else custom agents —
  *same adapter tests either way* (left-hand fixture suite from S5 becomes
  the acceptance suite). Discrete-event distant simulation is out of scope.
- Pedestrians: Godot Navigation (graph/nav routes + avoidance) first;
  **RecastNavigation DEFER** comparison only if built-in nav fails the dense-
  tile crossing/avoidance acceptance (then spike = build cost on Android +
  whole-tile navmesh memory vs streaming).
- RoadGen geometry (if S4 passed) runs as pipeline stage feeding tile
  packages; runtime loads meshes, never `RoadContainer` scenes as truth.

### M5 — Traversal polish

No new OSS. Vehicle roster reuses retained `VehicleBody3D` pattern; GUT unit
tests grow with contracts. (Explicit non-goal: no vehicle-physics library
adoption — baseline feel is retained by decision, landscape §2 #9.)

### M6 — First playable loop

No new OSS candidates. Save/settings/missions/audio hooks custom per
ARCHITECTURE §4.5–4.6. Traffic Sim's economy/city layers are **not** imported
into M6 scope creep: kombi/bus *logistics* beyond stop/route behaviour on the
graph is Red Dust gameplay design, not sim-core extraction.

### M7 — Visual tiers & hardening

Terrain3D instancer (only if adopted) tuned per measured tiers; otherwise
MultiMesh scatter. Asset-budget validators (M3/M7) run in CI. Tippecanoe
debug tiles, if ever produced, stay out of shipped content.

### M8 — Release readiness

Third-party register audit: every shipped component's notices/attributions
present (code *and* geo-data), pinned versions match shipped binaries,
dev-only addons (GUT, editors) verified absent from release exports,
benchmark rows per tier/device committed (Roadmap M8 acceptance).

## 3. Ranked mega-tickets (leverage order, not ease order)

### MT-1 — Offline geographic kernel: pinned GDAL/PROJ pipeline + provenance (M3 core)
- **Outcome:** reproducible Harare-slice tile packages from a pinned snapshot.
- **Systems:** GDAL/PROJ (ADOPT offline) + custom M3 pipeline/validators.
- **Prereqs:** G-M0 ✅; M2 budgets in outline (Roadmap M3 wording); per-source
  licence verification inside the ticket.
- **Workstreams:** tool pinning + `projinfo` CRS verification; snapshot &
  provenance; projection/tile-local outputs; graph builder (left-hand);
  footprint/heightfield outputs; validators.
- **Gates:** deterministic rebuild; overlay spot-check; left-hand test drive.
- **Out of scope:** runtime integration; RoadGen/sim adoption decisions.

### MT-2 — Platform qualification spikes for native candidates (M2)
- **Outcome:** evidence-backed keep/drop for Terrain3D (S2) and sim-core
  Android buildability (S3), measured on the M2 devices.
- **Systems:** Terrain3D, Traffic-Sim-core (build probe), renderer matrix.
- **Prereqs:** G-M1 (benchmark v1) for comparability; G-LIC *enquiry* sent
  (probe may precede answer only as a non-distributed build test — no code
  copied into the repo before licence).
- **Workstreams:** 4.7 builds; Android arm64 smoke; drive-over/collision;
  renderer × candidate matrix; thermal rows.
- **Gates:** Roadmap M2 acceptance + per-candidate pass/no-go (§2 S2/S3).
- **Out of scope:** production terrain or sim integration; editor workflows.

### MT-3 — Lane-graph contract + left-hand sim extraction spike (M3→M4 bridge)
- **Outcome:** §4.1 graph frozen for one slice; Traffic-core handedness
  parameterised and proven *or* formally rejected with fixtures preserved.
- **Systems:** Traffic Sim core (EXTRACT candidate), §4.3 adapter skeleton.
- **Prereqs:** G-LIC (hard), G-M3 schema draft, MT-2 S3 build result.
- **Workstreams:** licence-compliant fork setup; handedness flag through
  profile/yield/lane-change/roundabout; 2D→3D pose+elevation adapter;
  left-hand golden fixtures (priority/signal/roundabout/zebra/parking/bus).
- **Gates:** fixture suite passes left-hand; determinism hashes stable;
  adapter conformance tests green headless.
- **Out of scope:** economy/city-sim layers; Godot editor-side code; custom-
  agent fallback implementation (triggered only by failure).

### MT-4 — Road geometry stage decision (M3/M4)
- **Outcome:** RoadGen procgen adopted as downstream geometry stage *or*
  replaced by custom generation — decided by graph-agreement test S4.
- **Systems:** Godot Road Generator `procgen/`, M3 geometry stage.
- **Prereqs:** G-M3 graph; Godot 4.7 smoke of the pinned release.
- **Gates:** mesh/marking/connector agreement with §4.1 on fixture junctions.
- **Out of scope:** RoadGen authoring workflow; its agents; Terrain3D
  road-flattening interplay beyond pad conformance checks.

### MT-5 — Terrain runtime decision implementation (M4)
- **Outcome:** §4.4 slot filled (Terrain3D regions imported from M3 tiles, or
  custom heightfield tiles) and streaming around the player.
- **Systems:** Terrain3D *or* custom mesher/collision; tile streamer.
- **Prereqs:** MT-2 S2 verdict; G-M2 renderer decision; MT-1 tile format.
- **Gates:** Roadmap M4 streaming acceptance (boundary continuity, hitch
  budget, benchmark row on Harare tiles).
- **Out of scope:** facade/vegetation art (M7); foliage system *content*.

### MT-6 — Graph agents in production (M4)
- **Outcome:** traffic + pedestrians running on §4.1 via §4.3 adapter at
  target counts, left-hand verified, stun/recover preserved.
- **Systems:** extracted core *or* custom agents (MT-3 outcome); Godot
  Navigation for peds (Recast only on demonstrated need).
- **Prereqs:** MT-3, MT-5, G-M4.
- **Gates:** Roadmap M4 acceptance verbatim (keeps left, yields/brakes,
  recovers; peds cross on crossings, avoid each other).
- **Out of scope:** city-wide simulation; economy; distant-agent fidelity.

### MT-7 — Dev/test hardening: GUT adoption + validators in CI (M1, parallel)
- **Outcome:** pinned GUT (`godot_4_7` v9.7.1 line) unit suite beside the
  Ticket-003 scenario harness; release-exclusion verified.
- **Systems:** GUT (ADOPT dev-only).
- **Prereqs:** Ticket 003 harness landing (parallel-safe).
- **Gates:** headless CI green incl. deliberate-failure checks; export
  exclusion evidence.
- **Out of scope:** replacing scenario tests with GUT; runtime test shipping.

Ranking rationale: MT-1 first because every world system consumes its
outputs and it is licence-clean/offline; MT-2 next because M2 gates all
native risk; MT-3 before MT-4/5 because lane truth must precede both
geometry and agents; MT-7 is ranked last by *dependency leverage* (it is
parallel-safe and additive), not by importance to M1.

## 4. Explicit no-go conditions (any one stops its integration)

- NG-1: No written Traffic Sim licence ⇒ no extraction/copying, full stop.
  (Reference/reading only; MT-3 converts to custom agents.)
- NG-2: Candidate cannot build/run at Godot API 4.7 on PC **and** arm64
  Android in the spike ⇒ no runtime adoption (offline/reference roles only,
  if licensed).
- NG-3: Geometry/sim disagreement with the §4.1 graph on fixtures ⇒ that
  candidate is not adopted for that role, regardless of demo quality.
- NG-4: Handedness cannot be switched behind one tested flag (sim spike) ⇒
  EXTRACT fails; do not ship a right-hand core with flipped signs.
- NG-5: A shipped component's notices/provenance cannot be completed ⇒
  component (or dataset) does not ship (M8 gate, applied earlier if known).
- NG-6: Low-preset incoherence or thermal failure on the minimum device
  attributable to a candidate ⇒ candidate dropped for that tier/platform;
  tiers are not papered over in M7 (Roadmap M2 gate principle).

## 5. Parallelism summary

Parallel-safe now/alongside M1: MT-7 (GUT pin), G-LIC enquiry, MT-1 design
(provenance-first), S2/S3 *preparation* (build recipes) — execution waits for
M2 devices. Strictly sequential: MT-1 schema → MT-3/MT-4 spikes → MT-5/MT-6
production. Nothing in M5–M8 depends on a candidate that has not passed its
gate by M4.
