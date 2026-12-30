extends Node3D
## DEVELOPER-ONLY debug viewer for the generated Harare package (Ticket 006).
## Loads world_data/harare_slice_v1 through WorldPackageReader and renders
## terrain, roads, lanes+direction arrows, connectors, buildings, tile
## boundaries and origin. Not part of the game scene; excluded from
## release exports (export_presets.cfg) and inert under template_release.
##
##   godot --path . scenes/world_data_viewer.tscn -- --world-view=top --world-shot=res://screenshots/world_data/top.png
##   godot --path . scenes/world_data_viewer.tscn -- --world-check

const PACKAGE_DIR := "res://world_data/harare_slice_v1"

var reader: WorldPackageReader
var camera: Camera3D


func _has_arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return ""


func _ready() -> void:
	camera = $Camera3D as Camera3D
	if OS.has_feature("template_release"):
		push_warning("WorldDataViewer: disabled in release builds")
		get_tree().quit(1)
		return
	reader = WorldPackageReader.new()
	if not reader.load_package(PACKAGE_DIR):
		push_error("WorldDataViewer: package load failed: " + reader.load_error)
		get_tree().quit(1)
		return
	var mode := _has_arg("--world-view=")
	if mode == "":
		mode = "oblique"
	_build_scene(mode)
	_place_camera(mode)
	if _has_arg("--world-check").length() >= 0 and OS.get_cmdline_user_args().has("--world-check"):
		_print_check()
		get_tree().quit(0)
		return
	var shot := _has_arg("--world-shot=")
	if shot != "":
		_capture(shot)


func _print_check() -> void:
	var cbd := reader.height_at_local(2411.3, 2571.6)
	print("WORLDCHECK schema=%s segments=%d lanes=%d connectors=%d buildings=%d nodes=%d height_cbd=%s" % [
		str(reader.manifest.get("schema_version", "?")), reader.segments_by_id.size(),
		reader.lanes_by_id.size(), reader.connectors.size(), reader.buildings.size(),
		reader.graph_nodes_by_id.size(), str(cbd)])
	# left-hand check over all two-way lanes (centre lanes exempt, SCHEMA §4)
	var bad := 0
	for lane in reader.lanes_by_id.values():
		var seg: Dictionary = reader.segments_by_id.get(str(lane.get("segment_id", "")), {})
		if str(seg.get("oneway", "none")) != "none":
			continue
		var off := float(lane.get("offset_m", 0.0))
		if bool(lane.get("centre_lane", false)):
			continue
		if str(lane.get("direction", "")) == "forward" and off <= 0.0:
			bad += 1
		if str(lane.get("direction", "")) == "reverse" and off >= 0.0:
			bad += 1
	print("WORLDCHECK left_hand_violations=%d" % bad)
	if bad > 0 or is_nan(cbd):
		push_error("WORLDCHECK FAILED")
		get_tree().quit(1)


func _mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _mesh_node(name: String, st: SurfaceTool) -> MeshInstance3D:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = st.commit()
	mi.material_override = _mat(Color.WHITE)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Ribbon along EN polyline at terrain height + lift, half-width hw (EN plane).
func _ribbon(st: SurfaceTool, pts: Array, hw: float, color: Color, lift: float) -> void:
	if pts.size() < 2:
		return
	for i in range(pts.size() - 1):
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		var dir := Vector2(b[0] - a[0], b[1] - a[1])
		if dir.length() < 0.001:
			continue
		dir = dir.normalized()
		var nrm := Vector2(-dir.y, dir.x)
		var corners := [
			reader.godot_pos(a[0] - nrm.x * hw, a[1] - nrm.y * hw, lift),
			reader.godot_pos(a[0] + nrm.x * hw, a[1] + nrm.y * hw, lift),
			reader.godot_pos(b[0] - nrm.x * hw, b[1] - nrm.y * hw, lift),
			reader.godot_pos(b[0] + nrm.x * hw, b[1] + nrm.y * hw, lift),
		]
		var idx := [0, 1, 2, 1, 3, 2]
		for k in idx:
			st.set_color(color)
			st.add_vertex(corners[k])


