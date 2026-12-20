class_name TreeNode
extends Node3D
## Interactive Authentic OSRS Tree in Lumbridge (Normal, Dead, Oak, Willow, Yew).
## Loads exact Jagex tree & matched stump .glb models at 1.20 m/tile scale,
## swaps meshes on Forestry depletion/respawn, and exposes trunk Area3D for axe swings.

const LAYER_WORLD_SOLID: int = 1
const LAYER_CHOP_TARGET: int = 4

var tree_id: String = ""
var tier: String = "normal"
var tile: Vector2i = Vector2i.ZERO

var _intact_visual: Node3D = null
var _stump_visual: Node3D = null
var _chop_area: Area3D = null
var _solid_body: StaticBody3D = null
var _hover_label: Label3D = null
var _hover_timer: float = 0.0
var _progress_label: Label3D = null
var _progress_timer: float = 0.0


func setup(
	p_tree_id: String,
	p_tier: String,
	p_tile: Vector2i,
	tree_cfg: Dictionary,
	placement_meta: Dictionary = {}
) -> void:
	tree_id = p_tree_id
	tier = p_tier
	tile = p_tile
	name = "Tree_%s" % tree_id

	var intact_path: String = str(
		placement_meta.get(
			"intact_mesh",
			tree_cfg.get("intact_mesh", "res://private_assets/osrs/objects/tree_normal.glb")
		)
	)
	var stump_path: String = str(
		placement_meta.get(
			"stump_mesh",
			tree_cfg.get("stump_mesh", "res://private_assets/osrs/objects/stump_normal.glb")
		)
	)
	var rot_steps: int = int(placement_meta.get("rotation", 0)) & 3
	var yaw_deg: float = -float(rot_steps) * 90.0

	_intact_visual = OsrsMaterialApplier.instantiate_glb(intact_path)
	if _intact_visual == null:
		_intact_visual = _build_fallback_mesh(false)
	_intact_visual.rotation_degrees.y = yaw_deg
	add_child(_intact_visual)

	_stump_visual = OsrsMaterialApplier.instantiate_glb(stump_path)
	if _stump_visual == null:
		_stump_visual = _build_fallback_mesh(true)
	_stump_visual.rotation_degrees.y = yaw_deg
	_stump_visual.visible = false
	add_child(_stump_visual)

	var fp_arr: Array = placement_meta.get("footprint", [2, 2])
	var fp_span: int = maxi(1, int(fp_arr[0]) if fp_arr.size() > 0 else 2)
	var trunk_radius: float = 0.34 if fp_span == 1 else (0.55 if fp_span == 2 else 0.85)

	# Physical chop detection volume (collision layer 4)
	_chop_area = Area3D.new()
	_chop_area.name = "ChopTargetArea"
	_chop_area.collision_layer = LAYER_CHOP_TARGET
	_chop_area.collision_mask = 0
	_chop_area.monitoring = false
	_chop_area.monitorable = true
	_chop_area.set_meta("tree_id", tree_id)
	var area_shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = trunk_radius + 0.28
	cyl.height = 2.60
	area_shape.shape = cyl
	area_shape.position = Vector3(0.0, 1.30, 0.0)
	_chop_area.add_child(area_shape)
	add_child(_chop_area)

	# Solid trunk obstacle collider
	_solid_body = StaticBody3D.new()
	_solid_body.collision_layer = LAYER_WORLD_SOLID
	_solid_body.collision_mask = 0
	var solid_shape := CollisionShape3D.new()
	var solid_cyl := CylinderShape3D.new()
	solid_cyl.radius = trunk_radius * 0.72
	solid_cyl.height = 2.40
	solid_shape.shape = solid_cyl
	solid_shape.position = Vector3(0.0, 1.20, 0.0)
	_solid_body.add_child(solid_shape)
	add_child(_solid_body)

	# Transient OSRS cyan/yellow action hover tag
	var disp_name: String = str(
		placement_meta.get("display_name", tree_cfg.get("display_name", "Tree"))
	)
	var req_lvl: int = int(tree_cfg.get("wc_level_req", 1))
	_hover_label = Label3D.new()
	_hover_label.text = "Chop down %s (Lv %d)" % [disp_name, req_lvl]
	_hover_label.font_size = 30
	_hover_label.pixel_size = 0.0034
	_hover_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hover_label.no_depth_test = false
	_hover_label.modulate = Color(0.0, 1.0, 1.0, 0.96)
	_hover_label.outline_modulate = Color(0.04, 0.04, 0.04, 0.98)
	_hover_label.outline_size = 8
	_hover_label.position = Vector3(0.0, 2.25, 0.0)
	_hover_label.visible = false
	add_child(_hover_label)

	# Transient diegetic trunk cut-progress bar (visible only while actively chopping)
	_progress_label = Label3D.new()
	_progress_label.font_size = 28
	_progress_label.pixel_size = 0.0030
	_progress_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_progress_label.no_depth_test = true
	_progress_label.modulate = Color(0.98, 0.86, 0.34, 0.98)
	_progress_label.outline_modulate = Color(0.05, 0.04, 0.02, 1.0)
	_progress_label.outline_size = 8
	_progress_label.position = Vector3(0.0, 1.85, 0.0)
	_progress_label.visible = false
	add_child(_progress_label)


func _process(delta: float) -> void:
	if _hover_timer > 0.0:
		_hover_timer -= delta
		if _hover_timer <= 0.0 and _hover_label != null:
			_hover_label.visible = false
	if _progress_timer > 0.0:
		_progress_timer -= delta
		if _progress_timer <= 0.0 and _progress_label != null:
			_progress_label.visible = false


func show_cut_progress(hp_ratio: float, logs_left: int, max_logs: int) -> void:
	if _progress_label == null:
		return
	var filled: int = clampi(roundi((1.0 - hp_ratio) * 8.0), 0, 8)
	var bar: String = ""
	for i in range(8):
		bar += "█" if i < filled else "░"
	if max_logs > 1:
		_progress_label.text = "[%s]  %d/%d logs" % [bar, logs_left, max_logs]
	else:
		_progress_label.text = "[%s]" % bar
	_progress_label.visible = true
	_progress_timer = 3.2


func show_hover_tag(duration: float = 0.25) -> void:
	if _hover_label != null and _intact_visual != null and _intact_visual.visible:
		_hover_label.visible = true
		_hover_timer = duration


func play_impact_shudder() -> void:
	if _intact_visual == null or not _intact_visual.visible:
		return
	var tw: Tween = create_tween()
	tw.tween_property(_intact_visual, "scale", Vector3(1.03, 0.98, 1.03), 0.045)
	tw.tween_property(_intact_visual, "scale", Vector3.ONE, 0.09)


func set_depleted(depleted: bool) -> void:
	if _intact_visual != null:
		_intact_visual.visible = not depleted
	if _stump_visual != null:
		_stump_visual.visible = depleted
	if _chop_area != null:
		_chop_area.set_deferred("monitorable", not depleted)
	if depleted and _hover_label != null:
		_hover_label.visible = false
	if depleted and _progress_label != null:
		_progress_label.visible = false


func _build_fallback_mesh(is_stump: bool) -> Node3D:
	var root := Node3D.new()
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.22
	cyl.bottom_radius = 0.30
	cyl.height = 0.50 if is_stump else 2.20
	trunk.mesh = cyl
	trunk.position.y = cyl.height * 0.5
	root.add_child(trunk)
	return root
