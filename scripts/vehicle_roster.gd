class_name VehicleRoster
extends RefCounted
## Ticket 008 (M5): single data-driven vehicle roster. Every enterable
## VehicleBody3D category is defined ONCE here (stable id, display name,
## scene, collision proxy, handling, driver anchor, camera); scenes carry
## only their `vehicle_type_id`, and car.gd applies this tuning. No
## scattered class-name conditionals anywhere else.
##
## Units/assumptions (gameplay tuning, NOT real-world calibration):
##  * mass_kg, collision_size_m (metres, vehicle-local: x width, y height,
##    z length, -Z forward), driver_anchor_local (metres, vehicle-local;
##    +X is the vehicle's right side when facing -Z).
##  * max_engine_force / max_brake_force are Godot VehicleBody3D force
##    units as previously exported per scene (car.gd semantics preserved:
##    sedan keeps its exact pre-roster values as the regression baseline).
##  * speeds in km/h; steer angles in radians; steer_speed in rad/s.
##  * camera_distance_m / camera_height_m are follow-camera mount offsets.
##
## Zimbabwe drives on the LEFT, so road vehicles are right-hand drive:
## the driver anchor has x > 0 (vehicle's right). Exit candidates put the
## driver side first. Placeholders: pickup/kombi/truck bodies are
## lightweight procedural geometry (see scenes/*.tscn), clearly labelled
## placeholders — not authentic local models.

const SEDAN := "sedan"
const PICKUP := "pickup"
const KOMBI := "kombi"
const TRUCK := "truck"

const ORDER := [SEDAN, PICKUP, KOMBI, TRUCK]

const CONFIGS := {
	SEDAN: {
		"id": SEDAN,
		"display_name": "Sedan",
		"category": "sedan (ordinary passenger car)",
		"scene_path": "res://scenes/car.tscn",
		"placeholder": false,
		"mass_kg": 1250.0,
		"collision_size_m": Vector3(1.9, 1.1, 4.2),
		"max_engine_force": 2600.0,
		"top_speed_kmh": 175.0,
		"boost_force_multiplier": 1.9,
		"boost_top_speed_kmh": 265.0,
		"reverse_force_factor": 0.4,
		"max_brake_force": 45.0,
		"coast_brake": 2.0,
		"max_steer_angle_rad": 0.5,
		"steer_speed_rad_s": 3.2,
		"high_speed_steer_factor": 0.35,
		"self_right_delay_s": 2.0,
		"driver_anchor_local": Vector3(0.45, 0.35, -0.35),
		"collision_centre_local": Vector3(0.0, 0.3, 0.0),
		"enter_distance_m": 4.5,
		"camera_distance_m": 9.0,
		"camera_height_m": 3.4,
	},
	PICKUP: {
		"id": PICKUP,
		"display_name": "Pickup (bakkie)",
		"category": "pickup / bakkie",
		"scene_path": "res://scenes/pickup.tscn",
		"placeholder": true,
		"mass_kg": 1650.0,
		"collision_size_m": Vector3(2.0, 1.7, 5.3),
		"max_engine_force": 3800.0,
		"top_speed_kmh": 155.0,
		"boost_force_multiplier": 1.5,
		"boost_top_speed_kmh": 190.0,
		"reverse_force_factor": 0.45,
		"max_brake_force": 70.0,
		"coast_brake": 3.0,
		"max_steer_angle_rad": 0.48,
		"steer_speed_rad_s": 2.6,
		"high_speed_steer_factor": 0.38,
		"self_right_delay_s": 2.0,
		"driver_anchor_local": Vector3(0.48, 0.45, -1.45),
		"collision_centre_local": Vector3(0.0, 0.85, 0.0),
		"enter_distance_m": 5.0,
		"camera_distance_m": 10.0,
		"camera_height_m": 3.9,
	},
	KOMBI: {
		"id": KOMBI,
		"display_name": "Kombi (minibus)",
		"category": "kombi-class minibus",
		"scene_path": "res://scenes/kombi.tscn",
		"placeholder": true,
		"mass_kg": 2300.0,
		"collision_size_m": Vector3(2.0, 2.2, 5.6),
		"max_engine_force": 5200.0,
		"top_speed_kmh": 135.0,
		"boost_force_multiplier": 1.35,
		"boost_top_speed_kmh": 165.0,
		"reverse_force_factor": 0.45,
		"max_brake_force": 95.0,
		"coast_brake": 4.0,
		"max_steer_angle_rad": 0.42,
		"steer_speed_rad_s": 2.2,
		"high_speed_steer_factor": 0.4,
		"self_right_delay_s": 2.0,
		"driver_anchor_local": Vector3(0.48, 0.5, -1.7),
		"collision_centre_local": Vector3(0.0, 1.1, 0.0),
		"enter_distance_m": 5.2,
		"camera_distance_m": 11.0,
		"camera_height_m": 4.4,
	},
	TRUCK: {
		"id": TRUCK,
		"display_name": "Heavy truck",
		"category": "heavy truck",
		"scene_path": "res://scenes/truck.tscn",
		"placeholder": true,
		"mass_kg": 3800.0,
		"collision_size_m": Vector3(2.4, 2.4, 6.6),
		"max_engine_force": 9000.0,
		"top_speed_kmh": 115.0,
		"boost_force_multiplier": 1.5,
		"boost_top_speed_kmh": 150.0,
		"reverse_force_factor": 0.55,
		"max_brake_force": 120.0,
		"coast_brake": 2.0,
		"max_steer_angle_rad": 0.45,
		"steer_speed_rad_s": 2.4,
		"high_speed_steer_factor": 0.45,
		"self_right_delay_s": 2.0,
		"driver_anchor_local": Vector3(0.55, 0.6, -2.35),
		"collision_centre_local": Vector3(0.0, 1.4, 0.0),
		"enter_distance_m": 5.5,
		"camera_distance_m": 12.0,
		"camera_height_m": 4.8,
	},
}

