# Ticket 003 — M1 Engineering Foundation

**Roadmap milestone:** M1 — Engineering foundation: input, tests, quality skeleton  
**Depends on:** M0 (closed; see `docs/audits/M0_BASELINE_VERIFICATION.md`)  
**Target engine:** Godot 4.7 standard build; do not upgrade or downgrade.  
**Execution mode:** implementation ticket. Preserve existing gameplay behaviour.  
**Source of truth:** `ROADMAP.md` and this ticket.

## 1. Objective

Turn the qualified greybox baseline into a testable, input-abstracted and measurable engineering foundation. This milestone must make the current prototype easier to extend without changing its driving, on-foot or helicopter feel, and establish a benchmark that later world/renderer work can compare against.

Complete the seven M1 roadmap items:

1. InputMap migration.
2. Assertion-based capture tests with meaningful failure exit codes.
3. Release gating for developer capture functionality.
4. A headless Godot CI validation job.
5. Typed vehicle/game/camera contracts replacing current duck-typing.
6. Low/Medium/High quality-preset infrastructure.
7. Benchmark v1 on the existing 322 m map.

Do not start Harare world construction or the M2 platform/renderer decision in this ticket.

## 2. Required repository inspection

Before editing, inspect:

- `ROADMAP.md`, `docs/ARCHITECTURE.md`, `README.md`;
- `project.godot` and all scenes that instantiate or reference the relevant scripts;
- `scripts/player.gd`, `scripts/car.gd`, `scripts/heli.gd`, `scripts/game.gd`, `scripts/follow_camera.gd`, `scripts/dev_capture.gd`, `scripts/hud.gd`;
- `scenes/world.tscn` and vehicle/player scenes;
- existing workflows and tool scripts.

Trace every existing key poll and input event path before changing it. Search the full repository for hard-coded `KEY_*`, `InputEventKey`, and direct input polling so no relevant control path is missed. Identify how the current autoload is declared and how Godot 4.7 export feature tags/build configurations can exclude it from release exports. Verify mechanisms against the installed engine, not memory or guessed syntax.

## 3. Work items

### 3.1 InputMap migration

Replace direct keyboard polling and key-specific event handling in:

- `scripts/player.gd`
- `scripts/car.gd`
- `scripts/heli.gd`
- `scripts/game.gd`
- `scripts/follow_camera.gd`

with named InputMap actions. At minimum, define actions that represent the existing semantic controls: movement directions, run/boost, jump/brake/climb, descend, interact/enter-exit, punch, respawn, and mouse/cursor handling as appropriate. Choose clear names and document them.

Requirements:

- Preserve every existing keyboard binding and its semantics, including arrow-key alternatives where they currently exist.
- Preserve the current behaviour differences between on-foot, car/truck and helicopter controls. In particular, SHIFT means run on foot, boost in a powered vehicle, and descend in the helicopter; SPACE means jump, brake, and climb respectively.
- Do not add gamepad/touch support in M1.
- Avoid duplicating action definitions or binding logic across scripts.
- Migrate synthetic input in `dev_capture.gd` to the same InputMap actions. Tests must exercise the same action path as normal gameplay, not a separate hard-coded-key implementation.
- Update the README controls table only if action names or documented user-visible controls change. The physical controls should remain the same.

Acceptance evidence: inspect the final InputMap and source to show all prior controls are represented; run the existing capture scenarios after migration and demonstrate unchanged movement/vehicle behaviour.

### 3.2 Assertion-based test harness

Extend `scripts/dev_capture.gd` (or extract a small helper if that produces a cleaner design) so the existing `--walk`, `--drive`, `--boost`, and `--fly` modes make explicit assertions and return a non-zero process exit code when a required predicate fails.

Required test properties:

- **Walk:** player remains present and upright; forward movement occurs in the expected direction; measured displacement/speed is within a defensible range for the current test duration and configured movement speeds.
- **Drive:** the player enters the intended vehicle; the vehicle remains upright; forward movement occurs in the expected direction; speed/displacement is within a defensible range.
- **Boost:** same core checks as drive, plus the boost state/action is actually engaged during the test and produces the expected higher acceleration/speed behaviour relative to the non-boost path. Account for the existing stunt ramp; do not mistake the intentional airborne segment for a failure.
- **Fly:** the player enters the helicopter; the helicopter remains sufficiently upright for the existing flight model; forward and climb inputs produce movement in the expected directions; speed/displacement is within defensible bounds.

