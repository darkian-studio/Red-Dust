class_name QualityPresets
extends Node
## Central, runtime application of the Low/Medium/High quality presets (M1
## skeleton; renderer choice and per-device defaults are M2, art direction
## is M7). Presets touch only rendering knobs -- resolution scale, MSAA,
## shadow reach/atlas, SSAO and glow toggles. They never alter physics tick,
## movement, vehicle handling or any other simulation behaviour, and no
## gameplay script contains preset conditionals.
##
## Today's look is the starting Medium: MSAA 4x (project.godot
## rendering/anti_aliasing/quality/msaa_3d=2), scale 1.0, directional shadow
## distance 260 m (world.tscn Sun), SSAO + glow on (world.tscn Environment).
##
## Select for development with a command-line flag, e.g.
##   godot --path . -- --quality=low
##   godot --path . -- --quality=high --benchmark
## or call apply_preset("low" | "medium" | "high") / get_active_settings()
## from dev tooling. Default (no flag) is Medium.

## Requested values per preset. `shadow_atlas_size` is applied through
## RenderingServer.directional_shadow_atlas_set_size(); Godot 4.7 exposes no
## getter for it, so read-back reports it as requested (see
## get_active_settings). `shadow_max_distance` is read back from the Sun.
const PRESETS := {
	"low": {
		"resolution_scale": 0.75,
		"msaa_3d": 0,  # Viewport.MSAA_DISABLED
		"shadow_atlas_size": 1024,
		"shadow_max_distance": 120.0,
		"ssao_enabled": false,
		"glow_enabled": false,
	},
	"medium": {
		"resolution_scale": 1.0,
		"msaa_3d": 2,  # Viewport.MSAA_4X -- matches project.godot today
		"shadow_atlas_size": 4096,
		"shadow_max_distance": 260.0,
		"ssao_enabled": true,
		"glow_enabled": true,
	},
	"high": {
		"resolution_scale": 1.25,
		"msaa_3d": 3,  # Viewport.MSAA_8X
		"shadow_atlas_size": 8192,
		"shadow_max_distance": 400.0,
		"ssao_enabled": true,
		"glow_enabled": true,
	},
}

var _preset_name := "medium"
var _shadow_atlas_size_requested := 4096


func _ready() -> void:
	add_to_group("quality_presets")
	_preset_name = _preset_from_cmdline()
	apply_preset(_preset_name)


## Parse --quality=<name> (also accepts --quality-<name>) from user args.
func _preset_from_cmdline() -> String:
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		var a := String(arg)
		if a.begins_with("--quality="):
			var name := a.trim_prefix("--quality=").to_lower()
			if PRESETS.has(name):
				return name
		for known in PRESETS.keys():
			if a == "--quality-" + known:
				return known
	return "medium"


func get_preset_name() -> String:
	return _preset_name


## Apply a preset centrally. Returns false (and changes nothing) for an
## unknown name. SSAO/glow are only honoured where the renderer supports
## them (per-feature, see get_renderer_feature_support); elsewhere the
## request is logged, forced off, and read back honestly.
func apply_preset(preset_name: String) -> bool:
	if not PRESETS.has(preset_name):
		push_warning("QualityPresets: unknown preset '%s'" % preset_name)
		return false
	var p: Dictionary = PRESETS[preset_name]
	_preset_name = preset_name

	var viewport := get_viewport()
	viewport.scaling_3d_scale = float(p.resolution_scale)
	viewport.msaa_3d = int(p.msaa_3d)
	# Record the same values as project settings for inspection/benchmarks.
	ProjectSettings.set_setting("rendering/scaling_3d/scale", float(p.resolution_scale))
	ProjectSettings.set_setting("rendering/anti_aliasing/quality/msaa_3d", int(p.msaa_3d))

	_shadow_atlas_size_requested = int(p.shadow_atlas_size)
	RenderingServer.directional_shadow_atlas_set_size(_shadow_atlas_size_requested, false)

	var sun := _find_sun()
	if sun != null:
		sun.directional_shadow_max_distance = float(p.shadow_max_distance)

	var env := _find_environment()
	if env != null:
		# Per-feature degradation (measured on Godot 4.7, see M2 audit B4):
		# the Mobile renderer warns "SSAO is only available when using the
		# Forward+ or Compatibility renderers" and ignores SSAO; glow drew
		# no such warning on any of the three renderers.
		env.ssao_enabled = bool(p.ssao_enabled) and _renderer_supports_ssao()
		env.glow_enabled = bool(p.glow_enabled) and _renderer_supports_glow()
		if bool(p.ssao_enabled) and not _renderer_supports_ssao():
			push_warning("QualityPresets: preset '%s' requests SSAO but renderer '%s' does not support it; leaving it off" % [preset_name, _rendering_method()])
		if bool(p.glow_enabled) and not _renderer_supports_glow():
			push_warning("QualityPresets: preset '%s' requests glow but renderer '%s' does not support it; leaving it off" % [preset_name, _rendering_method()])

	print("quality preset '%s' applied: scale=%.2f msaa=%d shadow_atlas=%d shadow_dist=%.0fm ssao=%s glow=%s (renderer=%s)" % [
		preset_name, float(p.resolution_scale), int(p.msaa_3d), _shadow_atlas_size_requested,
		float(p.shadow_max_distance), str(bool(p.ssao_enabled)), str(bool(p.glow_enabled)), _rendering_method()])
	return true


