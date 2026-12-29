# Red Dust — M0 Baseline Verification (Ticket 002)

Authoritative close-out report for Roadmap M0. This ticket provisioned the
pinned Godot 4.7 engine in the CI environment, ran a clean headless import,
settled the player-animation-name question from Godot's own imported data,
executed all five documented test modes plus the material probe, and made
one metadata-only change (the in-engine project name). No gameplay, world,
input, or rendering changes were made; no source code was changed at all.

- **Date:** 2026-12-29 (environment date)
- **Target repository:** HEAD `c6e97c0` ("docs: add ticket 002 baseline
  qualification") at the start of the run

---

## 1. Verdict

**Qualified, with known limitations. M0 is closed.**

The checked-in project imports cleanly on Godot 4.7, every script parses,
no resource is missing, the suspected animation-name break does not exist
in the imported data (Godot's importer strips the raw GLB's `_Loop`
suffixes — §4), and all five documented modes (`--shot`, `--walk`,
`--drive`, `--boost`, `--fly`) plus `list_mats.gd` were executed to
completion with exit code 0 and output matching the behaviour derived
from the code and README (§5). The limitations in §8 are environmental
(software rendering, no audio device in CI) or pre-existing harness
limitations already assigned to M1; none of them hides a project defect.

## 2. Environment

- **Runner/OS:** GitHub Actions `ubuntu-latest` — Ubuntu 26.04.1 LTS,
  x86_64 (`uname -m` → `x86_64`). No Godot was present initially
  (`which godot godot4 Godot` → not found), matching the Ticket 001 audit.
- **Engine:** Godot **4.7.stable.official.5b4e0cb0f** (exact output of
  `godot --version`, exit 0), standard (non-.NET) Linux build.
- **Rendering for the scenario runs:** the project is Forward+ (Vulkan
  only), and the runner has no GPU. Real rendering was provided by
  Xvfb (pre-installed, `xvfb 2:21.1.22-1ubuntu1.3`) plus Mesa's software
  Vulkan driver, installed for this run with
  `sudo apt-get install -y mesa-vulkan-drivers vulkan-tools`
  (`mesa-vulkan-drivers 26.2.4-1ubuntu1~26.04.1`). Godot reported:
  `Vulkan 1.4.354 - Forward+ - Using Device #0: Unknown - llvmpipe (LLVM 22.1.2, 256 bits)`.
  Results are therefore physics/behaviour evidence on a software rasteriser,
  not GPU performance or visual-fidelity evidence (see §8).
- **Installation source (version-pinned, no `latest`):**
  `https://github.com/godotengine/godot/releases/download/4.7-stable/Godot_v4.7-stable_linux.x86_64.zip`
  (official `godotengine/godot` 4.7-stable release, 75,664,355 bytes).
  SHA-256 of the downloaded archive, computed locally:

  ```
  0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c
  ```

  This matches the `digest` field published for that release asset in the
  GitHub release API (`GET /repos/godotengine/godot/releases/tags/4.7-stable`).
  No `.sha256` sidecar file is published for the zip asset (only for the
  source tarball), so the API digest is the published checksum used; no
  checksum was invented. The zip was unpacked to
  `/tmp/opencode/godot47/` and symlinked as `godot` on `PATH`; the binary
  itself was not committed to the repository. The reusable ticket runner
  workflow (`.github/workflows/opencode.yml`) was not modified.

## 3. Import / parse

Exact commands (clean cache first: `rm -rf .godot`), run both before and
after the project-name change in §7:

```
godot --version
godot --headless --path . --import
```

- `godot --version` → `4.7.stable.official.5b4e0cb0f`, exit **0**.
- Clean headless import → exit **0**, both runs. Full output contains no
  `error` lines (grep count 0): no script parse errors, no
  missing-resource or invalid-scene-reference errors, no import failures.
  Seven assets were (re)imported: `UAL1_Standard.glb` and the six
  screenshots. Nothing needed repair, and nothing was suppressed.
- **Errors present before changes:** none at import (the pre-change run
  was already clean; the project simply had never been imported in CI).
- **Errors repaired by this ticket:** none — there were none to repair.
- **Warnings remaining:** none from the import itself. The scenario runs
  (§5) each emit one audio warning from the runner environment (no sound
  card): `ERROR: Condition "status < 0" ... ERR_CANT_OPEN` (ALSA) and
  `WARNING: All audio drivers failed, falling back to the dummy driver.`
  The project contains no audio; this is an environment limitation, not a
  project defect, and was left visible in the logs.

## 4. Animation verification

Command (pre- and post-change, identical output):

```
godot --headless --path . --script scripts/tools/list_anims.gd
```

Exit **0**. The probe loads `res://assets/characters/UAL1_Standard.glb`
directly; the player scene instances the same GLB under `Model/`
(`scenes/player.tscn:17`), and `player.gd` reaches the player at
`$Model/AnimationPlayer`. Imported AnimationPlayer (`AnimationPlayer`,
skeleton `Skeleton3D`, 65 bones, 1 mesh) clip names, as imported by
Godot 4.7 — **43 clips**:

```
A_TPose, Crouch_Fwd, Crouch_Idle, Dance, Death01, Driving, Fixing_Kneeling,
Hit_Chest, Hit_Head, Idle, Idle_Talking, Idle_Torch, Interact, Jog_Fwd,
Jump, Jump_Land, Jump_Start, PickUp_Table, Pistol_Aim_Down,
Pistol_Aim_Neutral, Pistol_Aim_Up, Pistol_Idle, Pistol_Reload, Pistol_Shoot,
Punch_Cross, Punch_Jab, Push, Roll, Sitting_Enter, Sitting_Exit,
Sitting_Idle, Sitting_Talking, Spell_Simple_Enter, Spell_Simple_Exit,
Spell_Simple_Idle, Spell_Simple_Shoot, Sprint, Swim_Fwd, Swim_Idle,
Sword_Attack, Sword_Idle, Walk, Walk_Formal
```

**Finding: the suspected break is not real.** The raw GLB JSON names
(`Idle_Loop`, `Walk_Loop`, `Jog_Fwd_Loop`, `Sprint_Loop`, `Jump_Loop`, …)
are renamed by Godot 4.7's glTF importer (`gltf/naming_version=2` in
`assets/characters/UAL1_Standard.glb.import`), which strips the trailing
`_Loop`. Every animation name referenced by player code exists verbatim
in the imported list:

