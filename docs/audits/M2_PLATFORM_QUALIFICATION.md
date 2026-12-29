# Red Dust — M2 Platform Qualification (Ticket 005)

M1 closure evidence (Checkpoint A), platform/export foundation (B),
Android touch prototype (C), Terrain3D spike S2 (D), Traffic Sim spike
S3/G-LIC (E), and the platform decision record (F). Evidence is labelled
throughout by category — *source/config inspected*, *command executed
locally*, *hosted CI*, *export produced*, *export booted*,
*physical-device measurement* — and no category is substituted for another.

- **Date:** 2026-12-29 (environment date)
- **Engine:** Godot `4.7.stable.official.5b4e0cb0f` (editor zip SHA-256
  `0b1a6c54…73c`, verified against the pin on download); export templates
  `Godot_v4.7-stable_export_templates.tpz` SHA-256
  `9714459dc071907c0f3d5f17d608faf69e7cda21331fc5d39c4503ffa4e99eec`
  (computed locally from the official 4.7-stable asset, pinned and
  re-verified in CI), installed under
  `~/.local/share/godot/export_templates/4.7.stable` (`version.txt` =
  `4.7.stable`).
- **Local host:** headless Azure VM, Ubuntu, 4 vCPU, ~16 GiB RAM, **no GPU**
  (Mesa llvmpipe software Vulkan/OpenGL under Xvfb for every local run).
  Android SDK + JDK 17/21/25 present; no physical Android device, no
  physical iGPU PC.
- **Re-verification (Ticket 005 re-run, same date, fresh environment):**
  the whole local suite was re-executed step-for-step in a clean
  environment (fresh Godot/template provisioning, checksum-verified
  against the same pins) and the prior local results reproduced:
  import/probes clean, GUT 10/10 (75 asserts), quality/contract checks,
  walk/drive/boost/fly/shot PASS, negative test exits 1 by design, and
  all three exports rebuilt (`tools/export_builds.sh all`) with the
  Linux/Windows binary SHA-256s **identical** to the first run
  (`3154bb44…926d4`, `5a638be7…1ad5d`); PCKs/APK differ (see §A2 note on
  the benchmark-data exclusion fix). New evidence from the re-run:
  two further Android-emulator launch attempts (§A2, still BLOCKED),
  the Terrain3D D2 fixture executed (§D — headless + Compatibility PASS,
  Vulkan segfault, new caveats), Traffic Sim licence/handedness
  re-verified at the pin (§E), and the llvmpipe benchmark rows
  regenerated (§B3/matrix). Post-publication reconciliation below closes M1; M2 remains open.

## 0. Headline outcome

- **M1 is COMPLETE.** Hosted validation run 52565899234 on the Actions
  mirror succeeded in both jobs: validation 162644948786 and exports
  162644948231. All steps passed, including the deliberate negative
  assertion, GUT, exports, release boot smoke, PCK exclusions and artifact
  uploads. This closes A1.
- **M2 is NOT complete.** The owner has separately reported smooth basic
  operation on a physical 6 GB Android phone. This is qualitative
  bring-up evidence only; no renderer comparison, sustained thermal run,
  minimum-device decision or complete touch acceptance record is present
  in this audit. Keep B3/C/F open. Terrain3D: **DEFER**. The old Traffic
  Sim source's licence gate remains blocked.
- **M3 may proceed now.** Outstanding M2 renderer/device gates do not
  block offline geographic-data acquisition, schema design or deterministic
  world generation. M3 must avoid hard-coding renderer/minimum-device
  assumptions and target the Red Dust-owned terrain-height interface and
  custom streamed-heightfield fallback.

## 1. Checkpoint A — M1 closure

### A1. Hosted validation workflow — PASS (post-publication verification)

`.github/workflows/validate.yml` was inspected in full. It triggers on
`push`, `pull_request` and `workflow_dispatch`, and (after this ticket's
changes) runs: pinned-version verification, clean headless import,
animation/material probes, GUT unit tests, `--quality-check`,
`--contract-check`, `--walk/--drive/--boost/--fly/--shot`, the deliberate
negative test (fails the job if it exits 0), a smoke benchmark, and
log/benchmark artifact uploads — plus the new `exports` job (§B1).

Historical note: the original Ticket 005 environment could only execute
these steps locally and could not observe the hosted run. After publication
and mirroring, hosted run 52565899234 completed successfully. Both jobs
passed: validation job 162644948786 and exports job 162644948231. The
validation job passed pinned Godot provisioning, clean import, probes,
GUT, quality/contracts, gameplay assertions, the deliberate negative
test, benchmark smoke and artifact upload. The exports job passed
Linux/Windows release exports, Android arm64 debug APK export, Linux
release boot smoke, PCK exclusions and export artifact upload.

- **Result: PASS (hosted).** A1 is closed and M1 is complete. The run was
  executed on darkian-kestrel/Red-Dust; the canonical repository remains
  darkian-studio/Red-Dust. This is hosted CI evidence for the published
  mirror workflow contents.

### A2. Release export smoke — desktop PASS (local), Android BLOCKED (emulator presentation)

Templates provisioned and checksum-verified as above (export *produced*,
not inferred from preset inspection):

