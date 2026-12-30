class_name WorldPackageReader
extends RefCounted
## Engine-side reader for the Red Dust world-tile package (schema 1.x).
## This is the ONLY Godot-side parser of package data: runtime, viewer and
## tests consume it, never a second ad-hoc parser. Rules live in
## docs/world-data/SCHEMA.md; the offline validator
## (tools/world_pipeline/validate_package.py) checks the same contract.
## Coordinates here are package-local EN metres (x east, y north);
## conversion to Godot space is GodotX=x, GodotY=elevation, GodotZ=-y.
##
## Ticket 007 lazy design (replaces the eager-only Ticket 006 reader while
## keeping its public surface: `load_package()` still populates
## segments_by_id/lanes_by_id/connectors/buildings/graph_nodes_by_id for the
## dev viewer and older tests):
##  * `load_index(dir)` validates the manifest + schema version, builds the
##    tile index (bounds/neighbours/paths) and a package-wide lightweight
##    feature index: for every feature ID its owning tile, plus small
##    summaries (lane endpoints in travel order, segment class/width,
##    connector by-lane links, building centroid/bounds/height provenance).
##    Full feature records and terrain are NOT retained by the index scan.
##  * `load_tile(tid)` loads one tile's JSON + terrain on demand (idempotent:
##    a second request is a counted no-op), validating binary sizes.
##  * `unload_tile(tid)` drops that tile's payload records and terrain
##    without touching the package-wide index, so identity/ownership remain
##    resolvable across unload (a later `ensure_feature_loaded` reloads).
##  * `height_at_local` on an unloaded tile returns NAN explicitly — never
##    an invented 0. Callers that may load use `ensure_height_at_local`.
##    `godot_pos` keeps its Ticket 006 visualisation fallback (0 on NAN)
##    for the developer viewer only; production building code must use
##    `godot_pos_strict` / builder height policies, never `godot_pos`.

var manifest: Dictionary = {}
var package_dir: String = ""
var tiles: Dictionary = {}        # tile_id -> tile dictionary (resident only)
var terrain: Dictionary = {}      # tile_id -> {"values": PackedFloat32Array, "mask": PackedByteArray} (resident only)
var segments_by_id: Dictionary = {}   # resident records only
var lanes_by_id: Dictionary = {}      # resident records only
var connectors: Array = []            # resident records only
var buildings: Array = []             # resident records only
var graph_nodes_by_id: Dictionary = {}  # resident records only
var load_error: String = ""

# Package-wide index (survives tile unload).
var tile_index: Dictionary = {}       # tile_id -> {tx, ty, bounds_local, neighbours}
var tile_order: Array = []            # manifest order (deterministic)
var feature_owner: Dictionary = {}    # feature_id -> owning tile_id
var lane_summaries: Dictionary = {}   # lane_id -> lightweight summary
var segment_summaries: Dictionary = {}
var node_summaries: Dictionary = {}
var building_summaries: Dictionary = {}
var connectors_by_from_lane: Dictionary = {}  # lane_id -> Array[connector_id]
var connectors_by_to_lane: Dictionary = {}
var payload_bytes: Dictionary = {}    # tile_id -> estimated resident bytes (json + terrain)

# Per-tile payload bookkeeping for clean unload.
var _tile_record_ids: Dictionary = {}  # tile_id -> {segments:[], lanes:[], nodes:[]}

# Instrumentation (see docs/world-runtime/STREAMING.md).
var stat_load_requests := 0
var stat_duplicate_requests := 0
var stat_tile_loads := 0
var stat_tile_unloads := 0
var stat_load_failures := 0
var last_tile_load_ms: Dictionary = {}  # tile_id -> msec of last load (parse+read)


static func decode_f32_le(bytes: PackedByteArray, offset: int) -> float:
	## Pure-math IEEE-754 binary32 little-endian decode (endianness-safe).
	var bits: int = int(bytes[offset]) | (int(bytes[offset + 1]) << 8) | (int(bytes[offset + 2]) << 16) | (int(bytes[offset + 3]) << 24)
	return decode_f32_bits(bits)


static func decode_f32_bits(bits_in: int) -> float:
	## Decode a float32 from its 32-bit pattern (masked to 32 bits).
	var bits: int = bits_in & 0xFFFFFFFF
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


func _fail(msg: String) -> bool:
	load_error = msg
	stat_load_failures += 1
	return false


