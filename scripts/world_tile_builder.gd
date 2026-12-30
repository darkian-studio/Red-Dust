class_name WorldTileBuilder
extends RefCounted
## Ticket 007 runtime tile builder: turns one package tile's records into
## Godot render meshes + collision (terrain, roads/junctions, buildings).
##
## Pure geometry first (`build_geometry` returns triangle soups in
## tile-local Godot coordinates, no scene nodes) so GUT tests can assert
## winding, widths, hole preservation and counts without a tree;
## `build_tile_node` wraps the soups in MeshInstance3D/StaticBody3D nodes
## sharing two vertex-colour materials (no per-feature nodes/materials).
##
## Coordinate convention: tile node origin = Godot tile origin
## (tx*1000, 0, -ty*1000); local vertex for EN (x,y) is
## (x - tx*1000, height, -(y - ty*1000)). Y stays absolute elevation.
##
## No-data policy (explicit, SCHEMA §6): source heightfield values are
## never invented or overwritten.
##  * Terrain quads touching a no-data sample are skipped (counted).
##  * Road corners fall back centreline -> previous valid corner on the
##    same segment (adjacent-valid policy); a quad with no valid height
##    anywhere is skipped (counted).
##  * Building base prefers the package `base_elevation_m`; else the
##    minimum finite terrain height at its footprint points; else the
##    building is skipped and counted. Bases are never sea level (0)
##    silently — the debug viewer's godot_pos fallback is not used here.
##
## Conformance (runtime-derived, source package untouched): road ribbons
## sample terrain height at each corner and sit +0.15 m (visual) / +0.07 m
## (collision) above it; junction fans similar. Building walls embed
## 0.35 m below base. This is a driving-surface conformance only — no
## kerbs, crowns, drainage or survey meaning is claimed.

const ROAD_VISUAL_LIFT := 0.15
const ROAD_COLLISION_LIFT := 0.07
const JUNCTION_VISUAL_LIFT := 0.17
const BUILDING_EMBED_M := 0.35

var _mat_surface: StandardMaterial3D
var _mat_building: StandardMaterial3D


func _ensure_materials() -> void:
	if _mat_surface != null:
		return
	_mat_surface = StandardMaterial3D.new()
	_mat_surface.vertex_color_use_as_albedo = true
	_mat_surface.roughness = 0.95
	_mat_surface.metallic = 0.0
	_mat_surface.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_building = StandardMaterial3D.new()
	_mat_building.vertex_color_use_as_albedo = true
	_mat_building.roughness = 0.85
	_mat_building.metallic = 0.0
	_mat_building.cull_mode = BaseMaterial3D.CULL_DISABLED


## --- pure geometry -----------------------------------------------------------

static func build_geometry(reader: WorldPackageReader, tile_id: String) -> Dictionary:
	var out := {
		"tile_id": tile_id,
		"terrain_tris": PackedVector3Array(),
		"terrain_colors": PackedColorArray(),
		"road_tris": PackedVector3Array(),
		"road_colors": PackedColorArray(),
		"road_collision_tris": PackedVector3Array(),
		"building_wall_tris": PackedVector3Array(),
		"building_wall_colors": PackedColorArray(),
		"building_roof_tris": PackedVector3Array(),
		"building_roof_colors": PackedColorArray(),
		"building_collision_tris": PackedVector3Array(),
		"terrain_map_data": PackedFloat32Array(),
		"terrain_nodata_count": 0,
		"junction_fans": [],
		"diagnostics": {
			"terrain_quads": 0, "terrain_skipped_nodata": 0,
			"road_segments": 0, "road_quads_skipped_nodata": 0,
			"junction_count": 0, "buildings": 0, "buildings_skipped_nodata": 0,
			"buildings_with_holes": 0, "roof_triangle_fallbacks": 0,
		},
	}
	var info: Dictionary = reader.tile_index.get(tile_id, {})
	if info.is_empty() or not reader.is_tile_loaded(tile_id):
		return out
	var tx := int(info.get("tx", 0))
	var ty := int(info.get("ty", 0))
	var tile: Dictionary = reader.tiles[tile_id]
	_build_terrain(reader, tile_id, tx, ty, out)
	_build_roads(reader, tile, tx, ty, out)
	_build_buildings(reader, tile, tx, ty, out)
	return out