Do not merely assert that values are non-zero. Define explicit thresholds from the current implementation and observed M0 baseline, explain them in comments or the verification report, and avoid brittle exact floating-point equality. Assertions must detect missing player/vehicle/game nodes, failed vehicle entry, invalid active subject, no movement, wrong direction, upside-down state, and missing boost engagement where applicable.

Implementation requirements:

- Record initial and final positions (and any intermediate samples needed) so direction and displacement are measured, not inferred from a single log line.
- Ensure every test has a bounded timeout/watchdog and terminates.
- Ensure asynchronous screenshot capture cannot leave the process hanging or conceal a test failure.
- Aggregate failures and print actionable messages. Exit 0 only when all predicates for that test pass; otherwise exit non-zero.
- Preserve the existing human-readable log style and useful telemetry.
- Keep `--shot` as a smoke/capture mode; it must fail non-zero if the scene cannot be captured or the image cannot be saved.
- Do not change gameplay tuning merely to satisfy tests. If a test exposes a genuine defect, document it and make only the smallest behaviour-preserving correction required by the ticket.

**Deliberate negative test:** add a reproducible way to prove the assertion/exit path works. For example, a test-only command-line override that intentionally inverts one expected direction or forces one predicate to fail. Run it in CI/local verification and show the process exits non-zero. The override must be isolated to test mode and must not affect normal gameplay or release builds.

### 3.3 Release gating for developer capture

The `DevCapture` autoload and F12 screenshot/test functionality must not ship in release exports.

- Use a Godot 4.7-supported mechanism, such as an appropriate debug feature tag and conditional autoload configuration, after verifying exact behaviour.
- Keep the autoload and all current capture modes available in editor/debug builds and CI.
- Confirm release configuration does not instantiate the autoload and that F12 does not invoke capture in release.
- Do not delete or broadly restructure developer tooling.
- Document the chosen mechanism and how to run the debug test harness.

If the chosen mechanism cannot be verified with a real export in this environment, report that limitation explicitly and provide the strongest available engine-level configuration evidence. Do not claim a release export test passed when no export was produced.

### 3.4 Headless CI validation

Add a separate, ordinary project-validation workflow under `.github/workflows/`; do not modify or replace the reusable OpenCode ticket runner.

The new workflow must:

- Run on pull requests and pushes to the default branch (and support manual dispatch if useful).
- Provision the exact Godot 4.7 standard engine reproducibly; verify the exact version.
- Perform a clean headless import/parse.
- Run `scripts/tools/list_anims.gd` and `scripts/tools/list_mats.gd`.
- Run assertion-based `--walk`, `--drive`, `--boost`, and `--fly` tests using a supported rendering/display setup. The M0 report documents why screenshot-capable scenario runs require Xvfb/software Vulkan on a GPU-less runner; reuse that proven setup where needed.
- Run the deliberate negative assertion test and verify non-zero exit is observed as an expected test outcome (the workflow itself must still pass when the negative test behaves correctly).
- Fail the workflow on any unexpected test failure, import error, missing resource, or assertion failure.
- Cache only safe, reproducible dependencies if useful; do not cache generated project state in a way that hides clean-import failures.
- Upload concise logs/artifacts on failure (and useful benchmark/test reports on success).

Do not use web search or fetch during headless CI. Pin engine download/version and verify integrity using an available authoritative checksum/digest or a locally computed digest recorded in workflow logs; never invent a checksum.

The workflow must run on the repository where it is checked out. Do not hard-code the mirror or canonical repository owner. Keep the existing OpenCode workflow unchanged unless a demonstrable integration defect requires a minimal fix.

### 3.5 Typed vehicle/game/camera contracts

Replace the current duck-typed assumptions with explicit, statically checkable contracts while preserving existing behaviour.

Current examples include:

- `game.gd` treating every member of the `vehicle` group as if it has an `active` property and `get_speed_kmh()`;
- `game.gd` storing the active vehicle as a generic `RigidBody3D` and writing `active`;
- `follow_camera.gd` checking `"yaw" in cam` or accessing vehicle methods through loosely typed state (inspect the exact current source before implementation);
- HUD/camera consumers assuming all active subjects expose the same methods/properties.

Design a small Godot-idiomatic contract. A base script/class or a narrow set of typed interfaces/adapters is acceptable; GDScript does not need a fabricated language-level interface abstraction. The contract must explicitly represent the common operations and state required by game, camera and HUD code, while allowing the car/truck (`VehicleBody3D`) and helicopter (`RigidBody3D`) to retain their different physics implementations.

Requirements:

- Make the active controllable vehicle type explicit and statically checked at call sites.
- Make the active subject/camera target contract explicit, including speed access and any camera mode/orbit information actually required.
- Remove string/property duck-typing and unsafe assumptions from the touched game/camera/HUD paths.
- Keep parked vehicle activation/deactivation, nearest-vehicle selection, enter/exit, signals, speed display, camera follow and FOV behaviour intact.
- Do not introduce a new vehicle architecture framework or refactor unrelated systems.
- Add lightweight tests or assertions for car/truck and helicopter contract conformance where feasible.
- Preserve vehicle handling, acceleration, braking, steering, boost, helicopter movement, camera motion and enter/exit behaviour. No new gameplay features.

Document the resulting contract and any unavoidable Godot typing limitations.

### 3.6 Quality-preset skeleton

Add Low, Medium and High quality-setting groups, without performing a visual redesign or choosing the final renderer.

Required adjustable categories from the roadmap:

- resolution scale;
- MSAA;
- shadow settings;
- SSAO toggle;
- glow toggle.

Requirements:

- Today's current visual configuration is the starting **Medium** preset.
- Low, Medium and High must be explicit, named, deterministic configurations.
- Low must remain visually coherent; do not make it intentionally ugly or simply disable every effect. It is a baseline configuration, not the final Low art pass.
- Settings must be applied centrally and safely at runtime; avoid scattering preset conditionals through gameplay scripts.
- Keep physics tick, movement, vehicle handling, traffic/gameplay correctness and other simulation behaviour identical across presets.
- Provide a minimal way to select/apply presets for development and verify the active values. A full settings UI is out of scope.
- Handle unsupported renderer features gracefully without crashing or silently claiming unsupported features are active.
- Do not change the project-wide renderer in this ticket. Renderer selection and device-specific defaults belong to M2.
- Record the exact Godot 4.7 properties/settings used and how they map to each preset.

### 3.7 Benchmark v1 — existing 322 m map

Extend the developer harness with a deterministic benchmark mode and commit a baseline report/table. This is a measurement tool, not a performance optimisation pass.

Requirements:

- Use a fixed, reproducible drive route on the existing 322 m grid map. Fix or control the start state, vehicle, camera, route duration and sampling window. Do not rely on random traffic/pedestrian placement as the only source of reproducibility; either seed/control it or clearly isolate and document its variability.
- Warm up before collecting samples; separate startup/import time from steady-state runtime measurements.
- Capture frame-time samples and report at least average and p95 frame time. Include FPS distribution or equivalent summary, draw calls, and memory usage.
- Record Godot version, OS, CPU/GPU/renderer, resolution, quality preset, test duration, sample count, and whether rendering is hardware or software.
- Keep benchmark output machine-readable (CSV or JSON) as well as a concise Markdown summary/table committed under `docs/benchmarks/`.
- If a metric cannot be collected reliably from Godot 4.7 or the CI runner, state why and mark it unavailable; do not substitute estimates or fabricated values.
- Do not compare CI software-renderer FPS with real-device performance. The benchmark report must label environment and renderer clearly.
- Make the benchmark repeatable from a documented command. CI may run a smoke benchmark and upload its output; it must not overwrite the committed reference report automatically.
- Include at least one baseline run from the available CI environment. If a stable benchmark cannot be produced in CI, document the exact blocker and the command for a developer to produce the baseline locally. Do not mark the benchmark item complete without actual recorded metrics.