const REQUIRED_KEYS := [
	"id", "display_name", "category", "scene_path", "placeholder", "mass_kg",
	"collision_size_m", "max_engine_force", "top_speed_kmh",
	"boost_force_multiplier", "boost_top_speed_kmh", "reverse_force_factor",
	"max_brake_force", "coast_brake", "max_steer_angle_rad",
	"steer_speed_rad_s", "high_speed_steer_factor", "self_right_delay_s",
	"driver_anchor_local", "collision_centre_local", "enter_distance_m", "camera_distance_m",
	"camera_height_m",
]


static func get_config(vehicle_type_id: String) -> Dictionary:
	# Unknown/empty ids fall back to the sedan baseline (legacy scenes
	# that predate the roster), never to a silent zero-config.
	var cfg: Dictionary = CONFIGS.get(vehicle_type_id, CONFIGS[SEDAN])
	return cfg.duplicate()


static func has_config(vehicle_type_id: String) -> bool:
	return CONFIGS.has(vehicle_type_id)


static func category_ids() -> Array:
	return ORDER.duplicate()


## Static validation of one config record. Returns failure strings
## (empty = valid). Scene-file existence is checked too.
static func validate_config(cfg: Dictionary) -> Array[String]:
	var failures: Array[String] = []
	var vid := str(cfg.get("id", ""))
	if vid == "":
		failures.append("vehicle config missing id")
	for key in REQUIRED_KEYS:
		if not cfg.has(key):
			failures.append("%s: missing key %s" % [vid, key])
	if not failures.is_empty():
		return failures
	if float(cfg["mass_kg"]) <= 0.0:
		failures.append("%s: mass_kg must be > 0" % vid)
	if float(cfg["max_engine_force"]) <= 0.0:
		failures.append("%s: max_engine_force must be > 0" % vid)
	if float(cfg["top_speed_kmh"]) <= 0.0 or float(cfg["boost_top_speed_kmh"]) <= float(cfg["top_speed_kmh"]):
		failures.append("%s: top/boost speeds invalid (boost must exceed top)" % vid)
	if float(cfg["max_brake_force"]) <= 0.0:
		failures.append("%s: max_brake_force must be > 0" % vid)
	var steer := float(cfg["max_steer_angle_rad"])
	if steer <= 0.0 or steer > 0.9:
		failures.append("%s: max_steer_angle_rad out of range (0, 0.9]" % vid)
	if float(cfg["steer_speed_rad_s"]) <= 0.0:
		failures.append("%s: steer_speed_rad_s must be > 0" % vid)
	var factor := float(cfg["high_speed_steer_factor"])
	if factor <= 0.0 or factor > 1.0:
		failures.append("%s: high_speed_steer_factor out of range (0, 1]" % vid)
	var size: Vector3 = cfg["collision_size_m"]
	if size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		failures.append("%s: collision_size_m must be positive on every axis" % vid)
	var anchor: Vector3 = cfg["driver_anchor_local"]
	# Zimbabwe (left-hand traffic) => right-hand drive: driver on vehicle's
	# right (+X local), inside the collision proxy footprint.
	if anchor.x <= 0.0:
		failures.append("%s: driver anchor must be on vehicle right (+X, RHD for LHT)" % vid)
	if absf(anchor.x) >= size.x * 0.5 or absf(anchor.z) >= size.z * 0.5:
		failures.append("%s: driver anchor outside collision footprint" % vid)
	if float(cfg["camera_distance_m"]) <= 0.0 or float(cfg["camera_height_m"]) <= 0.0:
		failures.append("%s: camera offsets must be > 0" % vid)
	if float(cfg["enter_distance_m"]) <= 0.0:
		failures.append("%s: enter_distance_m must be > 0" % vid)
	var scene_path := str(cfg["scene_path"])
	if not ResourceLoader.exists(scene_path):
		failures.append("%s: scene missing: %s" % [vid, scene_path])
	return failures


