#!/usr/bin/env bash
# Reproducible Harare slice rebuild (Ticket 006).
#
# Default: verify the committed clipped snapshot + pinned elevation,
# rebuild world_data/harare_slice_v1, validate. Fails loudly on any
# hash mismatch, missing tool, invalid geometry or failed validation.
#
#   tools/world_pipeline/build_harare.sh
#   tools/world_pipeline/build_harare.sh --check        # rebuild to temp, compare hashes vs committed, validate both
#   tools/world_pipeline/build_harare.sh --full-source  # download pinned PBF+elevation, re-clip, assert snapshot hash, rebuild
set -euo pipefail
cd "$(dirname "$0")/../.."
CFG="tools/world_pipeline/config.json"
SNAP="tools/world_pipeline/snapshots/clipped_harare.json.gz"
OUT="world_data/harare_slice_v1"
HGT_DIR="${WORLD_HGT_DIR:-tools/world_pipeline/snapshots/elevation}"
MODE="${1:-build}"

py() { python3 -c "$1"; }
cfg_get() { py "import json,sys; print(json.load(open('$CFG'))$1)"; }

command -v python3 >/dev/null || { echo "FAIL: python3 not found" >&2; exit 1; }
py "import pyproj, osmium, shapely" 2>/dev/null || {
  echo "FAIL: pinned Python deps missing. Install: python3 -m pip install -r tools/world_pipeline/requirements.txt" >&2; exit 1; }
test -f "$SNAP" || { echo "FAIL: clipped snapshot missing: $SNAP" >&2; exit 1; }

acquire_elevation() {
  mkdir -p "$HGT_DIR"
  local name url sha
  name="$(cfg_get "['sources']['elevation']['tiles'][0]['name']")"
  url="$(cfg_get "['sources']['elevation']['tiles'][0]['url']")"
  sha="$(cfg_get "['sources']['elevation']['tiles'][0]['sha256']")"
  if [ ! -f "$HGT_DIR/$name.hgt.gz" ]; then
    echo "Downloading pinned elevation tile $name ..."
    curl -fsSL -o "$HGT_DIR/$name.hgt.gz" "$url"
  fi
  echo "$sha  $HGT_DIR/$name.hgt.gz" | sha256sum -c - >/dev/null || {
    echo "FAIL: elevation tile SHA-256 mismatch for $name" >&2; exit 1; }
}

acquire_pbf_clip() {
  local url sha tmpdir
  url="$(cfg_get "['sources']['osm']['url']")"
  sha="$(cfg_get "['sources']['osm']['sha256']")"
  tmpdir="$(mktemp -d)"
  echo "Downloading pinned OSM snapshot ..."
  curl -fsSL -o "$tmpdir/zim.pbf" "$url"
  echo "$sha  $tmpdir/zim.pbf" | sha256sum -c - >/dev/null || { echo "FAIL: OSM SHA-256 mismatch" >&2; exit 1; }
  python3 tools/world_pipeline/clip_source.py --config "$CFG" --pbf "$tmpdir/zim.pbf" --out "$tmpdir/clip.json.gz"
  local want got
  want="$(cfg_get "['sources']['clipped_snapshot']['sha256']")"
  got="$(sha256sum "$tmpdir/clip.json.gz" | cut -d' ' -f1)"
  echo "$want  $SNAP" | sha256sum -c - >/dev/null || { echo "FAIL: committed clipped snapshot hash != config pin" >&2; exit 1; }
  if [ "$want" != "$got" ]; then
    echo "FAIL: re-clipped snapshot $got != pinned $want (clip is not deterministic or source changed)" >&2; exit 1
  fi
  rm -rf "$tmpdir"
}

acquire_elevation

case "$MODE" in
  --full-source)
    acquire_pbf_clip
    rm -rf "$OUT"
    python3 tools/world_pipeline/build_package.py --config "$CFG" --snapshot "$SNAP" --hgt-dir "$HGT_DIR" --out "$OUT"
    ;;
  --check)
    tmp="$(mktemp -d)"
    python3 tools/world_pipeline/build_package.py --config "$CFG" --snapshot "$SNAP" --hgt-dir "$HGT_DIR" --out "$tmp/pkg"
    python3 tools/world_pipeline/validate_package.py "$tmp/pkg" >/dev/null
    python3 tools/world_pipeline/validate_package.py "$OUT" >/dev/null
    (cd "$OUT" && find . -type f | sort | xargs sha256sum | sed 's| \./|  |') > "$tmp/committed.sha"
    (cd "$tmp/pkg" && find . -type f | sort | xargs sha256sum | sed 's| \./|  |') > "$tmp/rebuilt.sha"
    if ! diff -u "$tmp/committed.sha" "$tmp/rebuilt.sha"; then
      echo "FAIL: rebuilt package differs from committed package (determinism)" >&2; rm -rf "$tmp"; exit 1
    fi
    echo "Determinism check OK: rebuilt package is byte-identical to committed package."
    rm -rf "$tmp"
    ;;
  build)
    rm -rf "$OUT"
    python3 tools/world_pipeline/build_package.py --config "$CFG" --snapshot "$SNAP" --hgt-dir "$HGT_DIR" --out "$OUT"
    python3 tools/world_pipeline/validate_package.py "$OUT"
    ;;
  *)
    echo "usage: build_harare.sh [--check|--full-source]" >&2; exit 2 ;;
esac
echo "OK: $OUT"