func load_index(dir_path: String) -> bool:
	## Validate manifest/schema and build the package-wide lightweight index.
	## Does not retain full tile payloads. Returns false with load_error set
	## on any missing/corrupt input (safe failure state: index cleared).
	manifest = {}
	package_dir = dir_path
	tiles = {}
	terrain = {}
	segments_by_id = {}
	lanes_by_id = {}
	connectors = []
	buildings = []
	graph_nodes_by_id = {}
	tile_index = {}
	tile_order = []
	feature_owner = {}
	lane_summaries = {}
	segment_summaries = {}
	node_summaries = {}
	building_summaries = {}
	connectors_by_from_lane = {}
	connectors_by_to_lane = {}
	payload_bytes = {}
	_tile_record_ids = {}
	load_error = ""
	var m = read_json(dir_path + "/manifest.json")
	if m == null or not (m is Dictionary):
		return _fail("manifest.json missing or unreadable")
	manifest = m
	var ver := str(manifest.get("schema_version", ""))
	if not ver.begins_with("1."):
		return _fail("unrecognised schema_version: " + ver)
	if not manifest.has("tiles") or (manifest["tiles"] as Array).is_empty():
		return _fail("manifest declares no tiles")
	for tinfo in manifest.get("tiles", []):
		var tid := str(tinfo.get("tile_id", ""))
		if tid == "":
			return _fail("manifest tile without tile_id")
		tile_index[tid] = {
			"tx": int(tinfo.get("tx", 0)),
			"ty": int(tinfo.get("ty", 0)),
			"bounds_local": tinfo.get("bounds_local", {}),
			"neighbours": tinfo.get("neighbours", {}),
		}
		tile_order.append(tid)
	# Index scan: parse each tile once, keep only IDs + lightweight summaries.
	for tid in tile_order:
		var tile = read_json("%s/tiles/%s.json" % [dir_path, tid])
		if tile == null or not (tile is Dictionary):
			return _fail("tile missing/unreadable during index: " + tid)
		_index_tile(tile, tid)
	return true


func _index_tile(tile: Dictionary, tid: String) -> void:
	for rec in tile.get("graph_nodes", []):
		var nid := str(rec.get("id", ""))
		if nid == "":
			continue
		feature_owner[nid] = tid
		node_summaries[nid] = {
			"position_local": rec.get("position_local", []),
			"level": int(rec.get("level", 0)),
			"junction_kind": str(rec.get("junction_kind", "")),
			"tile_id": tid,
		}
	for rec in tile.get("segments", []):
		var sid := str(rec.get("id", ""))
		if sid == "":
			continue
		feature_owner[sid] = tid
		segment_summaries[sid] = {
			"road_class": str(rec.get("road_class", "")),
			"width_m": float(rec.get("width_m", 0.0)),
			"oneway": str(rec.get("oneway", "none")),
			"level": int(rec.get("level", 0)),
			"speed_limit_kmh": rec.get("speed_limit_kmh", null),
			"tile_id": tid,
		}
	for rec in tile.get("lanes", []):
		var lid := str(rec.get("id", ""))
		if lid == "":
			continue
		feature_owner[lid] = tid
		var pts: Array = rec.get("geometry_local", [])
		var from_pt: Array = []
		var to_pt: Array = []
		if pts.size() >= 2:
			if str(rec.get("direction", "forward")) == "forward":
				from_pt = pts[0]
				to_pt = pts[pts.size() - 1]
			else:
				from_pt = pts[pts.size() - 1]
				to_pt = pts[0]
		var length := 0.0
		for i in range(pts.size() - 1):
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			length += Vector2(float(b[0]) - float(a[0]), float(b[1]) - float(a[1])).length()
		lane_summaries[lid] = {
			"segment_id": str(rec.get("segment_id", "")),
			"direction": str(rec.get("direction", "forward")),
			"travel_sign": int(rec.get("travel_sign", 1)),
			"width_m": float(rec.get("width_m", 0.0)),
			"offset_m": float(rec.get("offset_m", 0.0)),
			"from_local": from_pt,
			"to_local": to_pt,
			"length_m": length,
			"tile_id": tid,
		}
	for rec in tile.get("connectors", []):
		var cid := str(rec.get("id", ""))
		if cid == "":
			continue
		feature_owner[cid] = tid
		var fl := str(rec.get("from_lane", ""))
		var tl := str(rec.get("to_lane", ""))
		if not connectors_by_from_lane.has(fl):
			connectors_by_from_lane[fl] = []
		(connectors_by_from_lane[fl] as Array).append(cid)
		if not connectors_by_to_lane.has(tl):
			connectors_by_to_lane[tl] = []
		(connectors_by_to_lane[tl] as Array).append(cid)
	for rec in tile.get("buildings", []):
		var bid := str(rec.get("id", ""))
		if bid == "":
			continue
		feature_owner[bid] = tid
		var fp: Array = rec.get("footprint_local", [])
		var minx := INF
		var miny := INF
		var maxx := -INF
		var maxy := -INF
		for p in fp:
			var pa: Array = p
			if pa.size() < 2:
				continue
			minx = minf(minx, float(pa[0]))
			miny = minf(miny, float(pa[1]))
			maxx = maxf(maxx, float(pa[0]))
			maxy = maxf(maxy, float(pa[1]))
		var holes: Array = rec.get("holes_local", [])
		building_summaries[bid] = {
			"centroid_local": rec.get("centroid_local", []),
			"bounds_local": [minx, miny, maxx, maxy] if fp.size() > 0 else [],
			"height_m": float(rec.get("height_m", 0.0)),
			"height_provenance": str(rec.get("height_provenance", "")),
			"base_elevation_m": rec.get("base_elevation_m", null),
			"hole_count": holes.size(),
			"tile_id": tid,
		}
	for rec in tile.get("pedestrian", []):
		var pid := str(rec.get("id", ""))
		if pid != "":
			feature_owner[pid] = tid


