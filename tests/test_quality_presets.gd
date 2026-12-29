extends GutTest
## M1/M2 contracts: quality presets apply, read back honestly (including
## renderer-aware SSAO/glow degradation), reject unknown names, and restore.
## Uses the real world scene's QualityPresets node, because preset read-back
## of shadow distance / SSAO / glow resolves the scene Sun/Environment.

var _node: QualityPresets
var _world: Node


func before_each() -> void:
	_world = (load("res://scenes/world.tscn") as PackedScene).instantiate()
	add_child_autofree(_world)
	_node = get_tree().get_first_node_in_group("quality_presets") as QualityPresets
	assert_not_null(_node)


func after_each() -> void:
	# Never leak a test preset into other tests or the scenario harness.
	if is_instance_valid(_node):
		_node.apply_preset("medium")


func test_all_presets_apply_and_read_back() -> void:
	for preset_name in ["low", "medium", "high"]:
		assert_true(_node.apply_preset(preset_name), "apply %s" % preset_name)
		var e: Dictionary = QualityPresets.PRESETS[preset_name]
		var a: Dictionary = _node.get_active_settings()
		assert_almost_eq(float(a.resolution_scale), float(e.resolution_scale), 0.001)
		assert_eq(int(a.msaa_3d), int(e.msaa_3d))
		assert_almost_eq(float(a.shadow_max_distance), float(e.shadow_max_distance), 0.01)
		assert_eq(int(a.shadow_atlas_size_requested), int(e.shadow_atlas_size))
		assert_eq(_node.get_preset_name(), preset_name)


func test_unknown_preset_rejected_without_side_effects() -> void:
	assert_true(_node.apply_preset("medium"))
	assert_false(_node.apply_preset("ultra"))
	assert_eq(_node.get_preset_name(), "medium")


func test_post_effects_degrade_honestly_on_unsupported_renderer() -> void:
	assert_true(_node.apply_preset("high"))
	var a: Dictionary = _node.get_active_settings()
	var support: Dictionary = a.feature_support
	# Per-feature: read-back must equal requested-and-supported.
	assert_eq(bool(a.ssao_enabled), bool(a.ssao_supported), "SSAO honest on %s" % a.renderer)
	assert_eq(bool(a.glow_enabled), bool(a.glow_supported), "glow honest on %s" % a.renderer)
	assert_eq(bool(support.ssao), bool(a.ssao_supported))
	assert_eq(bool(support.glow), bool(a.glow_supported))


func test_restore_medium() -> void:
	assert_true(_node.apply_preset("low"))
	assert_true(_node.apply_preset("medium"))
	assert_eq(_node.get_preset_name(), "medium")
	var a: Dictionary = _node.get_active_settings()
	assert_almost_eq(float(a.resolution_scale), 1.0, 0.001)
	assert_eq(int(a.msaa_3d), 2)
