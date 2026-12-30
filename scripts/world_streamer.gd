class_name WorldStreamer
extends Node3D
## Ticket 007 player-centred tile streaming manager.
##
## Policy (configurable, deterministic for a given player path):
##  * The player's current tile is derived from their Godot position.
##  * Desired resident set = tiles within Chebyshev `load_radius_tiles`
##    of the current tile (clamped to the package).
##  * Unload set = resident tiles beyond Chebyshev
##    `load_radius_tiles + unload_margin_tiles` — the margin is the
##    hysteresis band that stops boundary oscillation load/unload churn.
##  * Missing desired tiles queue in priority order: current tile first,
##    then tiles in the direction of recent velocity, then by
##    (distance, ty, tx) — fully deterministic tie-breaking.
##  * At most `tiles_per_tick` tiles load+build per `_process` tick
##    (bounded main-thread work; JSON parse + node creation stay on the
##    main thread, so no off-thread scene mutation can occur). The initial
##    spawn neighbourhood is loaded synchronously via
##    `load_tiles_around_now` before gameplay starts.
##  * Stale-work safety: each load request carries a generation token
##    bumped on teleport/unload/shutdown; a completion whose token is
##    stale (or whose tile is no longer desired) is discarded, never
##    built. Duplicate requests for a resident/queued tile are no-ops.
##  * Unload frees the tile node (mesh + collision) and unloads the
##    reader payload; package index identity survives (reader design).
##
## Diagnostics: `get_diagnostics()` reports current tile, resident/queued
## IDs, per-tile load/build ms, resident feature counts, mesh/collision
## creation counts, failure/retry counts and the reader's resident-byte
## estimate. See docs/world-runtime/STREAMING.md.

signal tile_loaded(tile_id: String)
signal tile_unloaded(tile_id: String)

@export var load_radius_tiles := 1
@export var unload_margin_tiles := 1
@export var tiles_per_tick := 1
@export var package_dir := "res://world_data/harare_slice_v1"

var reader: WorldPackageReader
var builder: WorldTileBuilder
var network: WorldNetworkAccess

var _tiles_root: Node3D
var _resident_nodes: Dictionary = {}   # tile_id -> Node3D
var _queue: Array = []                 # tile_ids, priority order
var _load_generations: Dictionary = {} # tile_id -> int token
var _generation := 0
var _current_tile := ""
var _last_target_pos := Vector3.ZERO
var _has_last_pos := false
var _velocity := Vector3.ZERO
var _load_ms: Dictionary = {}          # tile_id -> last load+build msec
var _failures := 0
var _retries := 0
var _failed_tiles: Dictionary = {}     # tile_id -> true (retried next tick)
var _mesh_count := 0
var _collision_count := 0
var _shutdown := false


func _ready() -> void:
	_tiles_root = Node3D.new()
	_tiles_root.name = "StreamedTiles"
	add_child(_tiles_root)


## Wire the streamer to a loaded-index reader. Creates the builder/network
## facades. Safe to call once before first use (HarareWorld does this).
func setup(p_reader: WorldPackageReader) -> void:
	reader = p_reader
	builder = WorldTileBuilder.new()
	network = WorldNetworkAccess.new(reader)
	if _tiles_root == null:
		_tiles_root = Node3D.new()
		_tiles_root.name = "StreamedTiles"
		add_child(_tiles_root)


## Deterministic desired set for a tile coordinate (pure; unit-testable).
func desired_tiles_for_tile(tx: int, ty: int, radius: int = -1) -> Array:
	var r := load_radius_tiles if radius < 0 else radius
	var out: Array = []
	if reader == null:
		return out
	for tid in reader.tile_order:
		var info: Dictionary = reader.tile_index[str(tid)]
		var dx := absi(int(info.get("tx", 0)) - tx)
		var dy := absi(int(info.get("ty", 0)) - ty)
		if maxi(dx, dy) <= r:
			out.append(str(tid))
	return out


func unload_tiles_for_tile(tx: int, ty: int) -> Array:
	## Resident tiles outside the hysteresis band around (tx,ty).
	var out: Array = []
	if reader == null:
		return out
	var band := load_radius_tiles + unload_margin_tiles
	for tid in _resident_nodes.keys():
		var info: Dictionary = reader.tile_index.get(str(tid), {})
		if info.is_empty():
			continue
		var d := maxi(absi(int(info.get("tx", 0)) - tx), absi(int(info.get("ty", 0)) - ty))
		if d > band:
			out.append(str(tid))
	out.sort()
	return out


func tile_coord_at_godot(pos: Vector3) -> Vector2i:
	if reader == null:
		return Vector2i.ZERO
	var tid := reader.tile_id_at_godot(pos)
	return tile_coord_of(tid)


