# Ticket 008 — Harare Traversal, Vehicle Roster and Locomotion Completion

## Mission

Complete the first coherent on-foot and vehicle-traversal layer on the real Harare runtime world delivered by Ticket 007. The player must move through the streamed Harare environment with reliable locomotion, and the initial vehicle roster must provide distinct, safely enterable and drivable vehicle categories rather than treating every vehicle as the same generic body.

This ticket advances M5 in the root roadmap. It is a substantial implementation ticket, not a request to create a queue of smaller tickets. Complete the defined scope as far as the repository and CI environment permit. If a sub-area is genuinely blocked, finish other unblocked work and document the exact blocker.

## Authoritative context

Read in full before editing:

- `ROADMAP.md`, `README.md`, and `AGENTS.md` if present.
- `docs/audits/BASELINE_AUDIT.md`, `docs/audits/M1_ENGINEERING_FOUNDATION.md`, `docs/audits/M2_PLATFORM_QUALIFICATION.md`.
- `docs/world-data/SCHEMA.md`.
- `docs/world-runtime/ARCHITECTURE.md`, `docs/world-runtime/STREAMING.md`, `docs/world-runtime/VALIDATION_REPORT.md`.
- Ticket 007 and its implementation report.
- Existing player, vehicle, camera, HUD, input, touch-control and gameplay tests.

Inspect current source and assets directly. Establish the current build/test baseline before changing code. Do not assume the roadmap's descriptions remain exact if the source has evolved.

## Scope boundary and dependencies

M4a–M4c are complete: the production scene uses the Harare package, runtime terrain/roads/buildings and collision exist, tile streaming works, and player/vehicle traversal across a tile boundary has been verified.

M4d (C++ RDTE graph-agent integration) is separate and is **not part of this ticket**. RDTE is being developed independently. Do not wait for it, vendor it, clone it into this repository, invent an interim traffic simulator, or create a duplicate GDScript traffic system. Keep ambient traffic/pedestrian spawners disabled unless they already have a valid geographic implementation.

This ticket does not depend on closing M2 renderer/device qualification. Preserve renderer flexibility and Low/Medium/High quality settings. Do not claim final performance or minimum-device qualification.

## 1. Baseline and asset audit

- Inspect the player controller, animation tree/state machine, imported GLB animation names, vehicle controller, camera, spawn/exit logic, HUD prompts, InputMap, touch controls and related tests.
- Inventory available character and vehicle assets, including licences/attributions and actual imported node/mesh/animation structure.
- Verify animation names against Godot's imported resources, not only raw GLB names or filenames.
- Identify reusable code and behavioural contracts. Preserve established control feel unless a measured or reproducible defect justifies a change.
- Record starting build/test state and distinguish pre-existing failures from regressions.

Do not download assets or perform external research in headless execution. Use repository assets. If a required category has no suitable model, create a clearly labelled, visually coherent lightweight placeholder using existing assets or procedural geometry. Do not represent placeholders as authentic local models.

## 2. Player locomotion completion

Deliver a robust on-foot locomotion state system using existing character and animation assets.

- Audit and implement available states: idle, walk, jog/run, sprint, jump/fall/land, and existing interaction/combat animation only where the game actually uses it.
- Drive animation from actual movement state and velocity, not merely button state. Handle acceleration, deceleration, direction changes, airborne state and landing without stale or flickering animations.
- Use blending where supported and appropriate; do not introduce a complex framework if the existing AnimationTree/state machine suffices.
- Keep animation orientation consistent with movement direction and camera-relative controls.
- Handle input release, interrupted movement, respawn, vehicle entry/exit and tile/scene transitions without stale animation state.
- Ensure collision, floor detection, slopes and uneven Harare terrain do not cause false airborne states.
- Preserve InputMap actions, desktop controls and touch compatibility.
- Trim unused GLB clips/tracks only if the import pipeline supports a reproducible, non-destructive reduction and the result is verified. Do not destroy source assets or remove referenced clips.
- Record before/after asset size or import/load impact only if measured repeatably. Otherwise document why assets were left intact.