func load_tile(tile_id: String) -> bool:
	## Load one tile's full records + terrain. Idempotent: loading an
	## already-resident tile is a counted no-op returning true.
	stat_load_requests += 1
	if tiles.has(tile_id):
		stat_duplicate_requests += 1
		return true
	if not tile_index.has(tile_id):
		return _fail("unknown tile_id: " + tile_id)
	var t0 := Time.get_ticks_msec()
	var tile = read_json("%s/tiles/%s.json" % [package_dir, tile_id])
	if tile == null or not (tile is Dictionary):
		return _fail("tile missing/unreadable: " + tile_id)
	var tr: Dictionary = tile.get("terrain", {})
	var sx := int(tr.get("samples_x", 0))
	var sy := int(tr.get("samples_y", 0))
	if sx <= 0 or sy <= 0:
		return _fail("terrain samples_x/samples_y missing in tile " + tile_id)
	var raw := FileAccess.get_file_as_bytes(package_dir + "/" + str(tr.get("file", "")))
	var mask := FileAccess.get_file_as_bytes(package_dir + "/" + str(tr.get("nodata_file", "")))
	var n := sx * sy
	if raw.size() != n * 4 or mask.size() != n:
		return _fail("terrain size mismatch in tile %s (values %d/%d bytes, mask %d/%d)" % [tile_id, raw.size(), n * 4, mask.size(), n])
	var values := PackedFloat32Array()
	values.resize(n)
	for i in range(n):
		values[i] = decode_f32_bits(raw.decode_s32(i * 4))
	tiles[tile_id] = tile
	terrain[tile_id] = {"values": values, "mask": mask, "samples_x": sx, "samples_y": sy}
	var seg_ids: Array = []
	var lane_ids: Array = []
	var node_ids: Array = []
	for rec in tile.get("segments", []):
		var rid := str(rec.get("id", ""))
		segments_by_id[rid] = rec
		seg_ids.append(rid)
	for rec in tile.get("lanes", []):
		var rid := str(rec.get("id", ""))
		lanes_by_id[rid] = rec
		lane_ids.append(rid)
	for rec in tile.get("graph_nodes", []):
		var rid := str(rec.get("id", ""))
		graph_nodes_by_id[rid] = rec
		node_ids.append(rid)
	_tile_record_ids[tile_id] = {"segments": seg_ids, "lanes": lane_ids, "nodes": node_ids}
	connectors.append_array(tile.get("connectors", []))
	buildings.append_array(tile.get("buildings", []))
	payload_bytes[tile_id] = raw.size() + mask.size() + _estimate_json_bytes(tile)
	stat_tile_loads += 1
	last_tile_load_ms[tile_id] = Time.get_ticks_msec() - t0
	return true


