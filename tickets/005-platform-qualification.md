# Ticket 005 — M1 Closure + M2 Platform and Native-Candidate Qualification

**Target:** Godot 4.7, PC + Android, one shared gameplay codebase  
**Milestones:** close the two remaining M1 gates; execute M2 platform/renderer qualification and the M2 OSS spikes  
**Execution model:** one mega-ticket, implemented by OpenCode. The agent must work in staged checkpoints, preserve evidence, and leave the repository in a reproducible state.  
**Scope rule:** this ticket qualifies platform choices; it does **not** begin Harare world construction or production integration of Terrain3D / Traffic Sim.

Read these first and treat them as the current source of truth:

- `ROADMAP.md`
- `docs/ARCHITECTURE.md`
- `docs/audits/BASELINE_AUDIT.md`
- `docs/audits/M0_BASELINE_VERIFICATION.md`
- `docs/audits/M1_ENGINEERING_FOUNDATION.md`
- `docs/audits/OSS_LANDSCAPE.md`
- `docs/OSS_ADOPTION_ARCHITECTURE.md`
- `docs/OSS_INTEGRATION_ROADMAP.md`
- `tickets/003-engineering-foundation.md`
- `tickets/004-oss-landscape-and-adoption-architecture.md`
- `.github/workflows/validate.yml`
- `.github/workflows/opencode.yml`

The repository's MIT licence is the working assumption for Red Dust itself. Do not reopen the already-waived upstream provenance investigation. Third-party code and geographic datasets retain their own licence requirements.

---

## 0. Operating rules

1. **Audit the actual current tree before editing.** Ticket 003 and Ticket 004 may have been merged through separate mirror runs. Do not assume the ticket descriptions or earlier summaries perfectly match current files.
2. **Keep Godot 4.7.** Do not upgrade or downgrade the engine to make an addon build.
3. **No web search, browser, or external research tools.** This is a headless repository task. Use repository evidence and upstream Git clones only where a specific OSS spike below permits it. Record unavailable network/source access exactly.
4. **No fabricated evidence.** Distinguish:
   - source/configuration inspected;
   - command executed locally;
   - hosted CI execution;
   - export produced;
   - export booted;
   - physical-device measurement.
   One category never substitutes for another.
5. **Do not commit or push.** The OpenCode workflow owns publication.
6. **Do not weaken or delete existing tests to make the pipeline green.** Preserve Ticket 003's scenario assertions and deliberate-negative-test behaviour.
7. **No unrelated refactoring or visual redesign.** Preserve the current Medium visual baseline and gameplay physics unless a measured platform incompatibility requires a narrowly scoped change.
8. **Keep native dependencies out of the shipped project until their gates pass.** Terrain3D and Traffic Sim are qualification candidates, not assumed dependencies.
9. **Use reversible boundaries.** Red Dust owns its platform configuration, renderer policy, input/touch actions, test contracts, and future terrain/simulation interfaces.
10. **Record blockers instead of guessing.** If a physical device, Android SDK component, export template, GPU, credential, or permission is unavailable, implement everything that can be proven and mark the corresponding gate OPEN.

## 1. Checkpoint A — Close M1 with hosted and export evidence

Ticket 003 is currently recorded as partial. Five of seven work items are implemented. The two remaining gates are a green hosted validation run and a real release-export smoke test. Close both.

### A1. Hosted validation workflow

- Inspect `.github/workflows/validate.yml` and run it through the normal GitHub Actions workflow path after the changes in this ticket are published by the workflow.
- Verify that the hosted run actually executes:
  - Godot 4.7 version verification;
  - clean headless import;
  - animation and material probes;
  - `--walk`, `--drive`, `--boost`, `--fly`, contract and quality checks;
  - deliberate negative test, which must fail as expected and be interpreted by the workflow as a successful negative-test check;
  - benchmark smoke test;
  - report/log artifact upload.
- Do not report hosted CI as green based on a local execution or YAML inspection.
- If the workflow cannot trigger itself in the same run, provide the exact post-merge dispatch/push trigger and leave the hosted gate open until its run is observed.

### A2. Release export smoke

- Provision the exact Godot 4.7 export templates matching the pinned engine build. Verify the archive/version/hash where the source provides a verifiable checksum; do not invent one.
- Produce at least one **actual release export** for a supported desktop target and one Android release/debug-installable export suitable for the M2 tests. Do not call a project parse or export-preset inspection an export.
- Verify the DevCapture release gate in the produced desktop release export:
  - normal project starts;
  - gameplay scene loads;
  - DevCapture/F12 and command-line capture functionality are absent or inert;
  - no debug harness singleton or test-only behaviour remains active.