static func _local(x: float, y: float, h: float, tx: int, ty: int) -> Vector3:
	return Vector3(x - float(tx) * 1000.0, h, -(y - float(ty) * 1000.0))


static func _build_terrain(reader: WorldPackageReader, tile_id: String, tx: int, ty: int, out: Dictionary) -> void:
	var tr: Dictionary = reader.terrain[tile_id]
	var sx := int(tr.get("samples_x", 101))
	var sy := int(tr.get("samples_y", 101))
	var ts := reader.tile_size_m()
	var spacing := ts / float(sx - 1)
	var diag: Dictionary = out["diagnostics"]
	var counts: Dictionary = reader.manifest.get("feature_counts", {})
	var hmin := float(counts.get("terrain_elevation_min_m", 1400.0))
	var hmax := float(counts.get("terrain_elevation_max_m", 1550.0))
	var tris: PackedVector3Array = out["terrain_tris"]
	var colors: PackedColorArray = out["terrain_colors"]
	# HeightMapShape3D consumes the same row-major north->south values
	# (verified orientation probe in Ticket 007 validation): row 0 at
	# -Z (north), col 0 at -X (west). Used for terrain collision when the
	# tile has no no-data samples; otherwise the concave trimesh below
	# (with skipped quads) is the collision.
	out["terrain_map_data"] = (tr["values"] as PackedFloat32Array).duplicate()
	var nodata_count := 0
	for m in (tr["mask"] as PackedByteArray):
		if int(m) != 0:
			nodata_count += 1
	out["terrain_nodata_count"] = nodata_count
	diag["terrain_nodata_samples"] = nodata_count
	var grass := Color(0.42, 0.48, 0.28)
	var dry := Color(0.62, 0.55, 0.37)
	# Grid positions row-major north->south; EN y of row r = ty*1000 + (sy-1-r)*spacing.
	for r in range(sy - 1):
		for c in range(sx - 1):
			var h00 := reader.sample_height_raw(tile_id, r, c)
			var h01 := reader.sample_height_raw(tile_id, r, c + 1)
			var h10 := reader.sample_height_raw(tile_id, r + 1, c)
			var h11 := reader.sample_height_raw(tile_id, r + 1, c + 1)
			if is_nan(h00) or is_nan(h01) or is_nan(h10) or is_nan(h11):
				diag["terrain_skipped_nodata"] = int(diag["terrain_skipped_nodata"]) + 1
				continue
			var x0 := float(tx) * 1000.0 + float(c) * spacing
			var x1 := x0 + spacing
			var y_north := float(ty) * 1000.0 + float(sy - 1 - r) * spacing
			var y_south := y_north - spacing
			# NW, SW, NE, SE (Godot: north = -Z). (NW,SW,NE)+(NE,SW,SE) winds +Y.
			var nw := _local(x0, y_north, h00, tx, ty)
			var ne := _local(x1, y_north, h01, tx, ty)
			var sw := _local(x0, y_south, h10, tx, ty)
			var se := _local(x1, y_south, h11, tx, ty)
			var t_h := clampf(((h00 + h01 + h10 + h11) * 0.25 - hmin) / maxf(hmax - hmin, 1.0), 0.0, 1.0)
			var col := grass.lerp(dry, t_h)
			for v in [nw, sw, ne, ne, sw, se]:
				tris.append(v)
				colors.append(col)
			diag["terrain_quads"] = int(diag["terrain_quads"]) + 1
	out["terrain_tris"] = tris
	out["terrain_colors"] = colors


static func _road_color(road_class: String) -> Color:
	match road_class:
		"trunk", "primary":
			return Color(0.16, 0.16, 0.18)
		"secondary":
			return Color(0.19, 0.19, 0.21)
		"tertiary":
			return Color(0.23, 0.23, 0.25)
		"residential", "unclassified", "living_street":
			return Color(0.30, 0.30, 0.32)
		_:
			return Color(0.36, 0.35, 0.33)