func _estimate_json_bytes(tile: Dictionary) -> int:
	## Defensible resident-size estimate component: byte length of the
	## tile's feature arrays as serialised (not exact GDScript memory).
	var approx := 0
	for key in ["segments", "lanes", "connectors", "buildings", "graph_nodes", "pedestrian"]:
		approx += JSON.stringify(tile.get(key, [])).length()
	return approx


func unload_tile(tile_id: String) -> bool:
	## Drop one resident tile payload. Index/ownership data survives.
	if not tiles.has(tile_id):
		return false
	var ids: Dictionary = _tile_record_ids.get(tile_id, {})
	for rid in ids.get("segments", []):
		segments_by_id.erase(str(rid))
	for rid in ids.get("lanes", []):
		lanes_by_id.erase(str(rid))
	for rid in ids.get("nodes", []):
		graph_nodes_by_id.erase(str(rid))
	_tile_record_ids.erase(tile_id)
	connectors = connectors.filter(func(c) -> bool: return str((c as Dictionary).get("tile_id", "")) != tile_id)
	buildings = buildings.filter(func(c) -> bool: return str((c as Dictionary).get("tile_id", "")) != tile_id)
	tiles.erase(tile_id)
	terrain.erase(tile_id)
	stat_tile_unloads += 1
	return true


func is_tile_loaded(tile_id: String) -> bool:
	return tiles.has(tile_id)


func loaded_tile_ids() -> Array:
	## Resident tile IDs in deterministic (ty, tx) order.
	var ids: Array = tiles.keys()
	ids.sort_custom(func(a, b) -> bool:
		var ta: Dictionary = tile_index.get(str(a), {})
		var tb: Dictionary = tile_index.get(str(b), {})
		var ya := int(ta.get("ty", 0))
		var yb := int(tb.get("ty", 0))
		if ya != yb:
			return ya < yb
		return int(ta.get("tx", 0)) < int(tb.get("tx", 0)))
	return ids


func load_package(dir_path: String) -> bool:
	## Back-compatible eager load (Ticket 006 semantics): index + every tile.
	if not load_index(dir_path):
		return false
	for tid in tile_order:
		if not load_tile(str(tid)):
			return false
	return true


func feature_tile(feature_id: String) -> String:
	## Owning tile of any feature ID from the package-wide index ("" if unknown).
	return str(feature_owner.get(feature_id, ""))


func ensure_feature_loaded(feature_id: String) -> bool:
	## Load the owning tile of a feature ID (cross-tile resolution).
	if lanes_by_id.has(feature_id) or segments_by_id.has(feature_id) or graph_nodes_by_id.has(feature_id):
		return true
	var tid := feature_tile(feature_id)
	if tid == "":
		return false
	return load_tile(tid)


func get_segment_rec(segment_id: String) -> Dictionary:
	if not ensure_feature_loaded(segment_id):
		return {}
	return segments_by_id.get(segment_id, {})


func get_lane_rec(lane_id: String) -> Dictionary:
	if not ensure_feature_loaded(lane_id):
		return {}
	return lanes_by_id.get(lane_id, {})


func get_node_rec(node_id: String) -> Dictionary:
	if not ensure_feature_loaded(node_id):
		return {}
	return graph_nodes_by_id.get(node_id, {})


func get_connector_rec(connector_id: String) -> Dictionary:
	if not ensure_feature_loaded(connector_id):
		return {}
	for c in connectors:
		var cd: Dictionary = c
		if str(cd.get("id", "")) == connector_id:
			return cd
	return {}


func get_building_rec(building_id: String) -> Dictionary:
	if not ensure_feature_loaded(building_id):
		return {}
	for b in buildings:
		var bd: Dictionary = b
		if str(bd.get("id", "")) == building_id:
			return bd
	return {}


func tile_size_m() -> float:
	return float(manifest.get("tile_size_m", 1000))


func package_extent_m() -> Vector2:
	var ext: Dictionary = manifest.get("local_frame", {}).get("package_extent_local_m", {})
	return Vector2(float(ext.get("width", float(tile_order.size()) * tile_size_m())), float(ext.get("height", 0)))


