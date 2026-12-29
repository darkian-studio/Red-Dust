# Ticket 004 — Red Dust Open-Source Systems Landscape & Adoption Architecture

**Track:** Cross-milestone engineering strategy  
**Depends on:** Ticket 001 baseline audit; M0 qualification. May run independently of Ticket 003, but must not modify its implementation scope.  
**Target engine:** Godot 4.7. Do not upgrade or downgrade the project engine.  
**Execution mode:** Research, repository inspection and architecture documentation only. No game implementation and no dependency integration.  
**Source of truth:** `ROADMAP.md`, `docs/ARCHITECTURE.md`, `docs/audits/BASELINE_AUDIT.md`, current project source, and this ticket.  
**Repository:** `darkian-studio/Red-Dust`

## 1. Objective

Produce a rigorous, repository-grounded open-source adoption plan for the entire intended Red Dust game.

Red Dust should reuse mature, proven open-source systems wherever doing so reduces implementation effort and the risk of introducing bugs that other projects have already encountered and fixed. Do not assume that a Godot addon is the only acceptable source: inspect standalone C/C++/Rust libraries, other engines' reusable subsystems, offline content tools, data converters, editors, asset pipelines and test frameworks where technically appropriate.

This is a **landscape and architecture ticket**, not an implementation ticket. Its purpose is to establish what we should adopt, adapt, extract, reject or defer before substantial subsystem implementation begins.

Do not artificially size work around a human developer's weeks or months. Red Dust uses autonomous coding agents. Organize the work around coherent capabilities, dependencies, verification boundaries and deliverables. Do not interpret this as permission to make an unreviewable pile of changes: every conclusion must be evidenced and every subsystem recommendation must have a clear integration boundary.

## 2. Non-negotiable constraints

- Preserve Godot 4.7 as the current engine baseline.
- Preserve the shared PC + Android target. Do not assume desktop compatibility implies Android compatibility.
- Preserve the intended Zimbabwean setting and left-hand traffic.
- Preserve the long-term ambition: a substantial living open world, not merely a driving demo.
- Do not lower the intended product scope because an OSS candidate has limitations. Record the gap and identify alternatives or a custom adapter.
- Do not recommend a dependency merely because it is popular, has many stars, looks impressive, or has a convenient demo.
- Do not implement, vendor, submodule, or add any candidate dependency in this ticket.
- Do not change gameplay code, project settings, engine version, export configuration, workflows, or existing ticket contents.
- Do not claim a candidate is compatible, maintained, licensed, performant or production-ready without evidence.
- No web search, browser tools, or external research tools in headless execution. For the seed repositories below, inspect upstream source by shallow Git clone where network access permits. If cloning is unavailable, record the exact failure and do not pretend to have inspected the source.
- Do not use unpinned `main` branch assumptions as integration recommendations. Record the inspected commit SHA and release/tag where available.
- Treat the repository's MIT licence as the project's working assumption, as already directed by the owner. Still inspect each proposed third-party dependency's actual licence and redistribution obligations. Geographic datasets, imagery, models, textures, sounds and other content have their own provenance/licensing requirements.
- Do not commit or push. The existing OpenCode workflow handles publication.

## 3. Required repository audit

Before researching candidates, inspect the current repository and establish an accurate subsystem inventory.

Read at minimum:

- `README.md`
- `ROADMAP.md`
- `docs/ARCHITECTURE.md`
- `docs/audits/BASELINE_AUDIT.md`
- `docs/audits/M0_BASELINE_VERIFICATION.md`
- `project.godot`
- `tickets/003-engineering-foundation.md`
- relevant scenes, scripts, shaders, asset directories, project configuration and workflows.

Inspect the actual code, not only documentation. Record what exists today, what is merely proposed, and what is absent. Reconcile contradictions between the roadmap, architecture proposal and implementation. Do not rewrite those documents to conceal inconsistencies; report them and propose precise corrections.

Create a subsystem inventory covering at least:

1. Engine, platform abstraction and build/export.
2. Geographic data acquisition, conversion, projection and provenance.
3. Terrain, elevation, water and world coordinate handling.
4. Road authoring, road geometry, intersections, lane topology and markings.
5. Building footprints, procedural buildings, facade/material authoring.
6. World partitioning, streaming, persistence and origin/precision management.
7. Static-world rendering, mesh merging, instancing, culling, LOD and impostors.
8. Vegetation, environmental scatter and biome/ecology representation.
9. Vehicle physics, vehicle controllers, suspension, steering and vehicle variety.
10. Traffic simulation, route planning, junction control, lane changes, parking and public transport.
11. Pedestrian simulation, navigation, crossings, local avoidance and schedules.
12. Player controller, character animation, camera and traversal.
13. Interaction framework, enter/exit, object state and world events.
14. Missions, objectives, scripting and game-state architecture.
15. UI, HUD, input, settings and accessibility.
16. Audio, ambience, vehicle audio and event systems.
17. Save/load, serialization, version migration and persistence.
18. Asset import, compression, optimisation and content validation.
19. Automated tests, deterministic simulation, replay, profiling and benchmarking.
20. Developer tools, world editors, debug visualisation and content pipelines.

For each subsystem, record:
- current implementation status: implemented / partial / absent / proposal only;
- current repository files and dependencies;
- intended capability from the roadmap;
- technical constraints and integration interfaces;
- whether an OSS solution is likely to provide material leverage;
- upstream dependencies and platform-sensitive areas.

## 4. OSS candidate discovery and source inspection

### 4.1 Seed repositories

These are starting points, not pre-approved choices. Inspect them and verify the current repository state, source, licence, release history, engine/API requirements, platform support and test coverage.

| Candidate | Repository | Initial area of interest |
|---|---|---|
| Traffic Sim | https://github.com/czoka/traffic-sim | C++ simulation core, road networks, junctions, vehicles, pedestrians, crossings, buses and deterministic tests |
| Terrain3D | https://github.com/TokisanGames/Terrain3D | Godot terrain rendering, clipmap LOD, terrain editing, foliage instancing, heightmap import |
| Godot Road Generator | https://github.com/TheDuckCow/godot-road-generator | Road geometry, procedural intersections, lane paths and road-following agents |
| Godotiles | https://github.com/ziv/godotiles | Geospatial terrain streaming, elevation, quadtree LOD and tile caching |
| Godot Heightmap Plugin | https://github.com/Zylann/godot_heightmap_plugin | Alternative terrain representation and heightmap workflows |

The seed list is intentionally small. Discover additional candidates from source references, dependency manifests, documented integrations, upstream projects and known project relationships. Search across the complete subsystem inventory; do not stop after evaluating the seed list.

### 4.2 Inspect source, not marketing claims

Where network access permits, clone candidates into a temporary directory outside the Red Dust repository. Prefer shallow, filtered clones and avoid building every project indiscriminately.

For each serious candidate:
- record canonical repository URL, default branch, inspected commit SHA, latest relevant release/tag and release date if available from repository metadata;
- inspect its licence file and any separate asset/data licences;
- inspect directory structure and identify the actual reusable subsystem;
- inspect build system, language, engine coupling, native extensions and external dependencies;
- inspect tests and CI workflows; identify what is actually tested;
- inspect open TODOs, documented limitations, compatibility notes and obvious maintenance signals available in the cloned repository;
- identify whether it is a complete application, an editor/tool, a reusable library, a plugin or a code sample;
- identify the likely extraction/adaptation boundary;
- record evidence paths and relevant symbols/files in the report.

Do not equate a successful clone with a successful technical evaluation. Do not claim that code compiles or tests pass unless they were actually run. Avoid building huge projects unless a small compatibility probe is needed to settle a material question.

If a candidate cannot be cloned or inspected, mark it **unverified**. A README-only assessment must be labelled as such.

### 4.3 Discover beyond the seed list

Investigate suitable projects and tools for the full inventory, including but not limited to:

- GIS and geospatial conversion: GDAL, PROJ, QGIS, OSM tooling, terrain/elevation processing and vector-tile tooling.
- Road-network construction and validation: road graph data models, topology repair, junction generation and lane geometry.
- Simulation: traffic flow, pedestrian agents, pathfinding, navigation, collision/avoidance and deterministic simulation.
- Terrain/world rendering: terrain clipmaps, chunking, streaming, occlusion, LOD, impostors, vegetation and instancing.
- Vehicle systems: vehicle physics/controller libraries and reusable vehicle rigs.
- Character systems: locomotion, animation state machines, retargeting and interaction.
- Gameplay architecture: state machines, event buses, dialogue/mission systems and scripting.
- Production infrastructure: asset pipelines, import tools, compression, profiling, automated scene tests and save serialization.

This is not a demand to adopt every category. It is a demand to investigate the real alternatives before deciding to build.

Do not assume that all of these must be runtime dependencies. Prefer offline tools for offline transformations; prefer small runtime libraries for runtime responsibilities.

## 5. Evaluation framework

Evaluate serious candidates using the following dimensions. Use **Pass / Conditional / Fail / Unknown** with a concise evidence-backed explanation; do not hide uncertainty inside a single score.

1. **Capability coverage:** Which exact Red Dust requirements does it satisfy? Which does it not?
2. **Correctness evidence:** Tests, deterministic fixtures, validation tools, regression coverage and known limitations.
3. **Godot integration:** Godot 4.7 compatibility, GDScript/API compatibility, GDExtension ABI/build requirements, scene/resource integration and engine coupling.
4. **PC support:** Windows/Linux targets as applicable, build availability and runtime requirements.
5. **Android support:** ABI coverage, native compilation, renderer assumptions, memory footprint, threading, file access and packaging constraints. Explicitly distinguish documented support from tested support.
6. **Performance architecture:** Data structures, allocation patterns, update frequency, batching, threading and scaling characteristics. Do not invent benchmarks.
7. **Extensibility:** Can we add Zimbabwe-specific behaviour without invasive upstream changes?
8. **Maintainability:** Project structure, documentation, release cadence, issue/PR signals visible in the inspected repository and ability to maintain a pinned fork.
9. **Licensing and provenance:** Code licence, bundled assets/data, transitive dependencies and required notices.
10. **Integration cost and risk:** Expected adapter work, migration burden, fork divergence, upstream lock-in and replacement cost.
11. **Overlap/conflicts:** Whether it duplicates another candidate or conflicts with the intended architecture.
12. **Strategic fit:** Does it accelerate Red Dust without compromising the intended product?

Do not use GitHub stars as a proxy for quality. They may be recorded as context but must not determine a verdict.

## 6. Required decision vocabulary

Every serious candidate must receive exactly one current recommendation:

- **ADOPT** — use substantially as-is, with a small, explicit integration adapter.
- **ADAPT** — retain the upstream system but extend or modify it for Red Dust.
- **EXTRACT** — reuse a bounded subsystem or algorithm without adopting the whole application/plugin.
- **REJECT** — do not use; explain why building or choosing another candidate is better.
- **DEFER** — promising, but a named prerequisite or later milestone must settle compatibility/requirements first.
- **UNVERIFIED** — insufficient evidence to make a responsible decision.

A recommendation must name:
- the Red Dust subsystem it would serve;
- the exact boundary/API/data contract it should expose;
- upstream code to retain and code to avoid;
- required Red Dust-specific changes;
- platform risks, especially Android;
- licence/provenance obligations;
- test strategy;
- expected maintenance/fork strategy;
- alternatives and the reason this candidate wins.

Do not force a winner where evidence is insufficient. Multiple candidates may be combined if their responsibilities are cleanly separated. Explicitly identify incompatible overlapping candidates.

## 7. Red Dust-specific architectural questions

The report must resolve or clearly flag these questions:

### 7.1 Traffic Sim as a possible simulation foundation