static func _height_or(reader: WorldPackageReader, x: float, y: float, fallback: float) -> float:
	var h := reader.height_at_local(x, y)
	return h if not is_nan(h) else fallback


static func _densify_polyline(raw_pts: Array, max_step: float) -> Array:
	## Array[Vector2 EN] with every span subdivided to <= max_step metres.
	## Endpoints/vetezes preserved; interior points are exact lerp along the
	## source span (no lateral invention).
	var out_pts: Array = []
	for i in range(raw_pts.size() - 1):
		var a_arr: Array = raw_pts[i]
		var b_arr: Array = raw_pts[i + 1]
		var a := Vector2(float(a_arr[0]), float(a_arr[1]))
		var b := Vector2(float(b_arr[0]), float(b_arr[1]))
		var span := a.distance_to(b)
		var steps := maxi(1, int(ceil(span / max_step)))
		for s in range(steps):
			out_pts.append(a.lerp(b, float(s) / float(steps)))
	var last_arr: Array = raw_pts[raw_pts.size() - 1]
	out_pts.append(Vector2(float(last_arr[0]), float(last_arr[1])))
	return out_pts


static func _build_roads(reader: WorldPackageReader, tile: Dictionary, tx: int, ty: int, out: Dictionary) -> void:
	var diag: Dictionary = out["diagnostics"]
	var tris: PackedVector3Array = out["road_tris"]
	var colors: PackedColorArray = out["road_colors"]
	var ctris: PackedVector3Array = out["road_collision_tris"]
	var segments: Array = tile.get("segments", [])
	diag["road_segments"] = segments.size()
	# Junction groups keyed "node|level" -> incident entries.
	var junctions := {}
	for seg in segments:
		var sd: Dictionary = seg
		var pts: Array = sd.get("geometry_local", [])
		if pts.size() < 2:
			continue
		var hw := maxf(float(sd.get("width_m", 6.0)) * 0.5, 0.8)
		var col := _road_color(str(sd.get("road_class", "")))
		var prev_valid := NAN
		var stations: Array = []  # each {l: Vector2 EN, r: Vector2, hl, hr}
		# Densify long straight spans to ~10 m stations: source centrelines
		# can run ~200 m between points, and a single ribbon quad between
		# distant corners gets buried where terrain bulges between them.
		var dpts := _densify_polyline(pts, 10.0)
		for i in range(dpts.size()):
			var centre: Vector2 = dpts[i]
			var dir := Vector2.ZERO
			if i == 0:
				dir = dpts[1] - centre
			elif i == dpts.size() - 1:
				dir = centre - dpts[i - 1]
			else:
				dir = dpts[i + 1] - dpts[i - 1]
			if dir.length() < 0.0001:
				dir = Vector2.RIGHT
			dir = dir.normalized()
			# Left normal (CCW) in EN; miter-clamp against segment normal to
			# bound spikes at acute bends (max extension 2.2*hw).
			var nrm := Vector2(-dir.y, dir.x)
			var miter_len := hw
			if i > 0 and i < dpts.size() - 1:
				var in_dir: Vector2 = (centre - (dpts[i - 1] as Vector2)).normalized()
				var in_nrm := Vector2(-in_dir.y, in_dir.x)
				var denom := maxf(absf(nrm.dot(in_nrm)), 0.45)
				miter_len = minf(hw / denom, hw * 2.2)
			var l_en := centre + nrm * miter_len
			var r_en := centre - nrm * miter_len
			var hc := reader.height_at_local(centre.x, centre.y)
			var hl := _height_or(reader, l_en.x, l_en.y, hc)
			var hr := _height_or(reader, r_en.x, r_en.y, hc)
			if is_nan(hl):
				hl = prev_valid
			if is_nan(hr):
				hr = prev_valid
			if not is_nan(hl):
				prev_valid = hl
			stations.append({"l": l_en, "r": r_en, "hl": hl, "hr": hr, "centre": centre})
		for i in range(stations.size() - 1):
			var a: Dictionary = stations[i]
			var b: Dictionary = stations[i + 1]
			if is_nan(float(a["hl"])) or is_nan(float(a["hr"])) or is_nan(float(b["hl"])) or is_nan(float(b["hr"])):
				diag["road_quads_skipped_nodata"] = int(diag["road_quads_skipped_nodata"]) + 1
				continue
			var l0: Vector2 = a["l"]
			var r0: Vector2 = a["r"]
			var l1: Vector2 = b["l"]
			var r1: Vector2 = b["r"]
			var lv0 := _local(l0.x, l0.y, float(a["hl"]) + ROAD_VISUAL_LIFT, tx, ty)
			var rv0 := _local(r0.x, r0.y, float(a["hr"]) + ROAD_VISUAL_LIFT, tx, ty)
			var lv1 := _local(l1.x, l1.y, float(b["hl"]) + ROAD_VISUAL_LIFT, tx, ty)
			var rv1 := _local(r1.x, r1.y, float(b["hr"]) + ROAD_VISUAL_LIFT, tx, ty)
			# Extruded edge skirt is intentionally absent: ribbons hug terrain.
			for v in [lv0, rv0, lv1, rv0, rv1, lv1]:
				tris.append(v)
				colors.append(col)
			var lc0 := _local(l0.x, l0.y, float(a["hl"]) + ROAD_COLLISION_LIFT, tx, ty)
			var rc0 := _local(r0.x, r0.y, float(a["hr"]) + ROAD_COLLISION_LIFT, tx, ty)
			var lc1 := _local(l1.x, l1.y, float(b["hl"]) + ROAD_COLLISION_LIFT, tx, ty)
			var rc1 := _local(r1.x, r1.y, float(b["hr"]) + ROAD_COLLISION_LIFT, tx, ty)
			for v in [lc0, rc0, lc1, rc0, rc1, lc1]:
				ctris.append(v)
		# Register junction incidents at both endpoint nodes (level-keyed).
		var level := int(sd.get("level", 0))
		_add_junction_incident(junctions, str(sd.get("start_node", "")), level, pts[0], pts[1], hw, reader)
		_add_junction_incident(junctions, str(sd.get("end_node", "")), level, pts[pts.size() - 1], pts[pts.size() - 2], hw, reader)
	_build_junction_fans(reader, junctions, tx, ty, out, tris, colors, ctris)
	out["road_tris"] = tris
	out["road_colors"] = colors
	out["road_collision_tris"] = ctris