func tile_coord_of(tile_id: String) -> Vector2i:
	if reader == null or not reader.tile_index.has(tile_id):
		return Vector2i(-9999, -9999)
	var info: Dictionary = reader.tile_index[tile_id]
	return Vector2i(int(info.get("tx", 0)), int(info.get("ty", 0)))


func current_tile() -> String:
	return _current_tile


func resident_tile_ids() -> Array:
	var ids: Array = _resident_nodes.keys()
	ids.sort()
	return ids


func queued_tile_ids() -> Array:
	return _queue.duplicate()


## Teleport/respawn: drop queued work and rebuild priorities next tick.
## Resident tiles keep the normal hysteresis unload rule (generation bump
## invalidates any in-flight tokens).
func notify_teleport() -> void:
	_generation += 1
	_load_generations.clear()
	_queue.clear()
	_failed_tiles.clear()


func shutdown() -> void:
	_shutdown = true
	_generation += 1
	_queue.clear()
	for tid in _resident_nodes.keys():
		_unload_now(str(tid))


func _exit_tree() -> void:
	_shutdown = true
	_generation += 1


func _process(_delta: float) -> void:
	if _shutdown or reader == null:
		return
	var target := _find_follow_target()
	if target != null:
		update_streaming(target.global_position)


func _find_follow_target() -> Node3D:
	var game := get_tree().get_first_node_in_group("game") as GameState
	if game != null:
		return game.get_active()
	return null


## One streaming step for `target_pos` (called from _process and by tests /
## synchronous initial load). Loads at most `budget` queued tiles.
func update_streaming(target_pos: Vector3, budget: int = -1) -> void:
	if _shutdown or reader == null:
		return
	if _has_last_pos:
		_velocity = target_pos - _last_target_pos
	_last_target_pos = target_pos
	_has_last_pos = true
	var coord := tile_coord_at_godot(target_pos)
	if coord == Vector2i(-9999, -9999):
		return
	_current_tile = "t%d_%d" % [coord.x, coord.y]
	# Unload first (frees collision before new tiles could overlap edges).
	for tid in unload_tiles_for_tile(coord.x, coord.y):
		_unload_now(tid)
		tile_unloaded.emit(tid)
	_refresh_queue(coord)
	var allowance := tiles_per_tick if budget < 0 else budget
	var done := 0
	while done < allowance and not _queue.is_empty():
		var tid := str(_queue.pop_front())
		if _resident_nodes.has(tid):
			continue
		if _load_one(tid):
			done += 1
		else:
			# Failure: count a retry, requeue once for a later tick (dropped
			# from this tick's queue if it keeps failing — see _load_one).
			_retries += 1
			if not _failed_tiles.has(tid):
				_failed_tiles[tid] = true
				_queue.append(tid)
			done += 1


func load_tiles_around_now(target_pos: Vector3) -> void:
	## Synchronous initial/spawn load: every desired tile around a position,
	## ignoring the per-tick budget (used once at spawn and for shot setup).
	var coord := tile_coord_at_godot(target_pos)
	if coord == Vector2i(-9999, -9999):
		return
	_current_tile = "t%d_%d" % [coord.x, coord.y]
	_refresh_queue(coord)
	var guard := 0
	while not _queue.is_empty() and guard < 64:
		guard += 1
		var tid := str(_queue.pop_front())
		if not _resident_nodes.has(tid):
			_load_one(tid)


func _refresh_queue(coord: Vector2i) -> void:
	# Drop queued tiles no longer desired (stale after movement/teleport).
	var desired := {}
	for tid in desired_tiles_for_tile(coord.x, coord.y):
		desired[str(tid)] = true
	_queue = _queue.filter(func(t: String) -> bool: return desired.has(t) and not _resident_nodes.has(t))
	# Priority: current tile, then movement-ahead neighbour, then
	# (chebyshev distance, ty, tx). Deterministic.
	var ahead := Vector2i.ZERO
	if _velocity.length() > 0.5:
		var flat := Vector2(_velocity.x, -_velocity.z)  # EN direction
		ahead = Vector2i(signi(roundi(flat.x)), signi(roundi(flat.y)))
	var missing: Array = []
	for tid in desired.keys():
		if not _resident_nodes.has(str(tid)) and not _queue.has(str(tid)):
			missing.append(str(tid))
	missing.sort_custom(func(a: String, b: String) -> bool:
		var ca := tile_coord_of(a)
		var cb := tile_coord_of(b)
		var pa := _priority(ca, coord, ahead)
		var pb := _priority(cb, coord, ahead)
		if pa != pb:
			return pa < pb
		if ca.y != cb.y:
			return ca.y < cb.y
		return ca.x < cb.x)
	_queue.append_array(missing)


func _priority(c: Vector2i, cur: Vector2i, ahead: Vector2i) -> int:
	if c == cur:
		return -100
	var d := maxi(absi(c.x - cur.x), absi(c.y - cur.y))
	var bonus := 0
	if ahead != Vector2i.ZERO and c == cur + ahead:
		bonus = 50
	return d - bonus