func _build_scene(mode: String) -> void:
	var lf: Dictionary = reader.manifest.get("local_frame", {})
	var ext: Dictionary = lf.get("package_extent_local_m", {})
	var wp := float(ext.get("width", 4000))
	var hp := float(ext.get("height", 4000))
	# --- terrain (20 m grid decimation)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 20.0
	var nx := int(wp / step)
	var ny := int(hp / step)
	var grid: Array = []
	for iy in range(ny + 1):
		var row: Array = []
		for ix in range(nx + 1):
			row.append(reader.godot_pos(float(ix) * step, float(iy) * step, 0.0))
		grid.append(row)
	for iy in range(ny):
		for ix in range(nx):
			var quad := [grid[iy][ix], grid[iy][ix + 1], grid[iy + 1][ix], grid[iy + 1][ix + 1]]
			for k in [0, 1, 2, 1, 3, 2]:
				var v: Vector3 = quad[k]
				var t := clampf((v.y - 1350.0) / 250.0, 0.0, 1.0)
				st.set_color(Color(0.35, 0.45, 0.25).lerp(Color(0.65, 0.55, 0.38), t))
				st.add_vertex(v)
	_mesh_node("Terrain", st)
	# --- roads + lanes + connectors + arrows
	var st_road := SurfaceTool.new(); st_road.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_lane := SurfaceTool.new(); st_lane.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_conn := SurfaceTool.new(); st_conn.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_arrow := SurfaceTool.new(); st_arrow.begin(Mesh.PRIMITIVE_TRIANGLES)
	for seg in reader.segments_by_id.values():
		_ribbon(st_road, seg.get("geometry_local", []), float(seg.get("width_m", 6.0)) * 0.5, Color(0.16, 0.16, 0.17), 0.35)
	for lane in reader.lanes_by_id.values():
		var col := Color(0.05, 0.7, 1.0) if str(lane.get("direction", "")) == "forward" else Color(1.0, 0.5, 0.05)
		var pts: Array = lane.get("geometry_local", [])
		_ribbon(st_lane, pts, float(lane.get("width_m", 3.0)) * 0.22, col, 0.75)
		if pts.size() >= 2:
			var mid: Array = pts[pts.size() / 2]
			var dir2 := Vector2(float(pts[-1][0]) - float(pts[0][0]), float(pts[-1][1]) - float(pts[0][1]))
			if str(lane.get("direction", "")) == "reverse":
				dir2 = -dir2
			if dir2.length() > 0.001:
				dir2 = dir2.normalized()
				var nrm := Vector2(-dir2.y, dir2.x)
				var tip := [mid[0] + dir2.x * 7.0, mid[1] + dir2.y * 7.0]
				var base_l := [mid[0] - dir2.x * 3.0 - nrm.x * 2.4, mid[1] - dir2.y * 3.0 - nrm.y * 2.4]
				var base_r := [mid[0] - dir2.x * 3.0 + nrm.x * 2.4, mid[1] - dir2.y * 3.0 + nrm.y * 2.4]
				for p in [tip, base_l, base_r]:
					st_arrow.set_color(col * Color(1, 1, 1, 1))
					st_arrow.add_vertex(reader.godot_pos(float(p[0]), float(p[1]), 1.1))
	for c in reader.connectors:
		_ribbon(st_conn, c.get("geometry_local", []), 0.9, Color(1.0, 0.2, 0.9), 0.6)
	_mesh_node("Roads", st_road)
	_mesh_node("Lanes", st_lane)
	_mesh_node("Connectors", st_conn)
	_mesh_node("LaneArrows", st_arrow)
	# --- buildings (extruded prisms; holes not meshed in debug view, data retains them)
	var st_b := SurfaceTool.new(); st_b.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in reader.buildings:
		var fp: Array = b.get("footprint_local", [])
		if fp.size() < 3:
			continue
		var h := float(b.get("height_m", 3.0))
		var prov := str(b.get("height_provenance", ""))
		var col := Color(0.85, 0.68, 0.45) if prov == "source_height" else (Color(0.8, 0.62, 0.42) if prov == "levels_estimate" else Color(0.55, 0.62, 0.72))
		var cent: Array = b.get("centroid_local", fp[0])
		var top_c := reader.godot_pos(float(cent[0]), float(cent[1]), 0.0) + Vector3(0, h, 0)
		for i in range(fp.size() - 1):
			var p0: Array = fp[i]
			var p1: Array = fp[i + 1]
			var v0 := reader.godot_pos(float(p0[0]), float(p0[1]), 0.0)
			var v1 := reader.godot_pos(float(p1[0]), float(p1[1]), 0.0)
			var t0 := v0 + Vector3(0, h, 0)
			var t1 := v1 + Vector3(0, h, 0)
			# wall quad (two tris)
			for v in [v0, v1, t1, v0, t1, t0]:
				st_b.set_color(col.darkened(0.18))
				st_b.add_vertex(v)
			# top fan tri
			for v in [t0, t1, top_c]:
				st_b.set_color(col)
				st_b.add_vertex(v)
	_mesh_node("Buildings", st_b)
	# --- tile boundaries + origin axes
	var st_t := SurfaceTool.new(); st_t.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ts := float(reader.manifest.get("tile_size_m", 1000))
	var gx := 0.0
	while gx <= wp + 1.0:
		var col_pts: Array = []
		var yy := 0.0
		while yy <= hp + 1.0:
			col_pts.append([gx, yy])
			yy += 100.0
		_ribbon(st_t, col_pts, 1.5, Color(1.0, 0.9, 0.1), 1.6)
		gx += ts
	var gy := 0.0
	while gy <= hp + 1.0:
		var row_pts: Array = []
		var xx := 0.0
		while xx <= wp + 1.0:
			row_pts.append([xx, gy])
			xx += 100.0
		_ribbon(st_t, row_pts, 1.5, Color(1.0, 0.9, 0.1), 1.6)
		gy += ts
	_ribbon(st_t, [[0.0, 0.0], [300.0, 0.0]], 2.5, Color(1.0, 0.1, 0.1), 2.0)
	_ribbon(st_t, [[0.0, 0.0], [0.0, 300.0]], 2.5, Color(0.1, 1.0, 0.1), 2.0)
	_mesh_node("TileGridOrigin", st_t)
	# --- source overlay mode: segment centrelines in magenta on top,
	# with source-ID labels at the busiest junction nodes (debug evidence).
	if mode == "overlay":
		var st_o := SurfaceTool.new(); st_o.begin(Mesh.PRIMITIVE_TRIANGLES)
		for seg in reader.segments_by_id.values():
			_ribbon(st_o, seg.get("geometry_local", []), 1.2, Color(1.0, 0.0, 1.0), 1.3)
		_mesh_node("SourceOverlay", st_o)
		var degree := {}
		for seg in reader.segments_by_id.values():
			for endpoint in [str(seg.get("start_node", "")), str(seg.get("end_node", ""))]:
				degree[endpoint] = int(degree.get(endpoint, 0)) + 1
		var node_ids: Array = degree.keys()
		node_ids.sort_custom(func(a, b): return degree[a] > degree[b])
		for nid in node_ids.slice(0, 6):
			var node: Dictionary = reader.graph_nodes_by_id.get(str(nid), {})
			var pos_arr: Array = node.get("position_local", [])
			if pos_arr.size() < 2:
				continue
			var label := Label3D.new()
			label.text = "%s\nosm:%s" % [str(nid), str(node.get("osm_node_id", "?"))]
			label.font_size = 64
			label.pixel_size = 0.5
			label.modulate = Color(1.0, 0.0, 1.0)
			label.outline_size = 8
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.position = reader.godot_pos(float(pos_arr[0]), float(pos_arr[1]), 60.0)
			add_child(label)


