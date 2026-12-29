# Red Dust — M2 Platform Matrix (Ticket 005)

Renderer/device evidence for Checkpoint B3/B4. **No physical-device
measurement exists yet.** Everything numeric below is a *software-renderer
smoke* on a GPU-less CI-class VM (Mesa llvmpipe under Xvfb), recorded so the
three renderers are at least exercised end-to-end; it is not performance
evidence for any real PC or Android device and must not be quoted as such.
The physical-device rows the ticket requires are **open gates** (see the
acceptance matrix in `docs/audits/M2_PLATFORM_QUALIFICATION.md`).

## Methodology

- Engine: Godot `4.7.stable.official.5b4e0cb0f` (standard build), project as
  committed plus M2 platform configuration (export presets, ETC2/ASTC import,
  touch adapter — none of which change gameplay physics).
- Route: the existing Ticket-003 benchmark v1 route — spawn car entered via
  the normal `interact` path, hold `move_forward` up the spawn road, default
  follow camera; 120 physics-frame warm-up excluded, 180 physics frames
  (nominal 3.0 s) sampled for process frame time, draw calls and memory
  (`docs/benchmarks/BASELINE_V1.md`). Startup/import time is not part of
  these numbers.
- Renderers varied with the CLI override `--rendering-method`
  (`forward_plus` | `mobile` | `gl_compatibility --rendering-driver opengl3`)
  under Xvfb + Mesa llvmpipe. Known reporting caveat (measured): the
  benchmark JSON's `rendering_method` field reads ProjectSettings, so the
  mobile/compatibility files still say `forward_plus`; the actual renderer
  per file is confirmed by the engine header line in each run log
  (`Forward+` / `Forward Mobile` / `Compatibility … llvmpipe`).
- Quality preset: Medium (the current visual baseline) for all three rows.

## Environment (raw metadata: `raw/environment-llvmpipe-smoke.json`)

Azure VM, headless Ubuntu Linux (kernel 7.0.0-1024-azure), 4 vCPU,
~16 GiB RAM, **no GPU** — Mesa llvmpipe software Vulkan/OpenGL under Xvfb.
This is deliberately labelled everywhere as software-renderer smoke.

## Results (raw data: `raw/llvmpipe-*.json`, summary: `raw/summary.csv`)

| Renderer (actual) | Samples | Avg frame | p95 frame | Avg FPS | Draw calls avg | Static mem avg | Texture mem reported |
|---|---|---|---|---|---|---|---|
| Forward+ | 22 | 133.12 ms | 143.87 ms | 7.51 | 635.8 | 76,249,966 B | 215,173,888 B |
| Mobile | 22 | 132.97 ms | 144.87 ms | 7.52 | 366.7 | 70,875,578 B | 138,485,504 B |
| Compatibility | 22 | 133.41 ms | 144.51 ms | 7.50 | 718.3 | 58,430,204 B | 51,670,613 B |

(Rows regenerated in the Ticket 005 re-run on the same host class;
first-run averages were 133.97 / 132.59 / 133.70 ms — draw-call averages
identical, frame-time movement within noise.)

Reading these numbers correctly:

- All three sit at ~7.5 FPS because llvmpipe rasterises on CPU; the frame
  times measure the software rasteriser, not the renderers' GPU cost. The
  near-identical averages say nothing about which renderer a real iGPU or
  phone GPU prefers.
- Draw-call averages differ by renderer implementation path (Mobile batches
  differently) — recorded as observed, not as a device prediction.
- Only 22 samples per run: at ~7.5 FPS the fixed 180-physics-frame window
  yields few process frames. p95 over 22 samples is indicative only.
- No sustained (10–15 min) run, no thermal data, no CPU/GPU utilisation, no
  PSS/peak memory: none of that is measurable meaningfully on llvmpipe, and
  none is claimed.

## Feature availability per renderer (engine-measured, Godot 4.7)

From engine warnings/behaviour during the same runs (not documentation):

| Feature | Forward+ | Mobile | Compatibility |
|---|---|---|---|
| SSAO | available | **unavailable** — engine warns "SSAO is only available when using the Forward+ or Compatibility renderers" and ignores it | available (no warning) |
| Glow | available | available (no warning) | available (no warning) |
| MSAA 3D, resolution scale, shadow atlas/distance | applied + read back | applied + read back | applied + read back |

This corrected the M1 mapping (which assumed SSAO+glow on Forward+/Mobile
only). `scripts/quality_presets.gd` now degrades SSAO/glow **per feature**
against this map, and `--quality-check` asserts the honest read-back per
preset per renderer (Checkpoint B4). Medium keeps today's look on
Forward+; on Mobile Medium now honestly reports SSAO off (it was never
rendered there — the engine ignored it, with a warning).

## Device rows — NOT RUN (open gates)

| Required row | Status | Next evidence needed |
|---|---|---|
| Real low-end Android phone, all 3 renderers, sustained 10–15 min | **NOT RUN** — no physical device in this environment; an x86_64 emulator (Android 15, SwiftShader) was used only to install/launch-smoke the APK (see audit A2) | Operator-run protocol in `docs/audits/M2_PLATFORM_QUALIFICATION.md` §C3 with the CI-produced APK |
| Real iGPU PC (native Windows/Linux), all 3 renderers, sustained | **NOT RUN** — only llvmpipe software rendering available here | Same protocol on an identified integrated GPU |
| Terrain3D candidate under each renderer | **Fixture executed on desktop (re-run, see audit D2):** PASS headless + Compatibility; Forward+/Mobile Vulkan segfault on llvmpipe (real-GPU confirmation outstanding). **On-device rows NOT RUN** — no Android device / real GPU in this environment | S2 fixture on real GPUs + the designated Android phone if S2 is resumed |

## Decision inputs carried forward (not decisions)

- Android template defaults to the **Mobile** renderer in the produced APK
  (logcat: `renderer: mobile (ProjectSettings)`, Vulkan) even though
  `project.godot` features say Forward Plus — the per-platform renderer
  choice is therefore real configuration work for the device gate, not a
  default to inherit silently.
- The baseline scene (~636 Forward+ draw calls on the benchmark route) is
  unoptimised greybox content (hundreds of unique materials per the Ticket-001
  audit); renderer choice at M7 must be revisited on Harare-tile content.
  No minimum-device floor or FPS target is set from this data.