static func _add_junction_incident(junctions: Dictionary, node_id: String, level: int, node_pt: Array, next_pt: Array, hw: float, reader: WorldPackageReader) -> void:
	if node_id == "" or node_pt.size() < 2 or next_pt.size() < 2:
		return
	var node_pos := Vector2(float(node_pt[0]), float(node_pt[1]))
	var away := Vector2(float(next_pt[0]) - float(node_pt[0]), float(next_pt[1]) - float(node_pt[1]))
	if away.length() < 0.001:
		return
	away = away.normalized()
	var key := node_id + "|" + str(level)
	if not junctions.has(key):
		junctions[key] = {"node_id": node_id, "level": level, "pos": node_pos, "incidents": []}
	(junctions[key]["incidents"] as Array).append({"away": away, "hw": hw})


static func _build_junction_fans(reader: WorldPackageReader, junctions: Dictionary, tx: int, ty: int, out: Dictionary, tris: PackedVector3Array, colors: PackedColorArray, ctris: PackedVector3Array) -> void:
	var diag: Dictionary = out["diagnostics"]
	var fans: Array = []
	var keys: Array = junctions.keys()
	keys.sort()
	for key in keys:
		var j: Dictionary = junctions[key]
		var incidents: Array = j["incidents"]
		if incidents.size() < 3:
			continue
		var centre: Vector2 = j["pos"]
		var ring: Array = []  # Vector2 EN edge points
		for inc in incidents:
			var away: Vector2 = inc["away"]
			var hw := float(inc["hw"])
			var perp := Vector2(-away.y, away.x)
			ring.append(centre + perp * hw)
			ring.append(centre - perp * hw)
		ring.sort_custom(func(a: Vector2, b: Vector2) -> bool:
			return atan2(a.y - centre.y, a.x - centre.x) < atan2(b.y - centre.y, b.x - centre.x))
		var hc := reader.height_at_local(centre.x, centre.y)
		if is_nan(hc):
			var node_rec := reader.get_node_rec(str(j["node_id"]))
			if node_rec.has("elevation_m"):
				hc = float(node_rec["elevation_m"])
		if is_nan(hc):
			continue
		var centre_v := _local(centre.x, centre.y, hc + JUNCTION_VISUAL_LIFT, tx, ty)
		var centre_c := _local(centre.x, centre.y, hc + ROAD_COLLISION_LIFT, tx, ty)
		var col := _road_color("secondary")
		var max_hw := 0.0
		for inc in incidents:
			max_hw = maxf(max_hw, float(inc["hw"]))
		for i in range(ring.size()):
			var p0: Vector2 = ring[i]
			var p1: Vector2 = ring[(i + 1) % ring.size()]
			var h0 := _height_or(reader, p0.x, p0.y, hc)
			var h1 := _height_or(reader, p1.x, p1.y, hc)
			var v0 := _local(p0.x, p0.y, h0 + JUNCTION_VISUAL_LIFT, tx, ty)
			var v1 := _local(p1.x, p1.y, h1 + JUNCTION_VISUAL_LIFT, tx, ty)
			# Ring is CCW in EN; Godot XZ (z=-y) flips it, so swap to wind +Y.
			for v in [centre_v, v1, v0]:
				tris.append(v)
				colors.append(col)
			var c0 := _local(p0.x, p0.y, h0 + ROAD_COLLISION_LIFT, tx, ty)
			var c1 := _local(p1.x, p1.y, h1 + ROAD_COLLISION_LIFT, tx, ty)
			for v in [centre_c, c1, c0]:
				ctris.append(v)
		fans.append({"node_id": str(j["node_id"]), "level": int(j["level"]), "radius_m": max_hw, "point_count": ring.size()})
		diag["junction_count"] = int(diag["junction_count"]) + 1
	out["junction_fans"] = fans