func _place_camera(mode: String) -> void:
	var lf: Dictionary = reader.manifest.get("local_frame", {})
	var ext: Dictionary = lf.get("geographic_extent_local_m", {})
	var w := float(ext.get("width", 4000))
	var h := float(ext.get("height", 4000))
	var centre := reader.godot_pos(w * 0.5, h * 0.5, 0.0)
	if mode == "top" or mode == "overlay":
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = maxf(w, h) * 1.08
		camera.position = centre + Vector3(0, 3000, 0)
		camera.look_at(centre, Vector3(0, 0, -1))
	elif mode == "ground":
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = 60.0
		var best: Dictionary = {}
		var best_len := -1.0
		for lane in reader.lanes_by_id.values():
			var seg: Dictionary = reader.segments_by_id.get(str(lane.get("segment_id", "")), {})
			if not (str(seg.get("road_class", "")) in ["primary", "trunk"]):
				continue
			var pts: Array = lane.get("geometry_local", [])
			if pts.size() >= 2:
				var L := Vector2(pts[-1][0] - pts[0][0], pts[-1][1] - pts[0][1]).length()
				if L > best_len:
					best_len = L; best = lane
		if best.is_empty():
			mode = "oblique"
		else:
			var pts: Array = best.get("geometry_local", [])
			var p0: Array = pts[0]
			var p1: Array = pts[mini(pts.size() - 1, 6)]
			if str(best.get("direction", "")) == "reverse":
				p0 = pts[pts.size() - 1]
				p1 = pts[maxi(0, pts.size() - 7)]
			var from_v := reader.godot_pos(float(p0[0]), float(p0[1]), 9.0)
			var to_v := reader.godot_pos(float(p1[0]), float(p1[1]), 2.0)
			camera.position = from_v
			camera.look_at(to_v, Vector3.UP)
			return
	if mode == "oblique":
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = 55.0
		camera.position = centre + Vector3(-w * 0.5, 1700.0, h * 0.55)
		camera.look_at(centre, Vector3.UP)


func _capture(path: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var full := path
	if full.begins_with("res://"):
		full = ProjectSettings.globalize_path(full)
	var dir := full.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err := img.save_png(full)
	if err != OK:
		push_error("WorldDataViewer: screenshot failed err=%d path=%s" % [err, full])
		get_tree().quit(1)
		return
	print("WORLDSHOT saved " + full)
	get_tree().quit(0)