Investigate whether https://github.com/czoka/traffic-sim can provide a reusable C++ core independent of its Godot editor/application.

Inspect:
- whether the core is genuinely independent of Godot;
- road-map and compiled-network data structures;
- lane generation and route planning;
- junction priority, signals, roundabouts and pedestrian crossing logic;
- vehicle following, lane changes, parking and public transport;
- pedestrian movement and crossing;
- deterministic behaviour and tests;
- simulation tick API and data import/export;
- build dependencies and Android feasibility;
- whether its road conventions can represent Zimbabwean left-hand traffic;
- how its map model could consume our geographic pipeline output.

Do not assume its current right-hand/left-hand conventions match Zimbabwe. Determine whether handedness is data-driven or embedded in algorithms. Do not assume its full city simulation or editor must ship in Red Dust.

Deliver a clear verdict on whether to:
- integrate the core;
- extract selected algorithms/data structures;
- use it as an offline authoring/validation tool;
- or reject it and why.

### 7.2 Geographic pipeline versus runtime geospatial engine

Compare an offline pipeline (for example GDAL/PROJ/QGIS/OSM tooling producing pinned Red Dust tiles) against a runtime geospatial engine such as Godotiles.

Assess:
- whether Red Dust needs live/provider-backed global streaming or a fixed authored Harare world;
- reproducibility and offline availability;
- provider/API dependencies and data licensing;
- tile cache format and conversion costs;
- terrain/elevation fidelity;
- coordinate precision and tile-local origins;
- Android memory/network constraints;
- whether runtime geospatial streaming solves a real Red Dust requirement or adds unnecessary dependency/provider complexity.

Do not assume the visually impressive route is the correct architecture.

### 7.3 Terrain3D versus custom streamed terrain

Assess Terrain3D against the actual Red Dust requirements:
- Godot 4.7 compatibility;
- Forward+, Mobile and Compatibility renderer behaviour;
- Android GDExtension binaries and ABI availability/build process;
- heightmap import and terrain tile boundaries;
- collision and vehicle interaction;
- large-world streaming/partitioning;
- memory and rendering cost;
- whether the system is suitable for a fixed, authored Harare world rather than a terrain-editing game.

Compare it with alternatives and a custom mesh/heightfield tile renderer. Do not adopt it merely because it supports Godot 4.

### 7.4 Road generation and world data

Determine whether a road-generation plugin should be:
- the authoritative road authoring model;
- a geometry-generation stage downstream of an authoritative road graph;
- a visual/editor-only tool;
- or rejected.

The road graph must remain authoritative for lane topology, routing, junctions, left-hand traffic and generated crossings. Avoid creating two independent sources of truth for road geometry and traffic.

### 7.5 Runtime versus offline responsibilities

Classify each recommended tool as:
- shipped runtime dependency;
- build-time/offline content tool;
- developer/editor-only dependency;
- test/validation tool;
- source/reference only.

Prefer keeping heavy GIS software and conversion tools out of the shipped Android APK unless a compelling technical requirement proves otherwise.

## 8. Required deliverables

Create the following:

1. **`docs/audits/OSS_LANDSCAPE.md`**
   - Executive findings.
   - Accurate current subsystem inventory.
   - Candidate catalogue with repository URLs, inspected SHAs/tags, evidence, licence, compatibility, strengths, limitations and verdicts.
   - Unverified candidates clearly separated.
   - Comparison of overlapping candidates.
   - Explicit findings for Traffic Sim, Terrain3D, Godot Road Generator, Godotiles and GIS/offline pipeline options.
   - Evidence references to exact upstream files/paths and repository metadata.

2. **`docs/OSS_ADOPTION_ARCHITECTURE.md`**
   - Proposed dependency architecture for the complete Red Dust target.
   - Runtime/offline/editor/test dependency boundaries.
   - Data ownership and interface contracts.
   - Adapter/fork boundaries.
   - Dependency and provenance tracking strategy.
   - How third-party systems connect without becoming the source of truth for unrelated Red Dust systems.
   - How dependencies are pinned, updated, tested and replaced.