func _load_one(tile_id: String) -> bool:
	_generation += 1
	var token := _generation
	_load_generations[tile_id] = token
	var t0 := Time.get_ticks_msec()
	if not reader.load_tile(tile_id):
		_failures += 1
		push_warning("WorldStreamer: load failed for %s: %s" % [tile_id, reader.load_error])
		return false
	# Stale-completion guard (synchronous today; protects the contract if
	# tile data loading becomes asynchronous): a token superseded by a
	# teleport/unload/shutdown discards the build.
	if _shutdown or int(_load_generations.get(tile_id, -1)) != token:
		reader.unload_tile(tile_id)
		return false
	var node := builder.build_tile_node(reader, tile_id)
	if _shutdown or int(_load_generations.get(tile_id, -1)) != token:
		node.free()
		reader.unload_tile(tile_id)
		return false
	_tiles_root.add_child(node)
	_resident_nodes[tile_id] = node
	_failed_tiles.erase(tile_id)
	_load_ms[tile_id] = Time.get_ticks_msec() - t0
	_mesh_count = _count_nodes_of_type(node, "MeshInstance3D")
	_collision_count = _count_nodes_of_type(node, "CollisionShape3D")
	tile_loaded.emit(tile_id)
	return true


func _count_nodes_of_type(root: Node, type_name: String) -> int:
	var n := 0
	for child in root.get_children():
		if child.is_class(type_name):
			n += 1
		n += _count_nodes_of_type(child, type_name)
	return n


func _unload_now(tile_id: String) -> void:
	_generation += 1
	_load_generations.erase(tile_id)
	var node: Node = _resident_nodes.get(tile_id, null)
	if node != null:
		_resident_nodes.erase(tile_id)
		# queue_free defers while in-tree (node disappears at frame end;
		# get_resident_node() already reports absence immediately).
		if is_inside_tree() and node.is_inside_tree():
			node.queue_free()
		else:
			node.free()
	reader.unload_tile(tile_id)


func get_resident_node(tile_id: String) -> Node:
	return _resident_nodes.get(tile_id, null)


func has_resident(tile_id: String) -> bool:
	return _resident_nodes.has(tile_id)


func get_diagnostics() -> Dictionary:
	var features := {"segments": 0, "lanes": 0, "connectors": 0, "buildings": 0, "graph_nodes": 0}
	var meshes := 0
	var collisions := 0
	for tid in _resident_nodes.keys():
		var tile: Dictionary = reader.tiles.get(str(tid), {}) if reader != null else {}
		features["segments"] = int(features["segments"]) + (tile.get("segments", []) as Array).size()
		features["lanes"] = int(features["lanes"]) + (tile.get("lanes", []) as Array).size()
		features["connectors"] = int(features["connectors"]) + (tile.get("connectors", []) as Array).size()
		features["buildings"] = int(features["buildings"]) + (tile.get("buildings", []) as Array).size()
		features["graph_nodes"] = int(features["graph_nodes"]) + (tile.get("graph_nodes", []) as Array).size()
		var node := _resident_nodes[tid] as Node
		if node != null:
			meshes += _count_nodes_of_type(node, "MeshInstance3D")
			collisions += _count_nodes_of_type(node, "CollisionShape3D")
	var total_ms := 0
	for v in _load_ms.values():
		total_ms += int(v)
	return {
		"current_tile": _current_tile,
		"resident_tiles": resident_tile_ids(),
		"resident_count": _resident_nodes.size(),
		"queued_tiles": queued_tile_ids(),
		"load_radius_tiles": load_radius_tiles,
		"unload_margin_tiles": unload_margin_tiles,
		"resident_features": features,
		"mesh_instances": meshes,
		"collision_shapes": collisions,
		"last_load_ms": _load_ms.duplicate(),
		"total_load_ms": total_ms,
		"failures": _failures,
		"retries": _retries,
		"estimated_resident_bytes": reader.estimated_resident_bytes() if reader != null else 0,
		"reader_stats": {
			"tile_loads": reader.stat_tile_loads if reader != null else 0,
			"tile_unloads": reader.stat_tile_unloads if reader != null else 0,
			"duplicate_requests": reader.stat_duplicate_requests if reader != null else 0,
			"load_failures": reader.stat_load_failures if reader != null else 0,
		},
	}


func print_diagnostics() -> void:
	var d := get_diagnostics()
	print("WORLDSTREAM current=%s resident=%d %s queued=%s features=%s meshes=%d collisions=%d failures=%d retries=%d est_bytes=%d" % [
		str(d["current_tile"]), int(d["resident_count"]), str(d["resident_tiles"]), str(d["queued_tiles"]),
		str(d["resident_features"]), int(d["mesh_instances"]), int(d["collision_shapes"]),
		int(d["failures"]), int(d["retries"]), int(d["estimated_resident_bytes"])])