- For Android, verify that the APK installs and launches on an emulator or physical device. Emulator evidence is build/smoke evidence only, not physical-device performance evidence.
- Preserve debug export functionality where intended.
- If a boot test cannot run headlessly due to renderer/display requirements, use the same proven Xvfb/software-renderer setup where applicable and separately state what that does not prove.
- Add automated export smoke coverage to CI where reliable. Do not turn a flaky emulator boot into a false green gate.

### A3. GUT adoption — additive, dev-only

Ticket 004 recommends GUT as an additive unit-test layer, not a replacement for the scenario harness.

- Pin the exact inspected Godot 4.7 branch commit:
  `aeb5d4f3f7f0a6c9b5e178876d6c99b791fda605` (GUT `godot_4_7` line, v9.7.1).
- Inspect the pinned source and its licence before adding it. Do not use the mutable branch head as the dependency pin.
- Integrate it as an editor/developer test addon only. No GUT runtime dependency in shipped builds.
- Add focused unit tests for the M1 contracts and quality configuration where those tests provide value beyond existing scenario tests. At minimum cover:
  - vehicle contract conformance and safe typed access;
  - quality preset application/readback and restoration;
  - any contract invariants introduced or corrected during this ticket.
- Keep the existing scenario harness as end-to-end behaviour coverage. Do not rewrite all scenario tests in GUT.
- Run GUT headlessly in CI, with a non-zero process result when a test fails.
- Verify the GUT addon and its test scenes/scripts are absent from actual release exports. Use export contents inspection plus runtime evidence where possible.
- Record the pinned commit, licence, installation method, test count, pass/fail output, and release-exclusion proof in the third-party register/audit.

**Checkpoint A acceptance:** M1 may be marked complete only when hosted validation is green and a real release export has been produced and smoke-tested. GUT must be integrated and tested, or a precise technical blocker and a justified revised verdict must be recorded. Do not silently waive any of these requirements.

---

## 2. Checkpoint B — Platform export foundation

### B1. Export targets

Create reproducible Godot 4.7 export presets and documented build commands for:

- Windows desktop (x86_64);
- Linux desktop (x86_64);
- Android arm64 (APK for local/device testing; AAB only if the toolchain and release path are properly configured).

Do not add signing secrets or commit signing credentials. Debug signing is acceptable for test APKs. Do not claim Play Store readiness.

For every preset:

- pin and verify the matching Godot export templates;
- record required SDK/NDK/JDK versions and environment variables;
- make the build fail clearly when a required tool is absent;
- ensure generated binaries and caches are not accidentally committed;
- upload build artifacts from CI with clear target, renderer, build type and commit metadata;
- document exact clean-machine build commands.

Android must use arm64 as the primary qualification ABI. Do not add arm32 unless a demonstrated target requirement justifies it.

### B2. Shared-codebase integrity

- The same gameplay scenes and gameplay scripts must be used on PC and Android.
- Platform differences belong in export configuration, input presentation, renderer configuration and narrowly scoped platform adapters.
- Do not create separate Android gameplay implementations.
- Ensure project startup and the existing walk/drive scenarios still work after platform/export configuration changes.
- Record any platform-specific code and justify why it cannot be handled through Godot's existing APIs/configuration.

### B3. Renderer matrix

Evaluate all three Godot 4.7 rendering methods:

- Forward+;
- Mobile;
- Compatibility.

Test the existing baseline scene first, then the Terrain3D candidate only if its build succeeds. Do not infer Android support from desktop software rendering.

For each available real test device and renderer, record:

- device model and SoC;
- GPU and driver/API;
- Android/desktop OS version;
- RAM and display resolution;
- Godot exact build;
- renderer and relevant rendering settings;
- export type and build commit;
- average and p95 frame time, FPS distribution, and frame-time samples;
- CPU/GPU utilisation if reliable tooling exposes it;
- draw calls/primitives where available;
- process memory/PSS and peak memory;
- load/startup time and visible hitches;
- sustained performance after 10–15 minutes, including thermal/frequency behaviour where measurable;
- visual defects, missing features, shader/material incompatibilities and crash logs.