| Artefact | Produced locally | SHA-256 |
|---|---|---|
| Linux x86_64 release binary | yes | `3154bb4465f616e24b811dd576e9230022872cd80f8d5ab854efed2716b926d4` |
| Linux `.pck` | yes | `36fa6245d46780bf3fce2001bf67a06e8d5c4062494098a540f88a638e8b8dd6` |
| Windows x86_64 release `.exe` | yes | `5a638be79735b0a2372906fe5406b5943a91bb87f210c7ffd3d36343dce1ad5d` |
| Windows `.pck` | yes | `36fa6245d46780bf3fce2001bf67a06e8d5c4062494098a540f88a638e8b8dd6` |
| Android arm64 debug APK | yes | `3f8a48e82b143ab7ddd30ac5b102f1ea36f4770d4f9f49f5cd38a227bdb5b478` |

(From `tools/export_builds.sh all` → `build/SHA256SUMS.txt`; binaries are
gitignored build outputs, republished as CI artifacts. Re-run note: the
desktop *binary* hashes are byte-identical to the first run; PCK/APK
hashes changed because the re-run also fixed an exclusion leak — Godot
imports `docs/benchmarks/raw/summary.csv` as a Translation resource, so
raw benchmark data was shipping inside the PCKs/APK (30 `benchmarks/raw`
strings in the Linux PCK). All presets now also exclude
`docs/benchmarks/raw/*`; verified 0 such strings in the rebuilt PCK and
no raw translations in the rebuilt APK, with the boot smoke re-run
green. First-run hashes were `fb2894c2…70148` (both PCKs) and
`e9821104…0131b` (APK, whose debug signature also varies by keystore).)

Desktop release gate, verified on the produced Linux release binary
under Xvfb/llvmpipe (export template, not the editor binary):

- the game **boots and loads the main scene** (`world.tscn` load +
  `quality preset 'medium' applied` in the boot log);
- the log contains **`DevCapture: disabled in release (template_release)
  build`** — the harness self-disables and frees itself;
- passing `-- --walk` to the release binary runs **no test** (no
  `PASS: walk test` line; the process keeps running until timeout-killed,
  exit 124) — command-line capture/test functionality is inert in
  release, while debug/editor builds keep full harness behaviour
  (all scenario modes re-verified green in the editor binary, §8);
- the Windows export was produced but **not booted** (no Windows/wine
  runtime here) — labelled produced-only.

Android: the debug-signed arm64 APK (30 MB, `org.reddust.reddust`,
minSdk 24/targetSdk 36, `apksigner` verifies against the Godot debug
certificate, only `lib/arm64-v8a/` native libs) was installed on an
**x86_64 Android 15 emulator** (`sdk_gphone64_x86_64`, SwiftShader,
arm64 translation) and launched: process started, became the resumed
activity, Godot 4.7 initialised with the **Mobile** renderer. A
post-fix APK build (differing from the final table hash only by a
touch-layout correction) was separately reinstalled and launched on the
same emulator: install `Success`, launch `Status: ok`, engine + Forward
Mobile/SwiftShader init lines in logcat and no `FATAL` captured (the
check at +30 s returned no PID, so no liveness claim is made for that
rerun beyond launch/init). In the first launch: `renderer: mobile`
(`displayCutoutSafeInsets` present), main loop started
(`OnGodotMainLoopStarted`, quality preset applied), no
`FATAL`/AndroidRuntime crash. **But frame presentation failed repeatedly**
(`Couldn't present to Vulkan queue (VkResult error 5)`; `gfxinfo`:
7 frames rendered) and screenshots are black. That is usable
install/launch *process* evidence, not a successful visual launch smoke.

**Re-run attempts (prescribed `-gpu swiftshader` retry, Android 15 /
API 35 `sdk_gphone64_x86_64`, AVD created fresh in this environment):**
the rebuilt debug APK installed (`Success`) and launched (process
alive, `renderer: mobile`, Godot 4.7 native init, `OnResume` seen).
Presentation nevertheless remained unreliable across three attempts:
(1) under load — 4 frames rendered, one `VkResult error 5`, screenshot
showed only Android's immersive-mode dialog over black, then System UI
ANR; (2) under heavy parallel load — the app process was SIGKILLed by
the system (`dumpsys activity exit-info`: reason SIGNALED, status 9;
the emulator was starved by a concurrent CPU build, so this attempt is
evidence about the *environment*, not the app); (3) on an idle machine —
8 frames rendered, 3 present errors, screenshot again System-UI ANR
over black. No clean game frame was ever captured on the emulator.
Verdict unchanged: **BLOCKED**. This emulator/SwiftShader/arm64-
translation stack cannot produce a reliable visual launch smoke here;
the gate needs a physical device (or a demonstrably working emulator
GPU path), and must not be turned green on process-liveness alone.

- **Desktop result (local): PASS.** Hosted export-job confirmation rides on A1.
- **Android result: BLOCKED.** The prescribed `-gpu swiftshader` retry
  was performed in the re-run (three attempts above) and still yields no
  clean presenting frame on this emulator stack. Next action: physical
  device (or a proven emulator GPU path); do not turn this into a green
  gate.

### A3. GUT — PASS (local; hosted confirmation rides on A1)