3. **`docs/OSS_INTEGRATION_ROADMAP.md`**
   - Ordered integration plan aligned with M1–M8.
   - Dependencies and gates for each integration.
   - What can be integrated in parallel.
   - What must wait for M2 platform evidence.
   - What must wait for M3 geographic schema.
   - What must wait for M4 streaming/agent architecture.
   - Major risks, fallback choices and explicit no-go conditions.
   - Prioritized next mega-ticket recommendations.

4. **Update `ROADMAP.md`**
   - Add a concise OSS adoption policy and link to the three documents.
   - Reflect only verified sequencing changes.
   - Do not mark any milestone complete or silently change existing acceptance criteria.
   - Do not expand Ticket 003's scope or rewrite its task list.

5. **Update `docs/ARCHITECTURE.md` only where necessary**
   - It is currently a proposal. Clearly distinguish confirmed decisions from recommendations produced by this audit.
   - Do not turn an untested candidate into an architectural dependency.
   - Keep unresolved choices explicitly deferred.

## 9. Required final synthesis

The report must answer, directly:

1. Which systems should Red Dust stop planning to build from scratch?
2. Which upstream projects should we adopt, adapt or extract first?
3. Which candidates are technically promising but blocked by M2 Android/renderer qualification?
4. Which systems should remain custom because Red Dust's requirements are materially different?
5. What is the most valuable first integration, and what exact evidence supports that choice?
6. What is the dependency order for integrating the selected systems?
7. Which proposed integrations could create architectural lock-in or a second source of truth?
8. What are the top unresolved questions that require a targeted compatibility spike?

Include a ranked list of the next **mega tickets**, each with:
- outcome;
- systems involved;
- prerequisite decisions;
- major workstreams;
- test/verification gates;
- explicit out-of-scope items.

Do not rank work by how easy it is to code. Rank by leverage, dependency value, risk reduction and how much future rework it prevents.

## 10. Verification and quality bar

- Confirm all deliverables exist and cross-reference one another correctly.
- Confirm every serious candidate has a verdict or is explicitly unverified.
- Confirm every verdict has evidence, not marketing-language paraphrase.
- Confirm every inspected candidate's exact commit SHA is recorded.
- Confirm no candidate was added to the Red Dust project or its dependency manifests.
- Confirm no gameplay/source/config/workflow changes were made.
- Confirm no unsupported claim of Android or Godot 4.7 compatibility appears.
- Confirm the proposed architecture does not create duplicate sources of truth for roads, lanes, terrain or simulation.
- Confirm the roadmap preserves M0 completion and does not claim M1/M2/M3 work is complete.
- Run documentation/link/path consistency checks available locally. Do not claim upstream links are reachable unless actually checked.
- Review the complete diff and run `git diff --check`.

If external cloning is blocked, complete the repository inventory and any source-level inspections possible, clearly label the affected candidates unverified, and document exact commands/errors. Do not fabricate a complete landscape audit.

## 11. Out of scope

- Integrating or vendoring any dependency.
- Changing the engine or renderer.
- Building the Harare geographic pipeline.
- Replacing the current grid city.
- Implementing terrain, roads, traffic, pedestrian, streaming or gameplay systems.
- Creating Android export presets or claiming device support.
- Changing Ticket 003 or the reusable OpenCode workflow.
- Making performance claims without measurements.
- Treating the candidate seed list as an exhaustive catalogue.

## 12. Completion criteria

This ticket is complete only when the repository contains a defensible, evidence-backed OSS landscape and adoption architecture that lets the next implementation mega-ticket begin with clear dependency choices and integration boundaries.

A large list of repository names is not completion. The deliverable must establish which code solves which Red Dust problem, what evidence supports that conclusion, what must be changed, what must be tested, and what should not be adopted.

If a critical candidate cannot be inspected, the report must preserve that uncertainty and propose the smallest targeted follow-up investigation. Do not falsely mark the landscape fully qualified.