Use repeatable routes, fixed camera/vehicle, warm-up and a defined sampling window. Keep startup/import time separate from steady-state performance. Save machine-readable raw data (CSV/JSON) and a human-readable report.

**Minimum device policy:** the target must include a real low-end Android phone in the intended minimum class, not just an emulator. Record its actual model/specification. Do not choose a more powerful device merely to obtain a pass. If the current available device is not representative, state that and leave the minimum-device decision open.

**PC policy:** use a real native Windows or Linux PC with an identified integrated GPU for the iGPU qualification. WSL software rendering, llvmpipe and CI virtual GPUs are not valid PC performance evidence. If the available PC cannot provide a genuine GPU measurement, build and smoke-test what is possible but leave the PC performance gate open.

Do not set arbitrary FPS targets before measuring. Recommend a minimum device floor and renderer based on actual sustained results and visual coherence. A low preset must preserve the intended art direction; it may reduce expensive fidelity features, not simulation correctness or the fundamental visual identity.

### B4. Low/Medium/High quality policy

Audit Ticket 003's `scripts/quality_presets.gd` and map each quality control to the selected renderer(s).

- Keep Medium aligned with the current visual baseline unless evidence demonstrates an incompatibility.
- Ensure unsupported renderer features degrade intentionally and predictably.
- Verify all preset values are applied, read back and restored correctly.
- Ensure quality changes do not alter physics, traffic logic, world scale, simulation tick, or gameplay rules.
- Add renderer-aware tests for settings that are not available on every renderer.
- Record which features are unavailable rather than pretending the same setting works identically everywhere.

---

## 3. Checkpoint C — Android touch and safe-area prototype

Deliver a working touch prototype, not just a UI mockup.

### C1. Input architecture

- Preserve the existing InputMap actions and keyboard/mouse controls.
- Add touch actions through InputMap or a thin input adapter; do not fork player/vehicle gameplay logic.
- Support on-foot movement, camera look, interact/enter/exit, vehicle steering, throttle, brake, and helicopter controls only if the helicopter remains in the supported gameplay scope. Do not let the helicopter expand the first-release scope.
- Ensure simultaneous controls work (e.g. steering + throttle, move + camera look).
- Handle touch cancellation, focus loss, pause/resume and orientation changes without stuck input.
- Prevent touch controls from swallowing unrelated UI or system gestures.

### C2. HUD

- Build responsive touch controls with clear separation between movement, camera look and contextual actions.
- Respect Android safe areas, notches, gesture navigation and different aspect ratios.
- Scale layout from viewport dimensions; avoid fixed desktop pixel coordinates.
- Keep controls usable on the actual minimum device.
- Include a clear contextual enter/exit action and visible indication of current control mode.
- Do not spend this ticket on a full settings menu, final art, iconography or cosmetic polish.

### C3. On-device acceptance flow

On a real Android device:

1. install and launch the exported APK;
2. walk forward/back/strafe and look around simultaneously;
3. approach and enter a vehicle;
4. steer, accelerate, brake and reverse;
5. exit safely and resume on-foot control;
6. pause/resume or background/foreground the app and verify no stuck inputs;
7. verify safe-area layout and legibility.

Capture device, build, renderer, screenshots/video where practical, logs, issues and exact pass/fail results. If the agent cannot physically perform this test, implement the prototype and provide a concise operator checklist; do not mark the device acceptance complete.

---

## 4. Checkpoint D — Terrain3D qualification spike (S2)

Candidate inspected in Ticket 004:

- Repository: `TokisanGames/Terrain3D`
- Discovery SHA: `2d1bf6272afee3fc11f05051eb8289544d6cf922`
- Relevant tag at audit time: `v1.1.0-stable`
- Ticket 004 found the inspected HEAD targeting Godot API 4.6, so Godot 4.7 compatibility is unknown.

### D1. Isolated build and compatibility

- Clone the exact discovery SHA into a temporary location outside the Red Dust repository.
- Inspect its current licence and build instructions.
- Attempt a Godot 4.7 build using the supported upstream process. Do not patch around API incompatibilities without recording the exact required changes.
- Test desktop and Android arm64 builds where toolchain permits.
- Do not vendor, submodule, copy or add Terrain3D to the Red Dust project during this qualification ticket.
- Record build commands, toolchain versions, compiler output, binary ABI, build time and failure details.
- If a different upstream commit is required for 4.7, record the exact commit and why; do not silently move the pin.

### D2. Minimal technical proof