Tests must assert meaningful state transitions, including idle→walk, walk→run/sprint, release→idle, jump/fall→land, direction reversal, respawn/reset and vehicle entry/exit cleanup. Avoid arbitrary sleeps.

## 3. Initial vehicle roster

Deliver a coherent initial roster:

- Sedan / ordinary passenger car.
- Pickup / bakkie.
- Kombi-class minibus.
- Heavy truck.

Use existing assets where available. If fewer than four suitable assets exist, adapt existing assets only where categories remain distinguishable; otherwise create lightweight procedural placeholder bodies with category-appropriate proportions and collision proxies. Do not spend this ticket on detailed exterior modelling, interiors, branding or high-poly assets.

Each category must have explicit data/configuration rather than scattered class-name conditionals. At minimum define and validate:

- Stable vehicle type ID and display name/category.
- Visual scene/resource reference.
- Collision proxy dimensions/shape.
- Mass or equivalent handling parameter where used by current physics.
- Acceleration, braking, steering and speed characteristics.
- Driver/seat anchor and entry/exit placement parameters.
- Required camera offsets/visibility adjustments.

Keep tuning within the existing vehicle controller architecture unless a small refactor is necessary. Avoid four unrelated controllers. Preserve the existing car's handling as a regression baseline. Categories must be meaningfully differentiated and testable: a heavy truck must not accelerate and steer like a sedan, and a pickup must not simply be a renamed sedan. Document units and assumptions; do not claim real-world calibration without empirical sources.

## 4. Safe entry, exit and driver presentation

Strengthen entry/exit for every roster category.

- Use explicit seat/driver anchors rather than one global hard-coded offset.
- Entry selects a valid nearby vehicle and attaches/places the player at the correct driver position.
- Validate blocked/inaccessible geometry where the current interaction system reasonably permits.
- Exit tests candidate positions against terrain, buildings, road/vehicle collision and nearby obstacles; reject embedded or unsafe positions.
- Respect vehicle heading and Zimbabwean left-hand driver-side placement. Do not mirror vehicles or invert road geometry.
- Handle vehicle motion during entry/exit safely; avoid placing the player inside moving geometry or leaving a detached character inside the body.
- Keep camera transitions stable for each category and avoid clipping into vehicles, buildings or terrain.
- Prevent simultaneous control of the vehicle and on-foot character.
- Keep prompts/state correct when the target changes, streams out, is freed or becomes unavailable.
- Verify respawn, scene reload and tile unload/reload state cleanup.

Do not add full interiors, passenger seating, vehicle damage, doors, traffic AI or complex animations unless already supported and necessary.

## 5. Harare traversal feel and world interaction

- Walk, jog and sprint across uneven terrain and through building/road areas without falling through, snagging on routine geometry or being launched by seams.
- Drive each roster category on the generated road network, including curves, junctions, one-way segments, roundabouts and tile boundaries where reachable in the slice.
- Preserve left-hand lane placement; no wrong-way spawn or traversal caused by controls.
- Inspect terrain/road/building contact for traversal defects. Fix reproducible runtime implementation defects without mutating source geographic data to hide collision/rendering problems.
- Review camera follow distance, height, FOV and collision for on-foot and each vehicle category. Use per-category offsets only where necessary.
- Tune movement speeds, acceleration response and camera parameters using the existing benchmark/test harness where practical. Document chosen values and what was measured.
- Keep production spawn/respawn valid. Spawn each vehicle at documented, collision-safe locations with legal road access.
- Verify movement across a streamed tile boundary without losing player/vehicle state as tiles load/unload.

Do not invent city-scale ambient traffic. This ticket is player traversal and controllable vehicles, not population simulation.

## 6. UI and input integration

- Provide accurate contextual enter/exit prompts for keyboard/mouse and touch.
- Preserve existing InputMap actions; do not reintroduce direct key polling.
- Touch interaction must invoke the same gameplay actions and state transitions as desktop input.
- Prompts must reflect interaction range, current player state, vehicle availability and any existing obstruction/line-of-sight rules.
- Reuse the existing HUD architecture; do not add a large UI framework.
- Verify safe-area and viewport scaling are not regressed.

## 7. Automated verification and evidence

