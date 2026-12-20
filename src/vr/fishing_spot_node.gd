class_name FishingSpotNode
extends Node3D
## River Lum Fishing Spot with animated water ripple ring and bite splash indicator.

const LAYER_FISH_SPOT: int = 128

var spot_id: String = ""
var _ring_mesh: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _bobber_mesh: MeshInstance3D
var _status_label: Label3D
var _is_biting: bool = false
var _is_cast_here: bool = false
var _time: float = 0.0


func setup(p_spot_id: String, world_pos: Vector3) -> void:
	spot_id = p_spot_id
	name = "FishingSpot_%s" % spot_id
	position = world_pos

	_ring_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.50
	_ring_mesh.mesh = torus
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(0.68, 0.92, 1.0, 0.65)
	_ring_mesh.material_override = _ring_mat
	_ring_mesh.position.y = 0.06
	add_child(_ring_mesh)

	_bobber_mesh = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.09
	_bobber_mesh.mesh = sph
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.95, 0.22, 0.16)
	_bobber_mesh.material_override = bmat
	_bobber_mesh.position.y = 0.10
	_bobber_mesh.visible = false
	add_child(_bobber_mesh)

	_status_label = Label3D.new()
	_status_label.text = "Fishing Spot (Net / Rod)"
	_status_label.font_size = 24
	_status_label.pixel_size = 0.0028
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.modulate = Color(0.58, 0.92, 1.0, 0.92)
	_status_label.outline_size = 6
	_status_label.position = Vector3(0.0, 0.72, 0.0)
	add_child(_status_label)

	var area := Area3D.new()
	area.collision_layer = LAYER_FISH_SPOT
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta("fishing_spot_id", spot_id)
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.65
	cyl.height = 1.50
	cs.shape = cyl
	area.add_child(cs)
	add_child(area)

	GameState.fishing.cast_landed.connect(_on_cast_landed)
	GameState.fishing.fish_bite_cue.connect(_on_fish_bite)
	GameState.fishing.fish_caught.connect(func(_s: String, _f: String, _x: float, _p: Vector3) -> void: _reset_visuals())
	GameState.fishing.fish_escaped.connect(func(_s: String, _r: String) -> void: _reset_visuals())


func _on_cast_landed(sid: String, tool_id: String, _wpos: Vector3) -> void:
	if sid != spot_id:
		return
	_is_cast_here = true
	_is_biting = false
	_bobber_mesh.visible = true
	var t_name: String = "Net" if tool_id == "small_fishing_net" else "Line"
	_status_label.text = "%s in water... wait for splash!" % t_name
	_status_label.modulate = Color(0.85, 0.95, 1.0, 0.95)


func _on_fish_bite(sid: String, tool_id: String, _wpos: Vector3) -> void:
	if sid != spot_id:
		return
	_is_biting = true
	var action_hint: String = "PULL BACK!" if tool_id == "small_fishing_net" else "YANK UP!"
	_status_label.text = "SPLASH! BITE — %s" % action_hint
	_status_label.modulate = Color(1.0, 0.88, 0.18, 1.0)
	_ring_mat.albedo_color = Color(1.0, 0.92, 0.30, 0.95)


func _reset_visuals() -> void:
	_is_cast_here = false
	_is_biting = false
	_bobber_mesh.visible = false
	_status_label.text = "Fishing Spot (Net / Rod)"
	_status_label.modulate = Color(0.58, 0.92, 1.0, 0.92)
	_ring_mat.albedo_color = Color(0.68, 0.92, 1.0, 0.65)


func _process(delta: float) -> void:
	_time += delta
	var pulse: float = 1.0 + (0.28 * sin(_time * 12.0) if _is_biting else 0.10 * sin(_time * 2.8))
	_ring_mesh.scale = Vector3(pulse, 1.0, pulse)
	if _bobber_mesh.visible:
		_bobber_mesh.position.y = 0.02 + (0.08 * sin(_time * 18.0) if _is_biting else 0.03 * sin(_time * 3.5))
