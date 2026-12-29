# Ticket 002 — M0 baseline qualification

**Milestone:** M0 — Qualify the baseline  
**Priority:** Critical  
**Type:** Verification, targeted repair, and documentation  
**Depends on:** Ticket 001 (\`docs/audits/BASELINE_AUDIT.md\`, \`docs/ARCHITECTURE.md\`, \`ROADMAP.md\`)  
**Primary objective:** Establish that the checked-in Godot 4.7 project imports, parses, and runs its documented baseline scenarios; repair only defects that prevent those scenarios from working.

## 1. Context

Ticket 001 concluded that Red Dust should retain the existing Godot/GDScript project and selected gameplay scaffolding, while replacing the procedural grid world and several simulation systems in later milestones.

However, the audit environment did not contain Godot. Every Godot-executing check therefore returned exit 127 and was correctly recorded as **not run**. The audit also identified a suspected mismatch between player locomotion animation names in code and the imported GLB animation library.

M0 must close that verification gap before further engineering is built on top of the baseline.

### Working assumptions and explicit decisions

- Treat the repository's existing MIT licence as the working licence assumption for this project. **Do not investigate upstream provenance, contact rightsholders, perform licence research, or make licence provenance a blocker in this ticket.**
- The engine target is **Godot 4.7**. Do not silently upgrade or downgrade it.
- Preserve the current gameplay and visual behaviour unless a narrowly scoped repair is required to make the documented baseline work.
- This ticket is not permission to begin the Harare conversion, replace the city generator, redesign gameplay, or implement M1.
- Do not claim that a scenario works based solely on static inspection or an old screenshot. Runtime evidence is required.

## 2. Required work

### 2.1 Provision and verify Godot 4.7 in the execution environment

The existing ticket runner executes on \`ubuntu-latest\` and currently has no Godot binary. Make the Godot 4.7 standard Linux editor/runtime available to this ticket's verification process.

Requirements:

1. Inspect the current workflow and environment before choosing an installation method.
2. Use an official Godot 4.7 release distribution or a reputable, version-pinned installation mechanism. Do not use an unpinned \`latest\` download.
3. Verify the installed executable reports exactly Godot 4.7 (including the expected stable release identifier where applicable). A binary that merely starts is not sufficient.
4. Make the executable available to subsequent project commands in this workflow run.
5. Prefer a reproducible, documented installation procedure. If downloading the official release directly, validate the archive and executable; use a published checksum when one is available from a trustworthy release artifact. Do not invent a checksum.
6. Do not alter the reusable OpenCode ticket runner unnecessarily. If the project needs a persistent CI setup, document the required setup and implement it only if it is within this ticket's acceptance criteria and does not interfere with the existing runner.
7. Record the exact installation source, version output, and commands in the verification report.

If the current environment cannot provision Godot 4.7 reliably, report the exact failure and leave runtime checks marked **blocked/not run**. Do not substitute a different engine version and call it equivalent.

### 2.2 Import and parse the project

Using the verified Godot 4.7 executable:

- Run a clean headless project import.
- Capture complete output and exit code.
- Identify script parse errors, missing resources, invalid scene references, import failures, and relevant warnings.
- Resolve errors that prevent the project from loading or running the baseline.
- Do not suppress warnings or errors merely to make the log appear clean.
- Re-run import after any repair.

The report must distinguish:
- errors that were present before changes;
- errors repaired by this ticket;
- warnings that remain and why they are acceptable or unresolved.

### 2.3 Resolve player locomotion animation names

The audit found a suspected mismatch between animation names referenced by player code (including names such as \`Idle\`) and names visible in the raw GLB inspection (including names such as \`Idle_Loop\`). Raw GLB names are not sufficient: inspect the animation names as imported by Godot 4.7.

- Run the existing \`scripts/tools/list_anims.gd\` probe using the verified engine.
- Record the actual imported animation names and relevant animation-player/library paths.
- Trace every player locomotion animation reference in the project.
- Determine whether the mismatch is real, whether a remap/alias already exists, or whether the code is referencing the wrong library/name.
- If broken, make the smallest behaviour-preserving correction.
- If not broken, document the concrete evidence explaining why the names resolve correctly.
- Re-run the animation probe and relevant player scenario after any correction.

Do not rename or delete imported animation clips without a demonstrated need.

### 2.4 Execute the documented baseline scenarios

Inspect the current implementation and README before running these scenarios. Use the exact supported command-line interface and preserve the project's existing test semantics.

Run all five modes:

1. \`--shot\`
2. \`--walk\`
3. \`--drive\`
4. \`--boost\`
5. \`--fly\`

Also run the existing material probe:

- \`scripts/tools/list_mats.gd\`

For each scenario record:

- exact command;
- engine version;
- exit code;
- whether the process completed or timed out;
- key relevant output (positions, speed, state, or other mode-specific values);
- screenshot path if the mode produces one;
- whether the result was visually inspected or only confirmed to have been generated.

Do not invent universal expected values. Derive expected behaviour from the current implementation, README, and existing harness. At minimum, verify the audit's documented drive direction expectation (drive Z becomes negative and the cross-axis remains appropriately constrained) against actual output.

If a scenario fails:
- reproduce it;
- identify the responsible code/path;
- repair it only if the defect is directly in the baseline scenario or a required dependency;
- rerun the failing scenario and all scenarios affected by the change;
- record before/after evidence.

Do not modify the harness to hide failures. Do not change expected values just to make a test pass. If a mode is intrinsically nondeterministic, explain why and record a defensible verification method.

### 2.5 Project identity

Inspect the internal Godot project name and related references.

- Set \`config/name\` in \`project.godot\` to \`Red Dust\` if this is a safe metadata-only change.
- Update only directly associated project-identity references that are clearly stale and safe to change.
- Do not perform a broad rebrand, rename asset directories, or rename scripts/scenes in this ticket.
- Verify that the project still imports and all five scenarios still run after the identity change.

If changing the project name has a non-trivial compatibility or resource consequence, leave it unchanged and document the exact reason and follow-up.

## 3. Deliverables

Create:

### \`docs/audits/M0_BASELINE_VERIFICATION.md\`

This is the authoritative close-out report. Include:

1. **Verdict:** qualified, qualified with known limitations, or blocked.
2. **Environment:** OS/runner, architecture, Godot version output, installation source and method.
3. **Import/parse:** exact commands, exit codes, errors/warnings and disposition.
4. **Animation verification:** imported clip names, library/player path, references checked, mismatch finding, repair if any, and post-repair evidence.
5. **Scenario matrix:** all five modes, exact commands, exit codes, key output, screenshot paths and visual-inspection status.
6. **Material probe:** command and relevant output.
7. **Changes:** each source/configuration file changed and the reason.
8. **Remaining limitations:** only concrete unresolved issues; clearly separate environment limitations from project defects.
9. **Reproduction:** concise copy-paste commands for a developer to repeat the verification.

Use actual logs and outputs. Do not claim success where a command did not run. If a command is blocked, record the exact blocker and mark it **BLOCKED/NOT RUN**, not passed.

### Update \`ROADMAP.md\`

Update M0 checkboxes and status based only on evidence from this ticket.

- Remove the upstream MIT provenance investigation from M0; the project is proceeding on the stated MIT working assumption.
- Keep any genuinely unresolved runtime verification item open.
- Do not mark M1 or later milestones complete.
- Do not rewrite later milestone scope or acceptance criteria.

### Update \`README.md\` only if necessary

If the actual commands or controls differ from the README, correct the documentation to match verified behaviour. Avoid unrelated README rewrites.

## 4. Explicitly out of scope

Do not implement any of the following in this ticket:

- Harare geographic data ingestion, projection, road graph, building footprints, terrain, or tile generation.
- Replacement of \`city.gd\` or the existing grid world.
- Left-hand traffic conversion.
- Traffic or pedestrian AI redesign.
- InputMap migration or touch controls.
- Quality presets, renderer selection, export presets, Android packaging, or performance optimisation.
- Typed vehicle/camera contracts.
- New gameplay, missions, UI, audio, persistence, or save systems.
- Broad refactoring or dependency additions unrelated to a verified M0 defect.
- Licence research or provenance work.

These belong to later roadmap milestones.

## 5. Acceptance criteria

M0 is **qualified** only when all of the following are true:

- [ ] Godot 4.7 is provisioned reproducibly and its exact version is recorded.
- [ ] A clean headless import completes with exit code 0.
- [ ] No unresolved script parse errors or missing-resource errors prevent project loading.
- [ ] Imported animation names are recorded from Godot, not inferred from raw GLB inspection.
- [ ] The player locomotion animation question is closed with runtime/import evidence; any necessary repair is minimal and verified.
- [ ] \`--shot\`, \`--walk\`, \`--drive\`, \`--boost\`, and \`--fly\` have each been executed and their actual outcomes recorded.
- [ ] \`list_mats.gd\` has been executed and its outcome recorded.
- [ ] Any repaired scenario has been rerun; relevant unaffected scenarios have not regressed.
- [ ] The project identity is updated to Red Dust if safe, or the reason for deferral is documented.
- [ ] \`docs/audits/M0_BASELINE_VERIFICATION.md\` contains reproducible evidence.
- [ ] \`ROADMAP.md\` reflects only work actually verified.
- [ ] \`git diff --check\` passes.
- [ ] The final diff contains no unrelated work, generated cache/import clutter, secrets, or fabricated verification claims.

If one or more runtime scenarios cannot be executed due to a genuine environment limitation, the report must say **blocked** and M0 must remain open. Do not call a partially verified baseline fully qualified.

## 6. Final agent report

At completion, report:

- M0 verdict and whether it is closed;
- exact Godot version;
- import result;
- animation finding and repair status;
- a compact pass/fail/blocked result for each of the five modes and the material probe;
- remaining blockers;
- exact changed files.

Do not commit or push; the workflow handles publication.
