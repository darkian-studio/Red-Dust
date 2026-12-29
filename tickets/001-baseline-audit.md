# Ticket 001 — Baseline qualification and architecture audit

**Status:** Ready  
**Priority:** Critical  
**Type:** Audit only  
**Target:** Current repository baseline  
**Project:** Red Dust

## Objective

Establish exactly what the current repository contains, how well it works, what it can realistically serve as the foundation for, and what must change before substantial Red Dust development begins.

The repository currently contains an OpenCity-derived Godot project. Treat the checked-in code as an existing candidate baseline, not as an approved long-term architecture. The purpose of this ticket is to qualify or reject that baseline with evidence.

Do not begin Harare world implementation, visual redesign, gameplay expansion, refactoring or feature development in this ticket.

## Product direction to evaluate against

Red Dust is intended to become a geographically authentic, open-world game set in Zimbabwe, beginning with Harare and its surrounding areas. The intended scope is substantially broader than a driving demo: the long-term game direction includes on-foot traversal, vehicles, traffic, pedestrians, interactions, missions and a living open world.

The target is PC and Android, subject to the platform feasibility assessment in this audit. Do not assume that a feature working on desktop will work acceptably on Android.

Graphics must scale across hardware tiers. The lowest preset must remain visually coherent and pleasing; higher presets should add fidelity rather than repair an ugly low preset. Scaling should preferentially reduce expensive detail such as texture resolution, vegetation density/complexity, reflection quality, shadow distance and particle density without changing the world's visual identity or core simulation behaviour.

Do not promise a specific frame rate based on RAM capacity alone. CPU, GPU, memory bandwidth, thermal behaviour, renderer support, scene complexity and asset budgets all matter.

## Required investigation

### 1. Repository and provenance

- Inspect every tracked source, scene, shader, asset, project configuration and existing test/helper script.
- Identify the exact upstream project/revision from repository evidence where possible. Do not guess an upstream commit or claim a clean fork relationship without evidence.
- Identify local modifications, missing upstream files, generated/imported files and repository-specific changes.
- Audit the root MIT licence and all third-party assets individually. Confirm that required licence notices and redistribution conditions are preserved.
- Identify any asset or code whose provenance or licence cannot be established from checked-in evidence.
- Check whether README claims match the actual code and scenes.

### 2. Architecture and implementation quality

Map the current systems and their dependencies, including:
- player controller and animation;
- vehicle scenes, physics and vehicle interaction;
- camera and input handling;
- procedural city generation;
- traffic routing and intersection behaviour;
- pedestrian movement and avoidance;
- world composition, lighting and shaders;
- HUD, debug capture and automated test helpers.

For each system, report:
- relevant files and entry points;
- current implementation approach;
- coupling and extension points;
- known correctness risks or technical debt;
- whether it is reusable, needs targeted refactoring, or should be replaced.

Inspect the actual implementation. Do not infer system quality from README descriptions alone.

### 3. Engine and platform feasibility

- Determine the exact Godot version and renderer configuration required by the project.
- Establish whether the project can be imported and parsed headlessly with the available environment. If the required engine is unavailable, record that as an environment limitation rather than claiming success.
- Assess desktop export feasibility and Android export feasibility separately.
- Identify renderer compatibility risks, input/UI work required for touch, mobile thermal and memory risks, asset-loading implications, and any platform-specific dependencies.
- Determine whether the current project structure can support a shared world/gameplay codebase across PC and Android.
- Do not switch engines in this ticket. Give an evidence-based recommendation on whether Godot is a defensible foundation for the stated target.

### 4. Existing baseline verification

Run the checks documented in README and any additional safe, relevant checks available in the environment. At minimum, investigate:
- project import/parse;
- headless startup or the documented screenshot test;
- documented walk, drive, boost and fly test modes, where executable in the environment;
- script/parser errors and missing resources.

Record exact commands, environment/tool versions, exit codes and meaningful output. Separate checks that passed from checks that could not run. Do not fabricate screenshots or runtime evidence.

### 5. World-building and Harare conversion readiness

Evaluate the existing procedural city system as a foundation for a geographically accurate Harare world.