- Pinned exactly as ticketed: `aeb5d4f3f7f0a6c9b5e178876d6c99b791fda605`
  (`godot_4_7`, v9.7.1), MIT licence inspected at the pin before vendoring
  (`addons/gut/LICENSE.md`). Installation method, exclusion proof and
  results are recorded in [`docs/THIRD_PARTY.md`](../THIRD_PARTY.md).
- New unit layer: `tests/` — 3 scripts, **10 tests, 75 asserts, all
  passing, exit 0** locally (headless; exit 1 verified with a failing
  suite). Coverage: vehicle contract conformance + `GameState` safe
  accessors, quality preset apply/read-back/restore + renderer-aware
  degradation, InputMap action presence, touch stick→action mapping and
  release, camera look-delta clamping.
- Release exclusion: produced Linux release `.pck` contains **0**
  occurrences of `addons/gut` and **0** of `tests/test_` (`strings`
  inspection); presets exclude both, and the plugin is deliberately not
  enabled in `project.godot` (an enabled plugin's `plugin.cfg` was
  measured leaking into the PCK during M2 and fixed by disabling it).
  CI re-checks both release PCKs on every run.
- The Ticket-003 scenario harness is unchanged as the end-to-end layer
  (no scenario test was rewritten in GUT; thresholds and the deliberate
  negative test are preserved and re-verified, §8).

## 2. Checkpoint B — Platform export foundation

### B1. Export targets — PASS (configuration + local builds; hosted build rides on A1)

`export_presets.cfg` (new) defines, for Godot 4.7 with the pinned
templates above:

- **Linux** x86_64 release, **Windows Desktop** x86_64 release,
  **Android** arm64-v8a only (no arm32/x86), debug-signed APK via
  `--export-debug`. No AAB: no properly configured release-signing path
  exists yet, and none is claimed. No signing secrets are committed;
  debug signing uses Godot's standard debug keystore (editor-local).
- Every preset excludes `addons/gut/*,tests/*` from shipped content (§A3).
- Android required one project change, measured by the exporter itself:
  `rendering/textures/vram_compression/import_etc2_astc=true` (the export
  refuses to build without ETC2/ASTC import enabled).
- One preset lesson recorded from the build: with `package/signed=false`
  the Android export silently produced an **unsigned** APK
  (`apksigner`: missing `MANIFEST.MF`); setting `package/signed=true`
  makes `--export-debug` sign with the debug keystore (verified).
- Reproducible entry point: `tools/export_builds.sh [linux|windows|
  android|all]` — verifies engine version == the pin and template
  `version.txt` == `4.7.stable`, checks JDK/Android SDK + `aapt2` for
  Android, **fails loudly** when any tool is missing, and writes
  `build/SHA256SUMS.txt`. Clean-machine commands are in `README.md`
  ("Build exports (M2)"). Required toolchains recorded: Godot editor +
  templates 4.7.stable; JDK 17 for Android export/signing; Android SDK
  with build-tools (locally: build-tools 35/36, platform android-35/36,
  `ANDROID_HOME`/`ANDROID_SDK_ROOT`); Linux boot smoke needs Xvfb+Mesa.
- CI: the new `exports` job in `validate.yml` provisions the same pinned
  editor/templates (both checksum-verified), configures JDK 17 + SDK
  paths, runs `tools/export_builds.sh all`, boot-smokes the Linux release
  binary, checks PCK exclusion, and uploads one artifact per run named
  `red-dust-exports-<commit-sha>` containing all targets + checksums.
  Generated binaries are gitignored (`/build/`) and never committed.

### B2. Shared-codebase integrity — PASS (local)

The same `scenes/world.tscn` and gameplay scripts ship in all three
exports. Platform differences are confined to: export presets; the
ETC2/ASTC import flag; the Android template's on-device default renderer
(Mobile — see §F); and the touch adapter (input presentation only — it
presses the existing InputMap actions and contains the only
platform-specific logic, justified because Godot has no built-in
virtual-stick/buttons API). No Android gameplay fork exists. Project
startup and the walk/drive scenarios were re-verified after these config
changes (§8): identical physics values to M0/M1.

### B3. Renderer matrix — BLOCKED (no physical devices)

All three renderers were exercised on the baseline scene under llvmpipe
software rendering only. Machine-readable raw data and methodology:
[`docs/benchmarks/M2_PLATFORM_MATRIX.md`](../benchmarks/M2_PLATFORM_MATRIX.md)
+ `docs/benchmarks/raw/` (3 benchmark JSONs, `summary.csv`,
`environment-llvmpipe-smoke.json`). Headline: ~133 ms avg frame on every
renderer at 22 samples — a measurement of the CPU software rasteriser,
explicitly **not** device evidence, and no FPS target or device floor is
derived from it. (Re-run: rows regenerated on the same host class;
averages moved ≤0.9 ms, draw-call averages identical — the committed
raw files are the re-run's.)

Not run, and therefore open: real low-end Android phone matrix + 10–15
min sustained/thermal run; real integrated-GPU PC matrix + sustained run.
The operator protocol to close them (with the CI APK) is §C3/§10 below.

Two facts *were* established that any future decision must use:

1. The Android export template runs the **Mobile** renderer on Android
   by default (`renderer: mobile (ProjectSettings)` in logcat), despite
   `project.godot` declaring Forward Plus features — renderer per
   platform is explicit configuration work, not an inherited default.
2. Feature availability on Godot 4.7 (engine-measured, §B4): SSAO is
   absent on Mobile; glow showed no warning on any renderer.

### B4. Quality policy — PASS with a corrected renderer map (configured renderer)

Audit of `scripts/quality_presets.gd` found the M1 assumption
("SSAO/glow only on Forward+/Mobile") contradicted by Godot 4.7 engine
behaviour, measured directly:

- `--rendering-method mobile`: engine warns *"Screen-space ambient
  occlusion (SSAO) is only available when using the Forward+ or
  Compatibility renderers"* and ignores SSAO (also seen in the Android
  emulator logcat under the Mobile renderer). No glow warning.