| Reference in `scripts/player.gd` | Where | Imported clip present? |
|---|---|---|
| `Idle` | `LOOPED_ANIMS`, `_ready()`, `_update_animation()` | yes |
| `Walk` | `LOOPED_ANIMS`, `_update_animation()` | yes |
| `Jog_Fwd` | `LOOPED_ANIMS`, `_update_animation()` | yes |
| `Sprint` | `LOOPED_ANIMS`, `_update_animation()` | yes |
| `Jump` | `_update_animation()` | yes |
| `Punch_Jab` | punch action | yes |

Consequently **no repair was made** (no clips renamed, no code changed).
Runtime corroboration: `--walk` ran without any animation-not-found
error, and its screenshot (§5) shows the mannequin mid-stride in the
Sprint clip at 30.6 km/h, with leg/arm pose clearly off the idle pose;
the `--shot` capture shows the Idle pose standing still. The audit's
open item (§2.1 of `BASELINE_AUDIT.md`) is closed on imported-name
evidence, per the ticket's requirement not to infer from raw GLB names.

## 5. Scenario matrix

All modes were run with the exact documented CLI, under a real (software)
Vulkan renderer via Xvfb, i.e.:

```
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . -- --<mode>
```

with `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json` and
`godot` = Godot 4.7.stable.official.5b4e0cb0f (see §9 for full
reproduction). Each mode was run **twice**: once before and once after
the project-name change (§7). Physics output was identical in both runs;
exit codes were 0 and no process timed out in either run. The table
below shows the post-change run (pre-change values were the same).

A plain `--headless` run was also tried first for `--walk`: the physics
log was identical, but screenshot capture failed under the dummy
rendering driver (`texture_2d_get` null at `dev_capture.gd:111`, then a
script error on `save_png`). That is a known property of Godot's headless
dummy driver, not a project defect; the Xvfb/llvmpipe runs above are the
authoritative ones, and the harness was not modified to hide this.