Add or extend GUT and headless assertion tests for:

- Locomotion transitions and animation resource resolution.
- Vehicle configuration validation and category differentiation.
- Safe entry/exit for every category, including obstructed exit candidates.
- Driver-side/seat-anchor correctness under LHT.
- No simultaneous player and vehicle control.
- Respawn and cleanup behaviour.
- Camera mode/offset transitions.
- Harare terrain traversal and road driving.
- Cross-tile traversal with player/vehicle state preserved.
- Existing world runtime, streaming, drive, walk, boost, fly, quality and typed-contract regressions.

Where full physics/animation verification cannot run headlessly, create the strongest deterministic test possible and identify what still needs physical/manual inspection. Do not mark visual or device-only acceptance as passed based on static inspection.

Capture screenshots from the actual production Harare scene showing:
- On-foot player in the real world.
- Each available vehicle category in the world.
- At least one vehicle with the player in driver position, if the rendering path supports it.

Screenshots must come from the real production scene and must not be fabricated or composited to imply untested functionality.

Run the full existing validation suite and GUT tests. Run release-export smoke tests where current CI supports them. Report exact commands, versions, pass/fail counts and unavailable checks.

## 8. Documentation and roadmap

Create `docs/gameplay/TRAVERSAL_AND_VEHICLES.md` documenting:

- Locomotion states and transition rules.
- Vehicle roster and configuration schema.
- Handling parameter units and assumptions.
- Entry/exit and driver-anchor policy for LHT.
- Camera behaviour and category-specific tuning.
- Known limitations and manual/device checks still required.

Update relevant docs only where necessary. Update `ROADMAP.md` in the same change:

- Link this ticket under M5.
- Mark only M5 items actually implemented and verified.
- Record test and screenshot evidence.
- Keep M2 renderer/device qualification open.
- Keep M4d RDTE integration and pedestrian navigation open.
- Do not mark M5 complete if any required category or acceptance condition remains unverified.
- Do not change dependency meaning or claim RDTE is ready.

## Acceptance criteria

1. Production Harare world uses the completed locomotion system with verified animation resources and robust state transitions.
2. Sedan, pickup/bakkie, kombi-class minibus and heavy-truck categories exist with distinct, validated configurations and collision proxies. Any placeholders are clearly labelled and usable.
3. Every category supports safe entry, driver placement, exit and camera transitions, with Zimbabwean left-hand driver-side placement.
4. Every category can be driven on the real Harare road network; at least one deterministic test crosses a streamed tile boundary.
5. Desktop controls and touch integration remain functional through existing InputMap actions.
6. New automated tests cover the behaviour and all existing regression suites pass.
7. Documentation, production screenshots and ROADMAP evidence accurately reflect what was verified.

If a visual-only or physical-device condition cannot be proven in CI, leave it explicitly open rather than weakening acceptance criteria.

## Explicit non-goals

- RDTE C++ engine integration or a temporary duplicate traffic simulator.
- Ambient vehicle/pedestrian traffic AI.
- Full pedestrian navigation or inferred sidewalk network.
- Missions, objectives, savegames or persistence.
- Detailed vehicle interiors, passengers, damage, tuning garages or customisation.
- Final art direction, high-fidelity vehicle models, vegetation and facade authoring.
- Renderer/minimum-device decision or final performance claims.
- Replacing the existing engine or world-data pipeline.

## Repository execution rules

- The repository is the source of truth. Read `AGENTS.md` if present and follow repository conventions.
- Do not web-search or fetch external assets in headless CI.
- Do not change remotes, rewrite history, store secrets or commit temporary OpenCode configuration.
- Create local Git checkpoint commits for coherent, independently validated work; the workflow publishes them periodically and at completion.
- Keep the working tree buildable and tests meaningful at each checkpoint.
- Do not weaken/remove tests, fake screenshots, fabricate measurements or claim unrun checks.
- Review the complete diff and remove accidental generated files, caches and build outputs.
- Preserve existing M0–M4 evidence and unrelated functionality.

Begin with the source/asset audit and baseline verification, then implement the M5 traversal scope as far as the available repository and CI environment permit.