## Actual read-back of what is in effect now (not just what was requested),
## for the quality-check harness and the benchmark report.
func get_active_settings() -> Dictionary:
	var viewport := get_viewport()
	var sun := _find_sun()
	var env := _find_environment()
	return {
		"preset": _preset_name,
		"resolution_scale": viewport.scaling_3d_scale,
		"msaa_3d": int(viewport.msaa_3d),
		"shadow_atlas_size_requested": _shadow_atlas_size_requested,
		"shadow_max_distance": sun.directional_shadow_max_distance if sun != null else -1.0,
		"shadow_enabled": sun.shadow_enabled if sun != null else false,
		"ssao_enabled": env.ssao_enabled if env != null else false,
		"glow_enabled": env.glow_enabled if env != null else false,
		"renderer": _rendering_method(),
		"post_effects_supported": _renderer_supports_ssao() or _renderer_supports_glow(),
		"ssao_supported": _renderer_supports_ssao(),
		"glow_supported": _renderer_supports_glow(),
		"feature_support": get_renderer_feature_support(),
	}


## Which preset knobs the active renderer can honour (renderer-aware quality
## policy, M2; corrected from the M1 mapping with Godot 4.7 engine-warning
## evidence in the M2 audit). SSAO: Forward+ and Compatibility (the Mobile
## renderer warns it is unavailable there); glow: all three configured
## methods. Resolution scale, MSAA and the shadow controls are applied on
## every renderer and verified by read-back. NOTE: this keys off the
## configured ProjectSettings renderer, which is the shipped renderer in
## exports; a --rendering-method CLI override does not change the setting
## (measured in M2), so dev smoke runs under another renderer may still
## attempt a feature the engine then ignores with a warning.
func get_renderer_feature_support() -> Dictionary:
	return {
		"renderer": _rendering_method(),
		"ssao": _renderer_supports_ssao(),
		"glow": _renderer_supports_glow(),
		"resolution_scale": true,
		"msaa_3d": true,
		"shadow_distance": true,
	}


func _rendering_method() -> String:
	return String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"))


func _renderer_supports_ssao() -> bool:
	# Godot 4.7 Mobile renderer: SSAO unavailable (engine warning, M2 probe).
	return _rendering_method() in ["forward_plus", "gl_compatibility"]


func _renderer_supports_glow() -> bool:
	return _rendering_method() in ["forward_plus", "mobile", "gl_compatibility"]


func _scene_search_root() -> Node:
	# Prefer the current scene; fall back to this node's topmost ancestor
	# (unit-test runners and embedded scenes may have no current_scene).
	if get_tree() != null and get_tree().current_scene != null:
		return get_tree().current_scene
	var node: Node = self
	while node.get_parent() != null and not (node.get_parent() is Window):
		node = node.get_parent()
	return node


func _find_sun() -> DirectionalLight3D:
	var scene := _scene_search_root()
	if scene == null:
		return null
	for node in scene.find_children("*", "DirectionalLight3D", true, false):
		return node as DirectionalLight3D
	return null


func _find_environment() -> Environment:
	var scene := _scene_search_root()
	if scene == null:
		return null
	for node in scene.find_children("*", "WorldEnvironment", true, false):
		var we := node as WorldEnvironment
		if we != null and we.environment != null:
			return we.environment
	return null