If the build succeeds, create an isolated test project/fixture outside the production project that demonstrates:

- import or creation of a small heightfield tile;
- terrain rendering under each supported renderer;
- collision functioning on the terrain;
- a vehicle can drive over the terrain without collision gaps or pathological jitter;
- height queries can be exposed through a thin Red Dust-style adapter;
- Android texture-array and other documented mobile caveats are exercised on the real target device;
- memory and frame-time impact measured against the custom/baseline control scene.

This is a qualification fixture, not production integration. Do not redesign the existing city or start M3 tile streaming.

### D3. Verdict

Choose exactly one:

- **ADOPT candidate for a later integration ticket** — only if Godot 4.7, required PC and Android targets, collision, renderer and performance gates pass;
- **DEFER** — if evidence is incomplete or a non-fatal issue needs a bounded follow-up;
- **REJECT** — if the candidate fails a hard gate or creates unacceptable platform/performance/maintenance risk.

If rejected/deferred, specify the custom streamed-heightfield fallback and the exact evidence behind the decision. No candidate can be called adopted merely because its desktop demo runs.

---

## 5. Checkpoint E — Traffic Sim core build/licence feasibility (S3)

Candidate inspected in Ticket 004:

- Repository: `czoka/traffic-sim`
- Discovery SHA: `f99a90187989627326d4bc39767809f4918b1756`
- No root project licence was found in the audit. Only bundled third-party licences were found.
- Existing algorithms embed right-hand traffic assumptions and the core is 2D/y-down.

### E1. Licence gate

- Reinspect the exact pinned source tree and all relevant licence/notice files.
- Do not copy source, vendor, submodule, link, redistribute or incorporate Traffic Sim code into Red Dust unless a written permissive licence covering the required `core/` is present.
- The author must explicitly grant terms before any extraction work. Do not fabricate author contact or permission.
- If the repository still has no applicable licence and no written permission is present, mark G-LIC **BLOCKED** and stop all source adaptation/integration work.
- A non-distributed build-feasibility probe may be attempted in a temporary directory solely as allowed by Ticket 004; it does not grant a right to copy or ship code.

### E2. Build feasibility (only if permitted by E1)

- Build the Godot-independent `core/` at the exact discovery SHA in isolation.
- Determine whether a headless Android arm64 build is technically feasible with its existing dependencies.
- No editor/game application build is needed.
- Record toolchain, dependencies, build commands, output ABI, build errors and whether any dependency requires additional licensing.
- Do not create a Red Dust GDExtension or copy any source into the repository.

### E3. Handedness and adapter feasibility (source-level only unless E1 passes)

Inspect every relevant right-hand assumption, including:

- lane/profile ordering;
- yield-to-right and junction conflict resolution;
- lane-change bias;
- roundabout circulation;
- lane connector orientation;
- 2D y-down to Red Dust 3D coordinate mapping.

If E1 passes, implement a disposable isolated experiment proving whether handedness can be represented by one explicit graph-level flag and whether the core can consume a Red Dust-owned lane graph without owning a competing road topology. Use fixture cases for priority junction, signal junction, roundabout, zebra crossing and parking/bus stop behaviour.

If E1 does not pass, source-level findings may be documented but no adapted code or derivative is permitted. The fallback is a Red Dust-owned simulation core behind the same adapter contract.

### E4. Verdict

Choose exactly one:

- **ADOPT candidate for a later extraction ticket** — only if licence, Android build, left-hand fixture and adapter gates all pass;
- **DEFER** — if a specific permission or technical question remains genuinely pending;
- **REJECT** — if permission is denied, unavailable after the defined enquiry process, or a hard technical gate fails.

Do not import its editor, game, economy, city simulation or unrelated systems.

---

## 6. Checkpoint F — Platform decision and architecture

Produce an explicit decision record covering:

1. renderer choice for PC;
2. renderer choice for Android;
3. whether one shared renderer is viable or platform-specific renderers are necessary;
4. minimum Android device class and minimum PC GPU class;
5. Low/Medium/High defaults per platform;
6. texture, shadow, SSAO, glow, MSAA, resolution-scale and other relevant budgets;
7. memory budget and sustained frame-time target, derived from evidence;
8. Terrain3D verdict and fallback;
9. Traffic Sim verdict and fallback;
10. export toolchain and reproducibility;
11. touch input architecture and known limitations;
12. unsupported features and known risks;
13. exact open gates and next evidence needed.