static func _build_buildings(reader: WorldPackageReader, tile: Dictionary, tx: int, ty: int, out: Dictionary) -> void:
	var diag: Dictionary = out["diagnostics"]
	var wall_tris: PackedVector3Array = out["building_wall_tris"]
	var wall_colors: PackedColorArray = out["building_wall_colors"]
	var roof_tris: PackedVector3Array = out["building_roof_tris"]
	var roof_colors: PackedColorArray = out["building_roof_colors"]
	var coll_tris: PackedVector3Array = out["building_collision_tris"]
	for rec in tile.get("buildings", []):
		var bd: Dictionary = rec
		var outer := _ring_points(bd.get("footprint_local", []))
		if outer.size() < 3:
			continue
		var holes: Array = []
		for h in bd.get("holes_local", []):
			var hr := _ring_points(h)
			if hr.size() >= 3:
				holes.append(hr)
		# Base elevation policy (see class docs).
		var base := NAN
		if bd.get("base_elevation_m", null) != null:
			base = float(bd["base_elevation_m"])
		if is_nan(base):
			var best := INF
			for p in outer:
				var hv := reader.height_at_local(p.x, p.y)
				if not is_nan(hv):
					best = minf(best, hv)
			if best != INF:
				base = best
		if is_nan(base):
			var cent: Array = bd.get("centroid_local", [])
			if cent.size() >= 2:
				base = reader.height_at_local(float(cent[0]), float(cent[1]))
		if is_nan(base):
			diag["buildings_skipped_nodata"] = int(diag["buildings_skipped_nodata"]) + 1
			continue
		var height := clampf(float(bd.get("height_m", 3.0)), 1.0, 250.0)
		var base_y := base - BUILDING_EMBED_M
		var top_y := base_y + height
		var prov := str(bd.get("height_provenance", ""))
		var wall_col := _building_wall_color(prov, str(bd.get("id", "")))
		var roof_col := wall_col.lightened(0.12)
		# Walls: outer ring + every hole ring (courtyard faces).
		var rings: Array = [outer]
		rings.append_array(holes)
		for ring in rings:
			var rp: Array = ring
			for i in range(rp.size()):
				var a_pt: Vector2 = rp[i]
				var b_pt: Vector2 = rp[(i + 1) % rp.size()]
				var a0 := _local(a_pt.x, a_pt.y, base_y, tx, ty)
				var b0 := _local(b_pt.x, b_pt.y, base_y, tx, ty)
				var a1 := _local(a_pt.x, a_pt.y, top_y, tx, ty)
				var b1 := _local(b_pt.x, b_pt.y, top_y, tx, ty)
				for v in [a0, b0, b1, a0, b1, a1]:
					wall_tris.append(v)
					wall_colors.append(wall_col)
					coll_tris.append(v)
		# Roof with holes triangulated properly (bridged earcut, Delaunay fallback).
		var tri := triangulate_polygon_with_holes(outer, holes)
		if str(tri.get("method", "none")) == "none":
			diag["roof_triangle_fallbacks"] = int(diag["roof_triangle_fallbacks"]) + 1
			continue
		if str(tri.get("method", "")) == "delaunay_fallback":
			diag["roof_triangle_fallbacks"] = int(diag["roof_triangle_fallbacks"]) + 1
		var pts2d: Array = tri["points"]
		var idx: PackedInt32Array = tri["indices"]
		for t in range(0, idx.size(), 3):
			var pa: Vector2 = pts2d[idx[t]]
			var pb: Vector2 = pts2d[idx[t + 1]]
			var pc: Vector2 = pts2d[idx[t + 2]]
			# EN CCW triangle must be flipped in Godot XZ (z=-y) to wind up (+Y).
			var area2 := (pb.x - pa.x) * (pc.y - pa.y) - (pb.y - pa.y) * (pc.x - pa.x)
			var order: Array = [pa, pb, pc] if area2 < 0.0 else [pa, pc, pb]
			for p2 in order:
				var pv: Vector2 = p2
				var v := _local(pv.x, pv.y, top_y, tx, ty)
				roof_tris.append(v)
				roof_colors.append(roof_col)
				coll_tris.append(v)
		diag["buildings"] = int(diag["buildings"]) + 1
		if holes.size() > 0:
			diag["buildings_with_holes"] = int(diag["buildings_with_holes"]) + 1
	out["building_wall_tris"] = wall_tris
	out["building_wall_colors"] = wall_colors
	out["building_roof_tris"] = roof_tris
	out["building_roof_colors"] = roof_colors
	out["building_collision_tris"] = coll_tris


