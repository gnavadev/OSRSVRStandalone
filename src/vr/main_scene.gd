extends Node3D
## Root scene script for Project Gielinor VR (Lumbridge + Woodcutting 117HD MVP).
## Configures 117HD ACES tonemapping, warm golden sunlight, sky ambient bounce,
## cascaded directional shadows, and atmospheric aerial-perspective fog.

var world: LumbridgeWorld
var player_rig: XrPlayerRig
var feedback: WorldFeedback


func _ready() -> void:
	_setup_117hd_environment_and_sun()

	world = LumbridgeWorld.new()
	world.name = "LumbridgeWorld"
	add_child(world)

	player_rig = XrPlayerRig.new()
	player_rig.name = "XrPlayerRig"
	add_child(player_rig)

	feedback = WorldFeedback.new()
	feedback.name = "WorldFeedback"
	feedback.set_player_reference(player_rig)
	add_child(feedback)


func _setup_117hd_environment_and_sun() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.26, 0.48, 0.82)
	sky_mat.sky_horizon_color = Color(0.70, 0.81, 0.92)
	sky_mat.ground_horizon_color = Color(0.64, 0.74, 0.82)
	sky_mat.ground_bottom_color = Color(0.22, 0.30, 0.18)
	sky_mat.sun_angle_max = 22.0
	sky_mat.sun_curve = 0.12

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.04
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.76
	env.ambient_light_color = Color(0.72, 0.80, 0.92)
	env.ambient_light_energy = 0.82

	# 117HD soft aerial-perspective horizon fog blending distant map squares into sky
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.82, 0.92)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0036
	env.fog_aerial_perspective = 0.52
	env.fog_sky_affect = 0.18

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun117HD"
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 1.28
	sun.rotation_degrees = Vector3(-46.0, -42.0, 0.0)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.4
	sun.shadow_blur = 1.25
	sun.directional_shadow_max_distance = 75.0
	add_child(sun)
