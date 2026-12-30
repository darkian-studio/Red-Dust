class_name WorldPackageReader
extends RefCounted
## Engine-side reader for the Red Dust world-tile package (schema 1.x).
## This is the ONLY Godot-side parser of package data: the dev viewer and
## tests consume it, never a second ad-hoc parser. Rules live in
## docs/world-data/SCHEMA.md; the offline validator
## (tools/world_pipeline/validate_package.py) checks the same contract.
## Coordinates here are package-local EN metres (x east, y north);
## conversion to Godot space is GodotX=x, GodotY=elevation, GodotZ=-y.

var manifest: Dictionary = {}
var tiles: Dictionary = {}        # tile_id -> tile dictionary
var terrain: Dictionary = {}      # tile_id -> {"values": PackedFloat32Array, "mask": PackedByteArray}
var segments_by_id: Dictionary = {}
var lanes_by_id: Dictionary = {}
var connectors: Array = []
var buildings: Array = []
var graph_nodes_by_id: Dictionary = {}
var load_error: String = ""


static func decode_f32_le(bytes: PackedByteArray, offset: int) -> float:
	## Pure-math IEEE-754 binary32 little-endian decode (endianness-safe).
	var bits: int = 0
	for i in range(4):
		bits |= int(bytes[offset + i]) << (8 * i)
	var sign := -1.0 if (bits >> 31) & 1 else 1.0
	var exp := (bits >> 23) & 0xFF
	var mant := bits & 0x7FFFFF
	if exp == 255:
		return NAN if mant != 0 else sign * INF
	if exp == 0:
		return sign * (float(mant) / 8388608.0) * pow(2.0, -126)
	return sign * (1.0 + float(mant) / 8388608.0) * pow(2.0, float(exp) - 127)


static func read_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return JSON.parse_string(text)


func load_package(dir_path: String) -> bool:
	manifest = {}
	tiles = {}
	terrain = {}
	segments_by_id = {}
	lanes_by_id = {}
	connectors = []
	buildings = []
	graph_nodes_by_id = {}
	load_error = ""
	var m = read_json(dir_path + "/manifest.json")
	if m == null or not (m is Dictionary):
		load_error = "manifest.json missing or unreadable"
		return false
	manifest = m
	var ver := str(manifest.get("schema_version", ""))
	if not ver.begins_with("1."):
		load_error = "unrecognised schema_version: " + ver
		return false
	for tinfo in manifest.get("tiles", []):
		var tid := str(tinfo.get("tile_id", ""))
		var tile = read_json("%s/tiles/%s.json" % [dir_path, tid])
		if tile == null or not (tile is Dictionary):
			load_error = "tile missing/unreadable: " + tid
			return false
		tiles[tid] = tile
		var tr: Dictionary = tile.get("terrain", {})
		var raw := FileAccess.get_file_as_bytes(dir_path + "/" + str(tr.get("file", "")))
		var mask := FileAccess.get_file_as_bytes(dir_path + "/" + str(tr.get("nodata_file", "")))
		var n := int(tr.get("samples_x", 0)) * int(tr.get("samples_y", 0))
		if raw.size() != n * 4 or mask.size() != n:
			load_error = "terrain size mismatch in tile " + tid
			return false
		var values := PackedFloat32Array()
		values.resize(n)
		for i in range(n):
			values[i] = decode_f32_le(raw, i * 4)
		terrain[tid] = {"values": values, "mask": mask}
		for rec in tile.get("segments", []):
			segments_by_id[str(rec.get("id", ""))] = rec
		for rec in tile.get("lanes", []):
			lanes_by_id[str(rec.get("id", ""))] = rec
		for rec in tile.get("graph_nodes", []):
			graph_nodes_by_id[str(rec.get("id", ""))] = rec
		connectors.append_array(tile.get("connectors", []))
		buildings.append_array(tile.get("buildings", []))
	return true


func height_at_local(x: float, y: float) -> float:
	## Bilinear height query, SCHEMA.md section 6 semantics. NAN = no-data/outside.
	var ts := float(manifest.get("tile_size_m", 1000))
	var tx := int(floor(x / ts))
	var ty := int(floor(y / ts))
	var tid := "t%d_%d" % [tx, ty]
	if not terrain.has(tid):
		return NAN
	var vals: PackedFloat32Array = terrain[tid]["values"]
	var mask: PackedByteArray = terrain[tid]["mask"]
	var col := (x - float(tx) * ts) / 10.0
	var row := 100.0 - (y - float(ty) * ts) / 10.0
	if col < 0.0 or row < 0.0 or col > 100.0 or row > 100.0:
		return NAN
	var c0 := int(floor(col))
	var r0 := int(floor(row))
	var c1 := mini(c0 + 1, 100)
	var r1 := mini(r0 + 1, 100)
	if mask[r0 * 101 + c0] or mask[r0 * 101 + c1] or mask[r1 * 101 + c0] or mask[r1 * 101 + c1]:
		return NAN
	var fc := col - float(c0)
	var fr := row - float(r0)
	var a := vals[r0 * 101 + c0]
	var b := vals[r0 * 101 + c1]
	var c := vals[r1 * 101 + c0]
	var d := vals[r1 * 101 + c1]
	if is_nan(a) or is_nan(b) or is_nan(c) or is_nan(d):
		return NAN
	return a * (1.0 - fc) * (1.0 - fr) + b * fc * (1.0 - fr) + c * (1.0 - fc) * fr + d * fc * fr


func godot_pos(x: float, y: float, lift: float = 0.0) -> Vector3:
	var h := height_at_local(x, y)
	if is_nan(h):
		h = 0.0
	return Vector3(x, h + lift, -y)
