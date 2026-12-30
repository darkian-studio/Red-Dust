class_name WorldNetworkAccess
extends RefCounted
## Godot-side world/network access interface for future simulation
## consumers (Ticket 007 §3.2). This is the small, documented contract a
## future traffic adapter (e.g. for the independent C++ Red Dust Traffic
## Engine in darkian-studio/rd-traffic) would consume. It exposes stable
## package IDs, lane/connector geometry, legal successors, restrictions and
## coordinate/height conversion WITHOUT leaking package file layout.
##
## It deliberately does NOT implement traffic semantics: no car-following,
## lane-changing, gap acceptance or junction negotiation lives here, and
## nothing here claims OTS/rd-traffic behaviour. The authoritative graph
## remains the package (docs/world-data/SCHEMA.md §4/§9); this class is a
## read/query facade over WorldPackageReader. Queries may load the owning
## tile on demand (see reader.ensure_feature_loaded); returned records are
## the package dictionaries — callers must treat them as read-only.

var reader: WorldPackageReader


func _init(p_reader: WorldPackageReader = null) -> void:
	reader = p_reader


## --- Stable-ID records ({} when unresolved) --------------------------------

func get_node(node_id: String) -> Dictionary:
	return reader.get_node_rec(node_id) if reader != null else {}


func get_segment(segment_id: String) -> Dictionary:
	return reader.get_segment_rec(segment_id) if reader != null else {}


func get_lane(lane_id: String) -> Dictionary:
	return reader.get_lane_rec(lane_id) if reader != null else {}


func get_connector(connector_id: String) -> Dictionary:
	return reader.get_connector_rec(connector_id) if reader != null else {}


func get_building(building_id: String) -> Dictionary:
	return reader.get_building_rec(building_id) if reader != null else {}


func feature_tile(feature_id: String) -> String:
	return reader.feature_tile(feature_id) if reader != null else ""


## --- Lane graph queries -----------------------------------------------------

func lane_successors(lane_id: String) -> Array:
	var lane := get_lane(lane_id)
	return lane.get("successors", []) if not lane.is_empty() else []


func lane_predecessors(lane_id: String) -> Array:
	var lane := get_lane(lane_id)
	return lane.get("predecessors", []) if not lane.is_empty() else []


## Legal junction connectors leaving `lane_id` (connector IDs), from the
## package-wide index. Records load on demand via get_connector().
func legal_connectors_from_lane(lane_id: String) -> Array:
	if reader == null:
		return []
	return (reader.connectors_by_from_lane.get(lane_id, []) as Array).duplicate()


func legal_connectors_to_lane(lane_id: String) -> Array:
	if reader == null:
		return []
	return (reader.connectors_by_to_lane.get(lane_id, []) as Array).duplicate()


## Connector record with endpoints resolved to lane records.
func connector_with_lanes(connector_id: String) -> Dictionary:
	var c := get_connector(connector_id)
	if c.is_empty():
		return {}
	return {
		"connector": c,
		"from_lane": get_lane(str(c.get("from_lane", ""))),
		"to_lane": get_lane(str(c.get("to_lane", ""))),
	}


func segment_lanes(segment_id: String) -> Array:
	## All directed lane IDs of a segment, from the index (travel order is
	## the lane records' own direction fields; IDs are stable).
	if reader == null:
		return []
	var out: Array = []
	for lane_id in reader.lane_summaries.keys():
		var s: Dictionary = reader.lane_summaries[lane_id]
		if str(s.get("segment_id", "")) == segment_id:
			out.append(str(lane_id))
	out.sort()
	return out


func turn_restrictions() -> Array:
	## Mapped turn restrictions from the manifest (source records; the
	## unresolved via-way relation is absent here by design — see SCHEMA).
	return reader.manifest.get("turn_restrictions", []) if reader != null else []


## --- Geometry / placement ---------------------------------------------------

## Directed lane centreline points (EN [x,y] arrays) in TRAVEL order.
func lane_geometry_travel_order(lane_id: String) -> Array:
	var lane := get_lane(lane_id)
	if lane.is_empty():
		return []
	var pts: Array = (lane.get("geometry_local", []) as Array).duplicate()
	if str(lane.get("direction", "forward")) == "reverse":
		pts.reverse()
	return pts


## Place an agent on a lane at arc-length fraction `t` (0..1) of travel.
## Returns a Godot Transform3D: origin on the lane centreline at terrain
## height (+lift), -Z along travel direction. Identity with NAN origin
## when unresolvable. This is placement only — no traffic behaviour.
func place_on_lane(lane_id: String, t: float, lift: float = 0.0) -> Transform3D:
	var pts := lane_geometry_travel_order(lane_id)
	if pts.size() < 2:
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	var total := 0.0
	for i in range(pts.size() - 1):
		total += _seg_len(pts[i], pts[i + 1])
	if total <= 0.0:
		return Transform3D(Basis.IDENTITY, Vector3(NAN, NAN, NAN))
	var target := clampf(t, 0.0, 1.0) * total
	var acc := 0.0
	for i in range(pts.size() - 1):
		var seg_len := _seg_len(pts[i], pts[i + 1])
		if acc + seg_len >= target and seg_len > 0.0:
			var f := (target - acc) / seg_len
			var a: Array = pts[i]
			var b: Array = pts[i + 1]
			var ex := lerpf(float(a[0]), float(b[0]), f)
			var ny := lerpf(float(a[1]), float(b[1]), f)
			var dir2 := Vector2(float(b[0]) - float(a[0]), float(b[1]) - float(a[1])).normalized()
			var godot_dir := Vector3(dir2.x, 0.0, -dir2.y)
			var basis := Basis.looking_at(godot_dir, Vector3.UP)
			# Placement may load the owning terrain tile (documented query
			# side effect); height stays honest NAN if truly no-data.
			return Transform3D(basis, Vector3(ex, reader.ensure_height_at_local(ex, ny) + lift, -ny))
		acc += seg_len
	var last: Array = pts[pts.size() - 1]
	return Transform3D(Basis.IDENTITY, Vector3(float(last[0]), reader.ensure_height_at_local(float(last[0]), float(last[1])) + lift, -float(last[1])))


func _seg_len(a: Array, b: Array) -> float:
	return Vector2(float(b[0]) - float(a[0]), float(b[1]) - float(a[1])).length()


## --- Coordinate / height service --------------------------------------------

func en_to_godot(x: float, y: float, height_m: float) -> Vector3:
	return Vector3(x, height_m, -y)


func godot_to_en(pos: Vector3) -> Vector2:
	return Vector2(pos.x, -pos.z)


## Bilinear terrain height (NAN on no-data/outside/unloaded tile).
func height_at_en(x: float, y: float) -> float:
	return reader.height_at_local(x, y) if reader != null else NAN


func height_at_godot(pos: Vector3) -> float:
	return height_at_en(pos.x, -pos.z)


## Owning tile ID for a Godot position ("" outside the package).
func tile_at_godot(pos: Vector3) -> String:
	return reader.tile_id_at_godot(pos) if reader != null else ""