Do not decide the minimum device from RAM alone. Consider GPU architecture/driver, memory bandwidth, CPU, storage, thermal envelope, resolution and sustained behaviour.

A platform can be technically exportable but not performance-qualified. State these as separate statuses.

---

## 7. Required deliverables

Create or update:

- `docs/audits/M2_PLATFORM_QUALIFICATION.md`
  - M1 closure evidence;
  - export/toolchain evidence;
  - renderer/device matrix;
  - touch prototype status;
  - Terrain3D S2 result;
  - Traffic Sim S3/G-LIC result;
  - explicit decision record and unresolved gates.
- `docs/benchmarks/M2_PLATFORM_MATRIX.md`
  - methodology, machine-readable raw data references, per-device/per-renderer results, sustained test results, visual observations.
- `docs/benchmarks/raw/`
  - CSV/JSON measurements and environment metadata; no fabricated or unlabelled synthetic measurements.
- `docs/THIRD_PARTY.md`
  - exact GUT pin/licence/use/exclusion evidence;
  - Terrain3D and Traffic Sim as candidates with verdict and discovery pin;
  - no entry labelled shipped/adopted unless actually integrated and released.
- `docs/ARCHITECTURE.md`
  - update only where a platform decision is supported by evidence; label any remaining proposal.
- `ROADMAP.md`
  - close M1 only when all M1 acceptance gates pass;
  - update M2 status and record which decisions are proven vs blocked;
  - do not mark M2 complete while any mandatory physical-device acceptance is open.
- `README.md`
  - update only if verified controls, export commands or supported targets change.
- `project.godot`, export presets, CI workflows and input/HUD scripts as needed to deliver the above.

Keep test fixtures and downloaded third-party source outside the production project unless GUT is the approved dev-only addon. Do not commit generated export binaries unless existing repository policy explicitly requires them; publish them as workflow artifacts.

---

## 8. Out of scope

- Harare GIS data acquisition or M3 geographic pipeline.
- GDAL/PROJ integration (M3).
- Lane graph production schema or road geometry implementation.
- Production Terrain3D integration, terrain streaming or world replacement.
- Traffic Sim extraction or production traffic/pedestrian implementation.
- Road Generator adoption (M3 graph-dependent S4).
- Building, road, vegetation or vehicle art production.
- Missions, economy, police, combat, save/load, audio or full settings UI.
- Large visual redesign or optimisation unrelated to measured platform constraints.
- Engine migration.
- Broad refactors of vehicle physics or gameplay.
- Claims of store readiness, production signing or Play Store compliance.

---

## 9. Final report and acceptance matrix

The final report must contain a table with one row per gate and columns:

- gate ID;
- required evidence;
- exact evidence produced;
- environment/device;
- result: PASS / FAIL / BLOCKED / NOT RUN;
- reason and next action.

Required gates:

- A1 hosted CI green;
- A2 desktop release export produced and booted with DevCapture excluded;
- A2 Android export produced, installed and launched;
- A3 GUT pinned, tests green and excluded from release;
- B1 Windows/Linux/Android export configuration and reproducible build commands;
- B3 real Android renderer matrix and sustained test;
- B3 real iGPU-PC renderer matrix and sustained test;
- B4 quality presets validated per selected renderer;
- C touch flow on real Android;
- D Terrain3D Godot 4.7 desktop/Android build and fixture result;
- E Traffic Sim licence/build/handedness result;
- F final platform decision.

**M1 completion rule:** A1 and A2 must pass; A3 must pass or be explicitly recorded as a justified exception with the OSS verdict revisited. If hosted CI or a real release export is still missing, M1 remains partial.

**M2 completion rule:** export builds, renderer choice, minimum device classes, touch flow and all required physical-device evidence must pass. If the user must perform a physical-device test, provide exact APK artifact, install/run steps, test sequence and data-capture instructions, then leave the relevant gate BLOCKED pending that evidence. Do not infer success.

**No premature M3:** M2 must produce a renderer/device decision and a technically defensible terrain path before the Harare geographic pipeline is allowed to lock its runtime terrain assumptions.

The final agent summary must state:
- what changed;
- what passed and where;
- what failed or remains blocked;
- exact commit-independent test commands;
- export artifact names and checksums if generated;
- candidate verdicts and reasons;
- whether M1 is complete;
- whether M2 is complete;
- the next recommended mega-ticket, based only on the evidence.