static func _building_wall_color(provenance: String, building_id: String) -> Color:
	var base: Color
	match provenance:
		"source_height":
			base = Color(0.72, 0.55, 0.42)
		"levels_estimate":
			base = Color(0.68, 0.60, 0.48)
		_:
			base = Color(0.58, 0.60, 0.62)
	# Deterministic per-building variation from the stable source ID.
	var h := 0
	for i in range(building_id.length()):
		h = (h * 31 + building_id.unicode_at(i)) % 997
	var f := 0.92 + float(h % 5) * 0.04
	return Color(base.r * f, base.g * f, base.b * f)


static func _ring_points(raw: Array) -> Array:
	# Array[Vector2 EN], closing duplicate removed (footprints are closed rings).
	var pts: Array = []
	for p in raw:
		var pa: Array = p
		if pa.size() >= 2:
			pts.append(Vector2(float(pa[0]), float(pa[1])))
	if pts.size() >= 2 and (pts[0] as Vector2).distance_to(pts[pts.size() - 1]) < 0.001:
		pts.pop_back()
	return pts


## --- polygon-with-holes triangulation ---------------------------------------
## Returns {"points": Array[Vector2] (EN), "indices": PackedInt32Array,
## "method": "bridge" | "delaunay_fallback" | "none"}.
## Primary method: bridge each hole into the outer ring with a validated
## visible segment (midpoint in the material region, no proper crossings),
## splice the hole loop in, and ear-clip via Geometry2D.triangulate_polygon.
## Fallback: Delaunay over all ring points, keeping triangles whose centroid
## lies inside the outer ring and outside every hole — holes are preserved
## (never filled) either way. See docs/world-runtime/ARCHITECTURE.md.