The benchmark is a baseline for future M2/M4/M7 work. Do not optimise the scene or tune quality settings to inflate its result.

## 4. Documentation and roadmap updates

- Update `ROADMAP.md` M1 checkboxes/status only for items genuinely implemented and verified. Do not mark M1 complete if any required item remains blocked or unverified.
- Update `docs/ARCHITECTURE.md` only where the implemented contracts/input/quality/benchmark structure materially differs from the proposal; retain proposal labels for unimplemented systems.
- Update README controls and developer verification instructions to match actual behaviour.
- Add `docs/audits/M1_ENGINEERING_FOUNDATION.md` documenting design decisions, exact commands, environment, test results (including deliberate negative test), release-gating evidence, quality mappings, benchmark metrics and limitations.
- Add `docs/benchmarks/BASELINE_V1.md` plus raw machine-readable benchmark output when the benchmark is successfully captured.
- Do not edit unrelated documentation or rewrite M2+ roadmap scope.

## 5. Explicitly out of scope

- Harare data ingestion, geographic projection, roads/buildings/terrain/tile generation.
- Replacing the current grid city.
- Left-hand traffic conversion, traffic/pedestrian AI redesign or streaming.
- Renderer selection, PC/Android export presets, Android touch controls or device feasibility claims.
- Visual redesign, authored Zimbabwean assets, LOD/occlusion/streaming or performance optimisation.
- New missions, UI, audio, persistence, economy or other gameplay features.
- Vehicle physics/tuning changes except a minimal correction required to preserve existing behaviour under the new input/contract implementation.
- Engine migration or dependency additions unrelated to M1.
- Licence/provenance investigation. The repository MIT licence remains the project's working assumption.

## 6. Acceptance criteria

M1 is complete only when all applicable criteria below are met with committed evidence:

- [ ] Every existing keyboard control is represented by InputMap actions; gameplay and synthetic tests use the same actions.
- [ ] Existing controls and behaviour are preserved across on-foot, car/truck and helicopter modes.
- [ ] `--walk`, `--drive`, `--boost`, and `--fly` have explicit assertions and exit 0 on success.
- [ ] Each test fails non-zero when a required predicate is deliberately broken; the negative test is executed and its result recorded.
- [ ] `--shot` reports capture/save failures with a non-zero exit.
- [ ] DevCapture/F12 functionality is excluded from release exports using a verified Godot 4.7 mechanism, while remaining available in debug/editor/CI.
- [ ] A separate CI workflow performs pinned Godot import, animation/material probes and assertion-based scenarios; the workflow is green.
- [ ] Vehicle/game/camera/HUD contracts are explicit and typed; current car/truck/helicopter behaviour remains intact.
- [ ] Low/Medium/High preset groups exist; Medium starts from today's look; preset changes do not alter simulation correctness or physics.
- [ ] Benchmark v1 uses a fixed drive route and records real frame-time average/p95, draw calls, memory and environment metadata, with unavailable metrics honestly identified.
- [ ] A reproducible benchmark command, Markdown report and machine-readable output are committed.
- [ ] `docs/audits/M1_ENGINEERING_FOUNDATION.md` contains actual verification evidence and remaining limitations.
- [ ] `ROADMAP.md`, README and architecture docs accurately distinguish completed work from proposals.
- [ ] `git diff --check` passes; no generated caches, accidental screenshots, secrets, weakened tests or unrelated changes are included.

If a criterion cannot be completed in the available environment, document the blocker and exact reproduction/verification path. Do not silently omit the work or mark M1 complete.

## 7. Final agent report

Report:

- M1 verdict: complete, partial, or blocked (and why);
- InputMap actions added and source paths migrated;
- assertion results for each scenario and the deliberate negative test;
- release-gating mechanism and whether an actual release export was verified;
- CI workflow name and run-relevant checks;
- typed contract design and affected scripts;
- Low/Medium/High settings and exact values;
- benchmark environment, metrics and paths to raw/report outputs;
- remaining blockers and exact changed files.

Do not commit or push; the workflow handles publication.