func tile_id_at_local(x: float, y: float) -> String:
	var ts := tile_size_m()
	var tx := int(floor(x / ts))
	var ty := int(floor(y / ts))
	# Exact package-max edge belongs to the last tile (its 101st sample).
	var ext := package_extent_m()
	if is_equal_approx(x, ext.x):
		tx = int(floor((ext.x - 0.001) / ts))
	if is_equal_approx(y, ext.y):
		ty = int(floor((ext.y - 0.001) / ts))
	var tid := "t%d_%d" % [tx, ty]
	return tid if tile_index.has(tid) else ""


func tile_id_at_godot(pos: Vector3) -> String:
	return tile_id_at_local(pos.x, -pos.z)


func local_from_godot(pos: Vector3) -> Vector2:
	return Vector2(pos.x, -pos.z)


func height_at_local(x: float, y: float) -> float:
	## Bilinear height query, SCHEMA.md section 6 semantics. NAN = no-data,
	## outside the package, or owning tile not resident (explicit; the
	## caller decides whether to load). Never invents a value.
	var tid := tile_id_at_local(x, y)
	if tid == "" or not terrain.has(tid):
		return NAN
	var tr: Dictionary = terrain[tid]
	var vals: PackedFloat32Array = tr["values"]
	var mask: PackedByteArray = tr["mask"]
	var sx := int(tr.get("samples_x", 101))
	var sy := int(tr.get("samples_y", 101))
	var ts := tile_size_m()
	var info: Dictionary = tile_index[tid]
	var tx := int(info.get("tx", 0))
	var ty := int(info.get("ty", 0))
	var spacing := ts / float(sx - 1)
	var col := (x - float(tx) * ts) / spacing
	var row := float(sy - 1) - (y - float(ty) * ts) / spacing
	if col < 0.0 or row < 0.0 or col > float(sx - 1) or row > float(sy - 1):
		return NAN
	var c0 := int(floor(col))
	var r0 := int(floor(row))
	var c1 := mini(c0 + 1, sx - 1)
	var r1 := mini(r0 + 1, sy - 1)
	if mask[r0 * sx + c0] or mask[r0 * sx + c1] or mask[r1 * sx + c0] or mask[r1 * sx + c1]:
		return NAN
	var fc := col - float(c0)
	var fr := row - float(r0)
	var a := vals[r0 * sx + c0]
	var b := vals[r0 * sx + c1]
	var c := vals[r1 * sx + c0]
	var d := vals[r1 * sx + c1]
	if is_nan(a) or is_nan(b) or is_nan(c) or is_nan(d):
		return NAN
	return a * (1.0 - fc) * (1.0 - fr) + b * fc * (1.0 - fr) + c * (1.0 - fc) * fr + d * fc * fr


func ensure_height_at_local(x: float, y: float) -> float:
	## height_at_local that loads the owning tile on demand first.
	var tid := tile_id_at_local(x, y)
	if tid != "" and not terrain.has(tid):
		if not load_tile(tid):
			return NAN
	return height_at_local(x, y)


func sample_height_raw(tile_id: String, row: int, col: int) -> float:
	## Raw (non-interpolated) sample of a resident tile; NAN if unloaded/no-data.
	if not terrain.has(tile_id):
		return NAN
	var tr: Dictionary = terrain[tile_id]
	var sx := int(tr.get("samples_x", 101))
	var sy := int(tr.get("samples_y", 101))
	if row < 0 or col < 0 or row >= sy or col >= sx:
		return NAN
	var idx := row * sx + col
	if (tr["mask"] as PackedByteArray)[idx]:
		return NAN
	return float((tr["values"] as PackedFloat32Array)[idx])


func godot_pos(x: float, y: float, lift: float = 0.0) -> Vector3:
	## Ticket 006 visualisation helper ONLY (dev viewer): missing height
	## falls back to 0. Production runtime code must not use this; see
	## godot_pos_strict and the tile builder's explicit no-data policy.
	var h := height_at_local(x, y)
	if is_nan(h):
		h = 0.0
	return Vector3(x, h + lift, -y)


func godot_pos_strict(x: float, y: float, lift: float = 0.0) -> Vector3:
	## Godot position with honest NAN height when terrain is missing/no-data.
	return Vector3(x, height_at_local(x, y) + lift, -y)


func estimated_resident_bytes() -> int:
	## Sum of per-tile payload estimates (JSON serialised size + terrain
	## binary sizes) for resident tiles. An estimate, not RSS; see
	## docs/world-runtime/STREAMING.md for what it excludes.
	var total := 0
	for tid in tiles.keys():
		total += int(payload_bytes.get(str(tid), 0))
	return total