static func triangulate_polygon_with_holes(outer: Array, holes: Array) -> Dictionary:
	var none := {"points": [], "indices": PackedInt32Array(), "method": "none"}
	if outer.size() < 3:
		return none
	var merged: Array = outer.duplicate()
	var active_holes: Array = holes.duplicate()
	var bridged_ok := true
	while active_holes.size() > 0:
		var hole: Array = active_holes[0]
		var splice := _bridge_and_splice(merged, hole, active_holes, outer)
		if splice.is_empty():
			bridged_ok = false
			break
		merged = splice
		active_holes.pop_front()
	if bridged_ok:
		var packed := PackedVector2Array()
		for p in merged:
			packed.append(p)
		var idx := Geometry2D.triangulate_polygon(packed)
		if not idx.is_empty():
			return {"points": merged, "indices": idx, "method": "bridge"}
	# Delaunay fallback with centroid filtering.
	var points: Array = []
	var seen := {}
	for ring in [outer] + holes:
		for p in ring:
			var pv: Vector2 = p
			var key := "%d,%d" % [roundi(pv.x * 1000.0), roundi(pv.y * 1000.0)]
			if not seen.has(key):
				seen[key] = true
				points.append(pv)
	var packed_pts := PackedVector2Array()
	for p in points:
		packed_pts.append(p)
	var didx := Geometry2D.triangulate_delaunay(packed_pts)
	if didx.is_empty():
		return none
	var outer_packed := PackedVector2Array(outer)
	var hole_packeds: Array = []
	for h in holes:
		hole_packeds.append(PackedVector2Array(h))
	var kept := PackedInt32Array()
	for t in range(0, didx.size(), 3):
		var c: Vector2 = ((points[didx[t]] as Vector2) + (points[didx[t + 1]] as Vector2) + (points[didx[t + 2]] as Vector2)) / 3.0
		if not Geometry2D.is_point_in_polygon(c, outer_packed):
			continue
		var in_hole := false
		for hp in hole_packeds:
			if Geometry2D.is_point_in_polygon(c, hp):
				in_hole = true
				break
		if not in_hole:
			kept.append(didx[t])
			kept.append(didx[t + 1])
			kept.append(didx[t + 2])
	if kept.is_empty():
		return none
	return {"points": points, "indices": kept, "method": "delaunay_fallback"}


static func _bridge_and_splice(ring: Array, hole: Array, all_holes: Array, outer: Array) -> Array:
	# Hole bridge endpoint: rightmost hole vertex (max x, tie-break max y).
	var hi := 0
	for i in range(hole.size()):
		var p: Vector2 = hole[i]
		var q: Vector2 = hole[hi]
		if p.x > q.x or (is_equal_approx(p.x, q.x) and p.y > q.y):
			hi = i
	var hp: Vector2 = hole[hi]
	# Material-region test uses the ORIGINAL outer ring: the bridge midpoint
	# must lie inside it and outside every hole (in wall material), and the
	# segment must cross no ring edge.
	var candidates: Array = []
	for i in range(ring.size()):
		candidates.append(i)
	candidates.sort_custom(func(a: int, b: int) -> bool:
		return (ring[a] as Vector2).distance_squared_to(hp) < (ring[b] as Vector2).distance_squared_to(hp))
	var hole_packeds: Array = []
	for h in all_holes:
		hole_packeds.append(PackedVector2Array(h))
	for oi in candidates:
		var op: Vector2 = ring[oi]
		if op.distance_to(hp) < 0.001:
			continue
		var mid := (op + hp) * 0.5
		if not Geometry2D.is_point_in_polygon(mid, PackedVector2Array(outer)):
			continue
		var in_hole := false
		for hpck in hole_packeds:
			if Geometry2D.is_point_in_polygon(mid, hpck):
				in_hole = true
				break
		if in_hole:
			continue
		if _segment_crosses_ring(hp, op, ring, [hp, op]):
			continue
		var crosses_hole := false
		for h in all_holes:
			if _segment_crosses_ring(hp, op, h, [hp, op]):
				crosses_hole = true
				break
		if crosses_hole:
			continue
		# Splice: ring[0..oi] + hole loop from hi (closed back to hi) + ring[oi..].
		var out_ring: Array = []
		for i in range(oi + 1):
			out_ring.append(ring[i])
		for k in range(hole.size()):
			out_ring.append(hole[(hi + k) % hole.size()])
		out_ring.append(hp)
		for i in range(oi, ring.size()):
			out_ring.append(ring[i])
		return out_ring
	return []