static func validate_all() -> Array[String]:
	var failures: Array[String] = []
	for vid in ORDER:
		failures.append_array(validate_config(CONFIGS[vid]))
	# Meaningful differentiation (a truck must not handle like a sedan):
	# mass and length strictly increase sedan < pickup < kombi < truck.
	var masses := [float(CONFIGS[SEDAN]["mass_kg"]), float(CONFIGS[PICKUP]["mass_kg"]), float(CONFIGS[KOMBI]["mass_kg"]), float(CONFIGS[TRUCK]["mass_kg"])]
	for i in range(masses.size() - 1):
		if not masses[i] < masses[i + 1]:
			failures.append("roster mass ordering broken at %s" % ORDER[i])
	var steer_sedan := float(CONFIGS[SEDAN]["max_steer_angle_rad"])
	var steer_truck := float(CONFIGS[TRUCK]["max_steer_angle_rad"])
	if not steer_truck < steer_sedan:
		failures.append("truck steering lock must be below sedan")
	var top_sedan := float(CONFIGS[SEDAN]["top_speed_kmh"])
	var top_truck := float(CONFIGS[TRUCK]["top_speed_kmh"])
	if not top_truck < top_sedan:
		failures.append("truck top speed must be below sedan")
	return failures


## Ordered world-space exit candidates for a vehicle transform + config.
## Driver side (+X local) first (RHD/LHT), then passenger side, then
## front/back, then far variants. Offsets scale with the collision proxy
## so a kombi/truck steps clear of its wider body. Pure: callers validate
## each candidate against terrain/buildings/obstacles.
static func exit_candidates(vehicle_tf: Transform3D, cfg: Dictionary) -> Array[Vector3]:
	var size: Vector3 = cfg.get("collision_size_m", Vector3(1.9, 1.1, 4.2))
	var anchor: Vector3 = cfg.get("driver_anchor_local", Vector3(0.45, 0.35, -0.35))
	var side_x := size.x * 0.5 + 1.1
	var driver_side := 1.0 if anchor.x >= 0.0 else -1.0
	var locals := [
		Vector3(driver_side * side_x, 0.0, anchor.z),
		Vector3(driver_side * side_x, 0.0, anchor.z + size.z * 0.28),
		Vector3(driver_side * side_x, 0.0, anchor.z - size.z * 0.28),
		Vector3(-driver_side * side_x, 0.0, anchor.z),
		Vector3(driver_side * (side_x + 0.9), 0.0, anchor.z),
		Vector3(-driver_side * (side_x + 0.9), 0.0, anchor.z),
		Vector3(0.0, 0.0, -size.z * 0.5 - 1.4),
		Vector3(0.0, 0.0, size.z * 0.5 + 1.4),
	]
	var out: Array[Vector3] = []
	for local in locals:
		out.append(vehicle_tf * local)
	return out


## True when a world point lies inside the vehicle's collision proxy
## (with `margin_m` growth). Pure transform test for exit validation.
static func is_point_inside_vehicle(world_point: Vector3, vehicle_tf: Transform3D, cfg: Dictionary, margin_m: float = 0.0) -> bool:
	var size: Vector3 = cfg.get("collision_size_m", Vector3(1.9, 1.1, 4.2))
	var centre: Vector3 = cfg.get("_collision_centre_local", Vector3.ZERO)
	var local: Vector3 = vehicle_tf.affine_inverse() * world_point
	var rel := local - centre
	return absf(rel.x) < size.x * 0.5 + margin_m and absf(rel.z) < size.z * 0.5 + margin_m \
		and absf(rel.y) < size.y * 0.5 + margin_m
