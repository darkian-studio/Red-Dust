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
## them (Forward+/Mobile); on other renderers the request is logged and the
## features are left off rather than silently claimed active -- read the
## honest read-back from get_active_settings().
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
		var effects_requested := bool(p.ssao_enabled) or bool(p.glow_enabled)
		if effects_requested and not _renderer_supports_post_effects():
			push_warning("QualityPresets: preset '%s' requests SSAO/glow but renderer '%s' does not support them; leaving them off" % [preset_name, _rendering_method()])
			env.ssao_enabled = false
			env.glow_enabled = false
		else:
			env.ssao_enabled = bool(p.ssao_enabled)
			env.glow_enabled = bool(p.glow_enabled)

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
		"post_effects_supported": _renderer_supports_post_effects(),
	}


func _rendering_method() -> String:
	return String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "unknown"))


func _renderer_supports_post_effects() -> bool:
	# SSAO/glow exist in Forward+ and Mobile; not in Compatibility.
	return _rendering_method() in ["forward_plus", "mobile"]


func _find_sun() -> DirectionalLight3D:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	for node in scene.find_children("*", "DirectionalLight3D", true, false):
		return node as DirectionalLight3D
	return null


func _find_environment() -> Environment:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	for node in scene.find_children("*", "WorldEnvironment", true, false):
		var we := node as WorldEnvironment
		if we != null and we.environment != null:
			return we.environment
	return null