static func _segment_crosses_ring(a: Vector2, b: Vector2, ring: Array, allowed: Array) -> bool:
	for i in range(ring.size()):
		var p: Vector2 = ring[i]
		var q: Vector2 = ring[(i + 1) % ring.size()]
		var hit = Geometry2D.segment_intersects_segment(a, b, p, q)
		if hit == null:
			continue
		var hp: Vector2 = hit
		var at_allowed := false
		for ap in allowed:
			if hp.distance_to(ap) < 0.01:
				at_allowed = true
				break
		if not at_allowed:
			# Touching at a ring vertex that is an endpoint is allowed; any
			# other intersection (incl. grazing a third vertex) rejects.
			if hp.distance_to(a) < 0.01 or hp.distance_to(b) < 0.01:
				continue
			return true
	return false


## --- scene node construction -------------------------------------------------

func build_tile_node(reader: WorldPackageReader, tile_id: String) -> Node3D:
	_ensure_materials()
	var geom := build_geometry(reader, tile_id)
	var info: Dictionary = reader.tile_index.get(tile_id, {})
	var tx := int(info.get("tx", 0))
	var ty := int(info.get("ty", 0))
	var root := Node3D.new()
	root.name = tile_id
	root.position = Vector3(float(tx) * 1000.0, 0.0, -float(ty) * 1000.0)
	root.set_meta("tile_id", tile_id)
	root.set_meta("diagnostics", geom["diagnostics"])
	_add_mesh(root, "TerrainMesh", geom["terrain_tris"], geom["terrain_colors"], _mat_surface, true)
	_add_mesh(root, "RoadMesh", geom["road_tris"], geom["road_colors"], _mat_surface, true)
	_add_mesh(root, "BuildingWalls", geom["building_wall_tris"], geom["building_wall_colors"], _mat_building, true)
	_add_mesh(root, "BuildingRoofs", geom["building_roof_tris"], geom["building_roof_colors"], _mat_building, true)
	if int(geom.get("terrain_nodata_count", 1)) == 0 and not (geom["terrain_map_data"] as PackedFloat32Array).is_empty():
		_add_terrain_heightmap_collision(root, reader, tile_id, geom["terrain_map_data"])
	else:
		_add_collision(root, "TerrainCollision", geom["terrain_tris"])
	_add_collision(root, "RoadCollision", geom["road_collision_tris"])
	_add_collision(root, "BuildingCollision", geom["building_collision_tris"])
	return root


func _add_mesh(parent: Node3D, node_name: String, tris: PackedVector3Array, colors: PackedColorArray, mat: Material, shadow: bool) -> void:
	if tris.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(tris.size()):
		if i < colors.size():
			st.set_color(colors[i])
		st.add_vertex(tris[i])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_terrain_heightmap_collision(parent: Node3D, reader: WorldPackageReader, tile_id: String, map_data: PackedFloat32Array) -> void:
	# HeightMapShape3D points are unit-spaced and centred on the shape
	# origin; scale x/z by the sample spacing (10 m) and centre it in the
	# tile. Y values stay absolute elevations (scale.y = 1).
	var tr: Dictionary = reader.terrain[tile_id]
	var sx := int(tr.get("samples_x", 101))
	var sy := int(tr.get("samples_y", 101))
	var ts := reader.tile_size_m()
	var spacing := ts / float(sx - 1)
	var shape := HeightMapShape3D.new()
	shape.map_width = sx
	shape.map_depth = sy
	shape.map_data = map_data
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(spacing, 1.0, spacing)
	cs.position = Vector3(ts * 0.5, 0.0, -ts * 0.5)
	body.add_child(cs)
	parent.add_child(body)


func _add_collision(parent: Node3D, node_name: String, tris: PackedVector3Array) -> void:
	if tris.is_empty():
		return
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(tris)
	var body := StaticBody3D.new()
	body.name = node_name
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