- `--rendering-method gl_compatibility`: no SSAO or glow warning.

Fix (narrow, evidence-driven): SSAO and glow now degrade **per feature**
— SSAO honoured on Forward+/Compatibility, off on Mobile; glow on all
three configured methods — with warnings, honest read-back
(`ssao_supported`/`glow_supported`/`feature_support`), and
`--quality-check` + GUT asserting the per-renderer expectation. Medium
is unchanged on Forward+ (today's look); on Mobile Medium now honestly
reports SSAO off (it was never rendered there). Presets still touch only
rendering knobs — no physics/tick/gameplay values (scenario physics
values byte-identical after the change, §8).

Recorded limitation: the feature map keys off the **configured**
ProjectSettings renderer, which is the shipped renderer in exports. A
`--rendering-method` CLI override does not change that setting
(measured: a Mobile CLI run still reports `renderer=forward_plus` from
ProjectSettings, and no `OS.has_feature(...)` probe distinguished the
actual CLI renderer), so dev smoke runs under another renderer can still
attempt a feature the engine then ignores with a warning. Per-platform
defaults (which preset Android/PC boot into) remain a device-gated
decision (§F) — today both boot Medium, as in M1.

## 3. Checkpoint C — Touch prototype

Implemented (`scripts/touch_controls.gd`, node in `scenes/world.tscn`
under the HUD, `FollowCamera.apply_look_delta` shared with mouse look):

- Left virtual stick → `move_*` InputMap actions (on-foot movement,
  vehicle steering/throttle/reverse, helicopter translation/yaw through
  the same actions — no gameplay fork), right-side drag area → camera
  look, context buttons by mode (on foot: JUMP/RUN; car: BRAKE/BOOST;
  helicopter: UP/DOWN), plus ENTER (enter/exit), PUNCH and II (pause).
- Simultaneous multi-touch: stick, look area and buttons track
  independent touches. Focus loss (`NOTIFICATION_APPLICATION_FOCUS_OUT`)
  and pause **release every held action**. Safe areas: layout is
  computed from the viewport size and `DisplayServer` safe-area insets
  (no fixed desktop coordinates); the look area is a sibling *below* the
  buttons so controls don't swallow each other.
- Visible only on touchscreens (or `--touch-controls`); desktop
  keyboard/mouse behaviour is untouched (scenario suite green, §8).
  Verification so far: GUT adapter tests (stick mapping + release,
  camera clamp) and the Android emulator launch (app resumed; on-screen
  rendering was black due to the emulator GPU presentation failure in
  §A2, so touch *feel* and layout legibility are **not** verified).

### C3. On-device acceptance — NOT RUN (operator checklist)

No physical Android device exists in this environment. The gate stays
**BLOCKED** until an operator runs, on the CI-produced
`red-dust-android-arm64-debug.apk` (or a local
`tools/export_builds.sh android` build):

1. `adb install -r red-dust-android-arm64-debug.apk`; launch
   (`org.reddust.reddust/com.godot.game.GodotAppLauncher`).
2. Walk forward/back/strafe on the stick **while** dragging look;
   punch; approach the car, tap ENTER; steer + throttle together,
   brake, reverse; ENTER to exit; resume on-foot control.
3. Press II (pause), resume; background the app (Home) for ≥30 s,
   foreground — confirm no stuck movement/steering.
4. Rotate device; confirm controls stay inside the safe area (notch /
   gesture bar) and remain legible at the device's resolution.
5. Record: device model/SoC/GPU, Android version, renderer shown in
   `adb logcat` (`renderer:` line), screenshots, and any stuck-input or
   layout defect. For B3, additionally run the §10 sustained protocol.

## 4. Checkpoint D — Terrain3D spike S2: DEFER

Clone at the exact discovery SHA `2d1bf627…` outside the repository
(`/tmp/opencode/oss/terrain3d`); licence inspected (MIT,
`LICENSE.txt`); nothing vendored/copied/submoduled into Red Dust.

- **Desktop, Godot 4.7 (PASS, local):** with its pinned godot-cpp
  submodule (`7d69bf21…`) initialised, `scons platform=linux
  target=editor api_version=4.7 -j4` (SCons 4.11.1, g++) **built
  successfully with no source patches** at the discovery SHA → 
  `project/addons/terrain_3d/bin/libterrain.linux.debug.x86_64.so`
  (x86-64 ELF). Note the shipped `.gdextension` still declares
  `compatibility_minimum = 4.6`; loading was therefore tested, not
  assumed: the demo project imported cleanly in the Godot 4.7 editor
  (first run: GDExtension verified, editor classes registered, no
  errors; demo scene ran under Xvfb/llvmpipe without script errors
  until timeout-killed). In the re-run, both desktop and Android builds
  were reproduced unpatched; a headless editor `--import` of the
  *fixture* project aborted once during editor-layout loading (game-mode
  runs unaffected) — see D2.
- **Android arm64 (PASS, local build only):** first attempt
  `scons platform=android arch=arm64 target=template_debug api_version=4.7`
  failed immediately: `Could not find NDK toolchain at
  …/ndk/28.1.13356709/…` — the pinned godot-cpp requires that exact NDK
  (27.3/29/30 were installed). After installing NDK `28.1.13356709` via
  `sdkmanager`, the identical command **built successfully with no source
  patches** → `libterrain.android.debug.arm64.so` (ARM aarch64 ELF,
  Android 24, built by NDK r28b, 2.1 MB). Recorded toolchain facts: exact
  NDK version is a hard prerequisite of the pinned godot-cpp; SCons
  4.11.1; `api_version=4.7` override.
- **D2 fixture (re-run, isolated outside the repository): EXECUTED on
  desktop.** A minimal fixture project (one aligned 256 m region,
  analytic bump+ramp imported via `import_images`, thin
  `TerrainHeightAdapter` over `data.get_height`, five drop-settle bodies,
  one wheeled-body drive-over, raycast-vs-height grid) was built against
  the freshly compiled addon. Results by renderer:
  - *Headless (dummy RenderingServer):* **PASS** — height queries match
    analytic values exactly at all samples; raycasts hit collision at
    25/25 points (worst |hit − get_height| < 0.0005 m at printed
    precision); all five bodies (0.8 m thick, dropped 3 m) settle on the
    terrain; the driven body crosses the 3 m bump (160 m of travel,
    max 11.2 m/s, upright, min clearance +0.73 m, no NaN, no fall-through).
  - *Compatibility (OpenGL, llvmpipe/Xvfb):* **PASS** (quick mode, same
    assertions).
  - *Forward+ and Mobile (Vulkan, llvmpipe/Xvfb):* **SEGFAULT** at
    terrain creation, reproducibly (3 fixture variations: no texture
    assets; demo-style texture assets; creation deferred past first
    frames), preceded by `The caller thread can't call the function
    propagate_notification() … Use call_deferred()`. Only llvmpipe
    Vulkan was available here, so this is **not** proof of a crash on
    real GPUs — but it is a reproducible crash of the pinned build on a
    Godot 4.7 Vulkan path, and it blocks any renderer claim until
    disproven on real hardware / reported upstream. (The headless
    editor `--import` of the fixture project also aborted once during
    editor-layout loading in this environment; game-mode runs are
    unaffected.)
  - *Collision caveats found while building the fixture (desktop):*
    (a) `FULL_GAME` collision mode left a diagonal block of missing
    collision with code-imported data (probe grid: a growing
    south-east-corner hole), while upstream's intended `DYNAMIC_GAME`
    mode (radius 256 around the clipmap target) covered the interior
    completely — FULL mode must not be assumed safe at this pin.
    (b) A harsher drop variant (0.5 m-thick boxes dropped 6 m, ~11 m/s
    vertical impact) **tunnelled through** the one-sided heightfield at
    3 of 5 points (contact at t≈1.5 s, then penetration resolved to the
    wrong side and free-fall resumed); the representative variant
    (0.8 m, 3 m, ~7.7 m/s) settled at all points. Thin/fast vertical
    impacts are therefore a recorded risk for any Terrain3D adoption.
  - *Not exercised:* on-device texture-array/Mobile caveats (no Android
    device; the arm64 `.so` cannot run in the x86_64 emulator), and no
    frame-time/memory comparison is claimed (llvmpipe numbers would be
    meaningless for this; the fixture's static memory was ~31.5 MB
    headless, labelled smoke only).
- **Verdict: DEFER (unchanged, now with fixture evidence).** The 4.7
  builds passing on desktop and Android arm64 (both reproduced in the
  re-run, unpatched, at the discovery SHA) remove the "4.6-only" unknown
  as a *build* question, and desktop collision/height-query/drive-over
  now pass under Compatibility/headless. But ADOPT requires 4.7 + PC +
  Android + collision + renderer + performance gates *together*: the
  Vulkan segfault above, the FULL_GAME hole, and the missing on-device
  evidence each independently block adoption. **Escalation condition:**
  if the Vulkan crash reproduces on any real GPU, or upstream
  confirms/does not fix it for 4.7, the verdict becomes **REJECT**.
  **Fallback (retained):** custom streamed-heightfield tiles (merged
  mesh + collision per tile) behind the terrain-height interface
  (`OSS_ADOPTION_ARCHITECTURE.md` §4.4) — the M3 pipeline must target
  that interface, not Terrain3D region formats, until a resumed S2
  passes on devices.

## 5. Checkpoint E — Traffic Sim spike S3 / G-LIC: DEFER, G-LIC BLOCKED

Clone reinspected at the exact discovery SHA `f99a9018…` outside the
repository. Licence findings (E1):

- **No root licence** (`LICENSE*`/`COPYING*` absent at the root; verified
  again in M2). Only bundled third-party licences exist
  (`third_party/clipper2/LICENSE` BSL-1.0, `third_party/nlohmann/
  LICENSE.MIT`, `third_party/doctest/LICENSE.txt`) — they license those
  components, not `core/`.
- No written author permission is on file and none was fabricated or
  solicited in this headless ticket. **G-LIC is BLOCKED**; per the ticket
  all copying/vendoring/linking/adaptation stopped here. E2 (core/Android
  build feasibility) is therefore **NOT RUN** — it is permitted only if
  E1 passes. Nothing from Traffic Sim was copied into this repository.

Source-level handedness findings (E3, inspection only — no adapted code),
confirming Ticket 004 at the pinned SHA (re-verified line-for-line in
the Ticket 005 re-run at `f99a9018…`: same sites, same wording):

- Junction default is yield-to-right: `JunctionControl::RightHand`
  ("yield to the right (European default…)"), `core/include/tsim/road_map.h:181,315`.
- Roundabouts circulate counter-clockwise as right-hand traffic
  (`road_map.h:233`).
- Lane-change bias is keep-right: `gain += left ? -0.1 : 0.1; // keep
  right unless overtaking` (`core/src/traffic.cpp:1630`).
- Profile lane ordering is fixed `[sidewalk/parking][backward][forward]
  [parking/sidewalk]` from→to (`road_map.h:124`), signal plans carry
  `right_on_red` EU rules, connectors are enumerated counter-clockwise,
  and the core is 2D y-down (`Vec2::right()` semantics in `types.h:43`)
  needing a 2D→3D pose/elevation adapter. No global handedness flag
  exists; left-hand support would be a forking spike (S5), not a toggle
  we can assume.

- **Verdict: DEFER** (a specific permission is genuinely pending; REJECT
  requires denial or an exhausted defined enquiry, neither of which has
  happened). **Fallback (retained):** a Red Dust-owned simulation core
  behind the same adapter contract (`OSS_ADOPTION_ARCHITECTURE.md` §4.3),
  using the Ticket-004 fixture shapes (priority/signal/roundabout/zebra/
  parking-bus) as acceptance tests. Editor/game/economy code was not
  considered for import in any branch.

## 6. Checkpoint F — Platform decision record

| # | Decision | Status |
|---|---|---|
| 1 | Renderer for PC | **Deferred** — no iGPU measurement exists. Exportable ≠ qualified. |
| 2 | Renderer for Android | **Deferred** — no physical-device measurement. (Template default is Mobile; that is an inheritance, not a decision.) |
| 3 | One shared renderer vs per-platform | **Deferred** — depends on (1)(2). The codebase already tolerates both (per-feature quality degradation, §B4). |
| 4 | Minimum Android class / PC GPU class | **Deferred** — deciding from RAM or llvmpipe numbers would be fabrication. Candidates must be *designated*, then measured (§10). |
| 5 | Low/Medium/High defaults per platform | **Deferred per platform** — both currently boot Medium (M1 skeleton, values unchanged); Android-first-boot preset is a device-gated choice. |
| 6 | Texture/shadow/SSAO/glow/MSAA/scale budgets | **Partially evidenced:** SSAO absent on Mobile, present Forward+/Compatibility; glow present on all three (engine-measured). Numeric budgets await device rows. ETC2/ASTC import is on (Android requirement). |
| 7 | Memory budget / sustained frame-time target | **Deferred** — no sustained device data; none invented. |
| 8 | Terrain path | **Custom streamed-heightfield fallback retained**; Terrain3D DEFER (§D, now with desktop fixture evidence + a reproduced Vulkan segfault on llvmpipe that becomes REJECT if seen on real GPUs). M3 must target the height interface, not a vendor format. |
| 9 | Traffic path | **Red Dust-owned core fallback retained**; Traffic Sim DEFER/G-LIC BLOCKED (§E). |
| 10 | Export toolchain | **Proven locally (and reproduced byte-identically for the desktop binaries in the re-run):** pinned Godot 4.7 editor + checksum-verified templates, `tools/export_builds.sh`, CI job (hosted confirmation rides on A1). Debug-signed arm64 APK only; no store path claimed. Raw-data exclusion (`docs/benchmarks/raw/*`) added after the re-run found `summary.csv` shipping as a Translation resource. |
| 11 | Touch architecture | **Implemented** (InputMap adapter, §C); on-device acceptance open. |
| 12 | Unsupported features / risks | SSAO on Mobile; emulator SwiftShader presentation failure (env-specific, §A2); `project.godot` renderer setting vs Android-template Mobile default must be reconciled explicitly when (2) is decided; benchmark JSON renderer field reads ProjectSettings under CLI overrides (documented in the matrix doc). |
| 13 | Open gates / next evidence | A1 hosted green; B3 physical Android + iGPU-PC matrices with sustained runs; C3 on-device touch flow; D resumed only with devices; E author licence enquiry. Exact operator protocol: §10. |

## 7. Acceptance matrix (Ticket §9)

| Gate | Required evidence | Exact evidence produced | Environment/device | Result | Reason / next action |
|---|---|---|---|---|---|
| A1 hosted CI green | Hosted `validate.yml` green incl. negative test + artifacts | Hosted run 52565899234: validation job 162644948786 and exports job 162644948231 both succeeded; all listed steps completed | darkian-kestrel/Red-Dust Actions mirror | **PASS** | Closed; retain mirror/canonical publication workflow |
| A2 desktop release export + DevCapture gate | Real release export booted, harness inert | Linux release export produced; Xvfb boot log: scene loaded, `DevCapture: disabled in release`, `--walk` ran no test (timeout-kill) | Local VM, llvmpipe (boot smoke only) | **PASS** (local) | Hosted `exports` job re-proves it on A1 |
| A2 Android export installed + launched | APK installs and launches on emulator/device | Debug-signed arm64 APK produced + `apksigner`-verified; installed on Android 15 x86_64 emulator, launched, resumed, main loop started; **presentation failed** (`VkResult error 5`, 7 frames, black screenshots). Re-run: prescribed `-gpu swiftshader` retry (3 attempts) — install/launch/process-alive reproduced, but 1–3 present errors per launch, 4–8 frames total, screenshots show only system dialogs/ANR over black; one attempt SIGKILLed under CPU contention (environment, `exit-info` status 9) | Emulator (SwiftShader, arm64 translation) — smoke only | **BLOCKED** | Physical device (or proven emulator GPU path); black-screen launch is not a pass |
| A3 GUT pinned/green/excluded | Pinned commit, tests green, absent from release | Pin `aeb5d4f3…` v9.7.1 MIT vendored; 10 tests/75 asserts green exit 0 locally (exit 1 verified on failure); 0 GUT/test strings in release PCK | Local headless Godot 4.7 | **PASS** (local) | Hosted confirmation rides on A1 |
| B1 export config + reproducible builds | Presets for Win/Linux/Android arm64, pinned templates, fail-loud script | `export_presets.cfg` + `tools/export_builds.sh` + CI `exports` job; all three artefacts produced locally with checksums (§A2 table) | Local VM (JDK 17, SDK build-tools 35/36) | **PASS** (local) | Hosted build confirmation rides on A1; no AAB/store claim |
| B3 real Android renderer matrix + sustained | Physical low-end phone, 3 renderers, 10–15 min sustained | llvmpipe software smoke only (`docs/benchmarks/raw/`); emulator launch smoke (§A2) | No physical device | **BLOCKED** | Operator protocol §10 on a designated minimum-class phone |
| B3 real iGPU-PC matrix + sustained | Native PC with identified iGPU, 3 renderers, sustained | llvmpipe software smoke only | No GPU in this environment | **BLOCKED** | Same protocol on a designated iGPU PC |
| B4 quality presets per renderer | Apply/read-back/restore validated per renderer; honest degradation | Corrected per-feature map from engine warnings; `--quality-check` + GUT green on configured Forward+; mobile/compatibility CLI smoke runs (§B4) | Local llvmpipe, configured renderer Forward+ | **PASS** (with recorded CLI-override limitation) | Re-validate on the chosen device renderers when B3 closes |
| C touch flow on real Android | Walk→enter→drive→exit→pause/resume on device | Prototype implemented + GUT adapter tests; emulator launch only (black frames) | No physical device | **BLOCKED** | Operator checklist §C3 |
| D Terrain3D 4.7 desktop/Android + fixture | Build both targets, collision/renderer/perf fixture | Desktop + Android arm64 builds at pin **succeeded unpatched** for API 4.7 (both reproduced in re-run; Android needs exact NDK 28.1.13356709). **Fixture executed (re-run, desktop): PASS headless + Compatibility** (height queries exact, raycast 25/25, drops settle, drive-over crosses bump, adapter −INF outside); **Forward+/Mobile (Vulkan/llvmpipe) SEGFAULT** reproducibly at creation (3 variations); FULL_GAME collision holes + thin-fast-body tunnelling recorded as caveats; **no on-device fixture/perf run** | Local, outside repo | **BLOCKED** (verdict DEFER; REJECT if Vulkan crash reproduces on real GPU) | Resume S2 only with real-GPU/Android-device evidence; fallback custom tiles |
| E Traffic Sim licence/build/handedness | Written licence, else stop; source-level handedness | No root licence at pin (reverified); G-LIC BLOCKED, E2 not run; handedness sites listed (§E) | Source inspection at `f99a9018…` | **BLOCKED** (verdict DEFER) | Author licence enquiry (owner action); fallback owned core |
| F platform decision | Renderer/device/tier decisions from evidence | Decision record §6: exportability + SSAO map proven; renderer/min-device/tiers explicitly deferred | — | **BLOCKED** | Decided by the B3/C device evidence, then recorded here |

**M1 completion rule:** A1 hosted CI must pass; A2 desktop and A3 must
also pass. All three conditions are now met. **M1 is COMPLETE.**
**M2 completion rule:** B3/C physical-device evidence remains incomplete,
so **M2 is not complete** and no renderer/minimum-device decision is
claimed. The owner's qualitative report of smooth operation on a physical
6 GB phone is useful basic bring-up evidence but does not replace the
renderer matrix, sustained thermal run or recorded touch acceptance flow.
**M3 sequencing:** M3 may proceed independently. It must target the
Red Dust-owned terrain-height and tile contracts, preserve the custom
streamed-heightfield fallback, and avoid selecting renderer/device budgets
or Terrain3D-specific formats.

## 8. Verification actually run (local, Godot 4.7.stable.official.5b4e0cb0f)

Exact commands (from repo root; `godot` = pinned 4.7 binary):

```
godot --headless --path . --import
godot --headless --path . --script scripts/tools/list_anims.gd
godot --headless --path . --script scripts/tools/list_mats.gd
godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
xvfb-run godot --path . -- --walk        # also --drive --boost --fly
xvfb-run godot --path . -- --quality-check
xvfb-run godot --path . -- --contract-check
xvfb-run godot --path . -- --shot
xvfb-run godot --path . -- --walk --test-invert-direction   # exits 1 by design
xvfb-run godot --path . -- --benchmark --benchmark-out=<path>
```

Results (final post-change suite, §8 appendix of the ticket run):
walk/drive/boost/fly/quality/contract/shot exit 0 with the M0/M1 physics
values (walk forward 40.8 m cross 0.00; drive max/final 80.9 km/h class);
negative test exits 1 with the expected inverted-direction failure;
GUT 10/10 (75 asserts) exit 0; exports + boot smoke + PCK checks as in
§A2/B1; renderer smoke benchmarks as in
[`docs/benchmarks/M2_PLATFORM_MATRIX.md`](../benchmarks/M2_PLATFORM_MATRIX.md).
Screenshots regenerated during runs were restored
(`git checkout -- screenshots/`).

**Re-run (Ticket 005 re-run, fresh environment, same pinned binaries
checksum-verified on download):** every command above re-executed with
identical results (import/probes exit 0, GUT 10/10 exit 0,
quality/contract/walk/drive/boost/fly/shot PASS, negative test exit 1,
benchmark smoke exit 0); `tools/export_builds.sh all` exit 0 with
desktop binary hashes identical to the first run; Linux release boot
smoke re-run after the preset exclusion fix (timeout-kill 124,
`DevCapture: disabled in release`, scene loaded, no test ran); PCK
checks: 0 `addons/gut`, 0 `tests/test_`, 0 `benchmarks/raw`. Additional
re-run commands: Terrain3D `scons` desktop + Android builds (§D),
isolated fixture runs (`godot --headless --path <fixture>`, plus
`--rendering-method mobile|gl_compatibility` under Xvfb, plus `--probe`
collision grids), emulator install/launch/logcat/gfxinfo/screencap
attempts (§A2), and the three `--benchmark` renderer rows (§B3).
At the time of the original local re-run, hosted CI had not yet been
observed. Post-publication hosted verification subsequently passed in
run 52565899234 (both jobs successful); see §0 and §1/A1.

## 9. Next recommended mega-ticket

**Ticket 006 — Harare Geographic World Pipeline v1** is now the next
Red Dust implementation ticket. It builds a reproducible, licensed,
engine-independent geographic pipeline and a real Harare slice with
roads, a left-hand directed lane graph, building footprints, elevation
data, validation and a Godot debug viewer. It must not select a final
renderer, minimum device class or Terrain3D dependency. See
[tickets/006-harare-geographic-world-pipeline.md](../../tickets/006-harare-geographic-world-pipeline.md).

M2 physical-device completion remains a parallel owner/operator task:
run the §10 protocol on designated Android and iGPU-PC hardware, record
the renderer/minimum-device decision, and complete the touch flow. Retain
the separate real-GPU Terrain3D fixture check and old Traffic Sim licence
enquiry as independent follow-ups; neither blocks Ticket 006.

## 10. Operator protocol to close B3/C (exact steps)

Artefact: CI artifact `red-dust-exports-<sha>` →
`red-dust-android-arm64-debug.apk` (or `tools/export_builds.sh android`).
Record for every row: device model/SoC/GPU/driver, OS/API level, RAM,
display resolution, Godot build (`4.7.stable.official.5b4e0cb0f`),
renderer, export type + commit SHA from `SHA256SUMS.txt`, quality preset.

1. Install/launch (as §C3 step 1); capture `adb logcat` head (renderer
   line) and a screenshot of the spawn view per renderer.
2. Steady-state route: the harness route is desktop-only, so on device
   drive the spawn road north for 60 s after a 30 s warm-up, three times
   per renderer (Forward+/Mobile/Compatibility builds). Capture with
   `adb shell dumpsys gfxinfo org.reddust.reddust framestats` before/
   after, plus `dumpsys meminfo` (PSS/peak) at the end of each run.
3. Sustained: repeat the drive loop for 10–15 min per renderer on the
   chosen candidate renderer; log skin/battery temperature where the
   device exposes it (`dumpsys battery`), and any throttling/hitch notes.
4. Touch flow: §C3 steps 2–4 verbatim.
5. PC row: same route/protocol in native Linux/Windows builds on the
   designated iGPU machine (not WSL/llvmpipe), three renderers via
   `--rendering-method`, `--benchmark` JSONs saved with the machine spec.

File the outputs under `docs/benchmarks/raw/` with the same naming and
environment-JSON discipline as the llvmpipe rows, then update §6/§7.