Address:
- how roads, intersections, blocks, terrain and building footprints are currently represented;
- whether the current procedural layout can be replaced or driven by real geographic data;
- what data pipeline would be needed for OpenStreetMap road/building data and terrain/elevation;
- coordinate systems, scale, origin, projection and world partition/streaming concerns;
- how to preserve geographic layout while generating or authoring believable Zimbabwean building facades, materials, vegetation and street furniture;
- licensing/attribution implications for geographic datasets and imagery.

Be explicit about the difference between accurate road/building footprints and visually authentic architecture. OSM data alone does not provide detailed building facades or interiors.

### 6. Rendering and performance readiness

Assess the current renderer, materials, shaders, geometry, draw calls, lighting, shadows, vegetation, reflections, LOD and occlusion strategy.

Propose a scalable rendering approach that:
- preserves a pleasing low preset;
- adds quality progressively at higher presets;
- supports different PC and Android hardware tiers;
- uses LOD, visibility/occlusion and world streaming where justified;
- avoids needlessly reducing gameplay/simulation correctness when graphics settings are lowered.

Do not invent performance numbers. Identify what must be profiled on actual target devices and propose a reproducible benchmark scene/protocol.

## Deliverables

Create the following documents:

1. `docs/audits/BASELINE_AUDIT.md`
   - Full findings for sections 1–6.
   - Evidence-linked file paths and concrete observations.
   - A clear distinction between verified facts, reasoned inferences and unresolved questions.
   - A severity-ranked risk register.
   - A baseline verdict: **retain**, **retain with targeted changes**, or **reject**. Justify it.

2. `docs/ARCHITECTURE.md`
   - A proposed target architecture based on the audit.
   - Identify stable systems to preserve, boundaries to introduce, and systems to replace.
   - Cover world data, rendering, simulation, vehicles, AI, gameplay, platform/input and persistence.
   - Keep it an architecture proposal, not a premature implementation.

3. `ROADMAP.md`
   - A dependency-ordered development roadmap from qualified baseline to the first meaningful Red Dust playable release.
   - Each milestone must have concrete acceptance criteria and verification evidence.
   - Separate foundational engineering, Harare world construction, visual quality, gameplay systems and platform readiness.
   - Do not label work complete unless it is already present and verified.
   - Do not turn this roadmap into an arbitrary list of features. Explain dependencies and sequencing.

4. Update `README.md`
   - Rebrand the project as Red Dust.
   - Describe the current repository honestly as the existing prototype/baseline, not as a completed Zimbabwe open-world game.
   - Preserve useful existing run instructions and controls, correcting claims only where source inspection shows they are inaccurate.
   - Link to the audit, architecture and roadmap.

## Constraints

- Audit only. No feature implementation, engine migration, broad refactor, new gameplay, Harare map generation or visual overhaul.
- Do not add large assets or external datasets.
- Do not use web search or external research. This run is headless; use repository evidence and known technical knowledge. If current external facts are essential, mark them for later verification rather than guessing.
- Do not add unsupported licence or attribution claims.
- Preserve the current project in a runnable state.
- Do not delete existing tests or debug helpers.
- Do not claim Android or PC support merely because Godot theoretically supports those platforms.

## Acceptance criteria

- [ ] All tracked project files and assets have been inventoried and relevant systems inspected.
- [ ] Licence and asset provenance findings are documented without unsupported assumptions.
- [ ] Architecture findings reference actual files and implementation details.
- [ ] Platform feasibility is assessed separately for PC and Android.
- [ ] Existing verification commands are attempted where possible and results are recorded accurately.
- [ ] Harare geographic-data conversion requirements and licensing questions are identified.
- [ ] Scalable rendering strategy and real-device profiling requirements are documented.
- [ ] Baseline verdict is explicit and evidence-based.
- [ ] Target architecture and dependency-ordered roadmap are documented.
- [ ] README accurately identifies Red Dust and the current baseline.
- [ ] No gameplay or rendering implementation has been added as part of this audit.
- [ ] The complete diff has been reviewed and the project remains as intact as the available verification permits.

## Completion report

At the end of the audit document, provide a concise decision summary:
- baseline verdict;
- strongest reasons to retain or reject it;
- top five risks;
- recommended next ticket;
- verification that remains outstanding and why.