| Mode | Command suffix | Exit | Completed? | Key output (frames 60→300) | Screenshot | Visually inspected? |
|---|---|---|---|---|---|---|
| `--shot` | `-- --shot` | 0 | yes | (no test log lines; boot capture) HUD "on foot / E get in" | `screenshots/boot.png` (1280×720) | yes — mannequin in Idle pose on the spawn road, parked car beside, HUD/controls text rendered |
| `--walk` | `-- --walk` | 0 | yes | speed 30.6 km/h throughout; pos `(26.0, -0.004, -4.78)` → `(26.0, -0.004, -38.78)`, upright 1.00 every sample | `screenshots/walk.png` | yes — mannequin mid-stride (Sprint clip, SHIFT is held by this mode) heading away down the road |
| `--drive` | `-- --drive` | 0 | yes | speed 22.7 → 80.9 km/h; pos `(23.0, 0.66, -2.81)` → `(23.0, 0.69, -66.20)`, upright 1.00 | `screenshots/drive.png` | yes — red car centred in lane from chase camera, HUD 81 km/h, "E get out" |
| `--boost` | `-- --boost` | 0 | yes | speed 42.5 → 127.2 km/h (frame 240), then 107.1 km/h at frame 300 with y = 4.41; pos `(23.0, 0.66, -5.31)` → `(23.0, 4.41, -114.50)`, upright 1.00 | `screenshots/boost.png` | yes — car at 107 km/h past the ramp/helipad area, "E get out" |
| `--fly` | `-- --fly` | 0 | yes | speed 74.8 → 86.2 km/h (≈24 m/s `fly_speed`); pos `(23.0, 3.44, -144.96)` → `(23.0, 30.16, -54.40)`, upright 0.99 | `screenshots/fly.png` | yes — helicopter rotor/hull from behind, climbing over the grid, HUD showing flight speed |

Expectations checked against the implementation/README, not invented:

- **Drive direction (audit expectation):** in `--drive` and `--boost`
  the cross-axis X stays pinned at **23.0** at every sample while Z
  becomes progressively **negative** (−2.81 → −66.20 drive;
  −5.31 → −114.50 boost) — the `FORWARD := -1.0` compensation in
  `car.gd` works as documented. In `--walk`, X stays pinned at 26.0
  while Z goes negative. No cross-axis drift in any mode.
- **Boost frame 300:** y rises to 4.41 and speed falls to 107.1 km/h
  because the car crossed the spawn-road stunt ramp at
  `Vector3(23.0, 0.0, -100.0)` (`scripts/props.gd:57`) between frames
  240 and 300 and is airborne in the capture. This is designed
  behaviour, not a failure.
- **Fly:** Y climbs monotonically (3.44 → 30.16) under held
  W+SPACE as designed (`scripts/heli.gd`), X pinned at 23.0.
- Upright (`basis.y.y`) is 1.00 (0.99 in flight, cosmetic lean) in all
  samples; no vehicle ends flipped.

Regenerated screenshots were compared with the committed ones: same
viewpoints, HUD strings, and scene composition. `--drive`, `--boost`,
and `--fly` captures were byte-identical between the pre- and
post-change runs; `--shot`/`--walk` differed only in background
traffic/pedestrian placement (unseeded ambient agents), while the
player/car outputs were identical. The regenerated PNGs were inspected
and then **not committed** (the committed captures were restored), to
keep this ticket's diff free of generated-binary churn; the runs above
can be repeated to regenerate them (§9).

## 6. Material probe

```
godot --headless --path . --script scripts/tools/list_mats.gd
```

Exit **0**. Output:

```
Godot Engine v4.7.stable.official.5b4e0cb0f - https://godotengine.org

mesh: Mannequin  surfaces: 2
  surface 0: M_Main (StandardMaterial3D)
  surface 1: M_Joints (StandardMaterial3D)
```

This matches what `player.gd:_dress()` expects (surfaces 0/1,
`M_Main`/`M_Joints`), and the recoloured mannequin is visible in the
`--shot`/`--walk` captures.

## 7. Changes

| File | Change | Reason |
|---|---|---|
| `project.godot` | `config/name` `"OpenCity"` → `"Red Dust"` | M0 identity item; metadata-only, no resource paths depend on it. Verified safe: clean re-import (exit 0) and all five modes re-run post-change with identical physics output (§5). |
| `README.md` | Project-name note updated; two sentences that said M0 runtime verification was outstanding now point to this report | Documentation must match the verified state; no commands/controls changed (the documented commands are exactly the ones run). |
| `ROADMAP.md` | M0 checkboxes ticked with evidence; upstream-MIT-provenance bullet removed from M0 (project proceeds on the MIT working assumption, per Ticket 002); sequencing diagram's "licence chain" branch removed; intro no longer says nothing Godot-executing has been verified | ROADMAP must reflect only verified work; M1+ untouched. |
| `docs/audits/M0_BASELINE_VERIFICATION.md` | This report (new) | Ticket deliverable. |

