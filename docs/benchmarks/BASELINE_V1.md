# Benchmark v1 baseline — existing 322 m map (M1)

First recorded baseline for later M2/M4/M7 comparisons. This is a
measurement on a **software renderer in CI**, not a performance claim
about any real device. Do not compare these numbers with hardware FPS.

- Raw machine-readable output: [`benchmark_v1.json`](benchmark_v1.json)
  (schema `red-dust-benchmark-v1`, generated_unix_time 1798546906)
- Reproduce:
  ```
  godot --path . -- --benchmark --benchmark-out=res://docs/benchmarks/benchmark_v1.json
  ```
  (on a GPU-less runner wrap with Xvfb + `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json`, as in
  `.github/workflows/validate.yml`; the smoke benchmark in CI writes to a
  temp path and uploads an artifact instead of overwriting this baseline)

## Route (fixed)

Spawn car at `(23, 1, 0)` entered through the normal `interact` path,
hold `move_forward` north up the spawn road (world −Z, X pinned at 23.0),
default follow camera, Medium quality preset. 300 physics frames total:
120 warm-up frames excluded, remaining 180 physics frames (nominal 3.0 s)
sampled. End state: `(23.0, 0.69, −66.20)`, 80.9 km/h — identical to the
`--drive` test, i.e. the route segment is the first ~66 m of the spawn
road, before the z = −100 stunt ramp. Ambient traffic/pedestrians are
unseeded in this build; their placement is the one documented source of
run-to-run variability (route/start/vehicle/camera/duration are fixed).

## Environment

| Field | Value |
|---|---|
| Godot | 4.7-stable (official), hash `5b4e0cb0fd279832bbdd69fed5354d4e5ad26f88` |
| OS / CPU | Linux, Intel(R) Xeon(R) 6973P-C (GitHub Actions `ubuntu-latest` runner) |
| Renderer | Forward+ on **llvmpipe (LLVM 22.1.2, 256 bits) — software Vulkan** (`software_rendering: true`) |
| Resolution / preset | 1280×720 viewport, Medium (scale 1.0, MSAA 4×, shadow atlas 4096 @ 260 m, SSAO+glow on) |

## Results (this run)

| Metric | Value |
|---|---|
| Frame-time samples | 22 (over the nominal 3.0 s sampled window) |
| Frame time average | 133.63 ms |
| Frame time p95 | 141.09 ms |
| Frame time min / max | 118.08 / 141.33 ms |
| Frame time stddev | 5.08 ms |
| Average FPS (from mean frame time) | 7.48 |
| Buckets | ≤16.7 ms: 0 · 16.7–33.3 ms: 0 · 33.3–50 ms: 0 · >50 ms: 22 |
| Draw calls (avg / max per frame) | 635.8 / 736 |
| Static memory (avg / max) | 75,761,031 B / 75,764,024 B (≈72.3 MiB) |
| Texture memory reported | 215,173,888 B (≈205.2 MiB, constant across samples) |

Notes/limits:

- Only 22 process frames fit in the sampled window because llvmpipe
  renders this scene at ~7.5 FPS; the tight distribution (stddev 5.1 ms
  on a 133.6 ms mean) makes avg/p95 usable as a *software-renderer*
  baseline, nothing more.
- Texture memory is `RENDERING_INFO_TEXTURE_MEM_USED` as reported by this
  renderer. It is a real reported value here (not zero); on renderers
  that do not report it, the JSON field would read 0 and must be treated
  as unavailable, not as zero usage.
- No metric in the JSON is estimated or fabricated; every field is either
  sampled in-process during the run or labelled `unavailable`/`unknown`
  (e.g. `rendering_device` falls back to "unavailable" when no
  RenderingDevice exists).

## What this baseline is for

M2 (renderer/device decision) and later milestones re-run the identical
benchmark command on real hardware/devices and compare rows. A future
row is only comparable if route, preset, and sampling window match this
one; environment/renderer differences must be read from the JSON header.