Deliberately **not** changed:

- No GDScript, scene, shader, or asset changes: no defect preventing
  the baseline scenarios from working was found (the animation names
  resolve as imported, §4).
- `CREDITS.md` still says "OpenCity's code … is MIT licensed". That is a
  historical/provenance statement about the code's origin, not the
  in-engine project title; with licence-provenance investigation
  explicitly out of scope for this ticket, it was left as-is rather than
  silently reworded.
- Regenerated screenshots, the `.godot/` import cache, and the
  generated `screenshots/boost.png` were removed/restored so the diff
  contains no generated clutter.

## 8. Remaining limitations

**Environment limitations (not project defects):**

- All rendering was done by Mesa llvmpipe (software Vulkan) under Xvfb
  on a GPU-less runner. Physics, input paths, animation selection, and
  screenshot capture are genuinely exercised, but frame rates, GPU
  cost, and pixel fidelity on real hardware are not measured here.
- No audio device exists in the runner (ALSA/libpulse errors, dummy
  audio fallback in every scenario log). The project has no audio, so
  nothing is lost, but real-audio behaviour remains unverified.
- Godot's `--headless` dummy rendering driver cannot capture screenshots
  (`dev_capture.gd:111` gets a null texture). Headless *physics* logs
  work; screenshot modes need a display (Xvfb suffices, as shown).

**Project limitations (pre-existing, already sequenced in the roadmap,
not introduced or hidden by this ticket):**

- The test modes print logs but assert nothing and exit 0 even on some
  error paths — verification here was by reading the printed values
  (§5). Converting them to asserting tests with exit codes is M1.
- The debug autoload (`DevCapture`) still ships unconditionally; gating
  it is M1. Untracked-file hygiene (e.g. tracked screenshot `.import`
  files) is unchanged.

No M0 acceptance item remains open: the §5 acceptance criteria in
Ticket 002 are all met with the evidence above.

## 9. Reproduction

On a Linux x86_64 machine (the `mesa-vulkan-drivers` step is only needed
on GPU-less CI runners; on a desktop with a GPU, skip Xvfb/llvmpipe and
run the same `godot` commands directly):

```bash
# 1. Provision pinned Godot 4.7 (official 4.7-stable release)
mkdir -p /tmp/opencode/godot47 && cd /tmp/opencode/godot47
curl -fsSL -o Godot_v4.7-stable_linux.x86_64.zip \
  https://github.com/godotengine/godot/releases/download/4.7-stable/Godot_v4.7-stable_linux.x86_64.zip
sha256sum Godot_v4.7-stable_linux.x86_64.zip
# expect: 0b1a6c54c2c619c12e169fe9241edda4b81080b519451cec2984bf0d2c6cb73c
python3 -m zipfile -e Godot_v4.7-stable_linux.x86_64.zip .
chmod +x Godot_v4.7-stable_linux.x86_64
mkdir -p /tmp/opencode/bin
ln -sf "$PWD/Godot_v4.7-stable_linux.x86_64" /tmp/opencode/bin/godot
export PATH="/tmp/opencode/bin:$PATH"
godot --version   # expect: 4.7.stable.official.5b4e0cb0f

# 2. GPU-less runners only: software Vulkan + virtual display
sudo apt-get install -y mesa-vulkan-drivers
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json

# 3. Clean import and probes (from the repository root)
rm -rf .godot
godot --headless --path . --import          # expect exit 0, no errors
godot --headless --path . --script scripts/tools/list_anims.gd   # exit 0, 43 clips
godot --headless --path . --script scripts/tools/list_mats.gd    # exit 0

# 4. Baseline scenarios (expect exit 0 each; screenshots in screenshots/)
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . -- --shot
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . -- --walk
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . -- --drive
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . -- --boost
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . -- --fly
```

Expected key results: `--walk` X pinned at 26.0, Z → −38.78 at
30.6 km/h; `--drive` X pinned at 23.0, Z → −66.20 at 80.9 km/h;
`--boost` X pinned at 23.0, Z → −114.50 (airborne off the z = −100
ramp); `--fly` Y → 30.16 climbing at ≈86 km/h.
