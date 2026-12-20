class_name MiningRockNode
extends Node3D
## Interactive OSRS Copper / Tin Mining Rock.
## Swaps between intact ore rock .glb and depleted empty rock .glb,
## exposing Area3D on LAYER_MINE_TARGET (64) for overhead pickaxe swings.

const LAYER_WORLD_SOLID: int = 1
const LAYER_MINE_TARGET: int = 64

var rock_id: String = ""
var tier: String = "copper"
var tile: Vector2i = Vector2i.ZERO

var _intact_visual: Node3D = null
var _empty_visual: Node3D = null
var _mine_area: Area3D = null
var _hover_label: Label3D = null
var _progress_label: Label3D = null
var _hover_timer: float = 0.0
var _progress_timer: float = 0.0


func setup(p_rock_id: String, p_tier: String, p_tile: Vector2i, rcfg: Dictionary) -> void:
	rock_id = p_rock_id
	tier = p_tier
	tile = p_tile
	name = "Rock_%s" % rock_id

	_intact_visual = OsrsMaterialApplier.instantiate_glb(str(rcfg.get("intact_mesh", "")))
	if _intact_visual != null:
		add_child(_intact_visual)

	_empty_visual = OsrsMaterialApplier.instantiate_glb(str(rcfg.get("empty_mesh", "")))
	if _empty_visual != null:
		_empty_visual.visible = false
		add_child(_empty_visual)

	_mine_area = Area3D.new()
	_mine_area.name = "MineTargetArea"
	_mine_area.collision_layer = LAYER_MINE_TARGET
	_mine_area.collision_mask = 0
	_mine_area.monitoring = false
	_mine_area.monitorable = true
	_mine_area.set_meta("rock_id", rock_id)
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.85
	cs.shape = sph
	cs.position = Vector3(0.0, 0.55, 0.0)
	_mine_area.add_child(cs)
	add_child(_mine_area)

	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WORLD_SOLID
	body.collision_mask = 0
	var bcs := CollisionShape3D.new()
	var bsph := SphereShape3D.new()
	bsph.radius = 0.52
	bcs.shape = bsph
	bcs.position = Vector3(0.0, 0.45, 0.0)
	body.add_child(bcs)
	add_child(body)

	_hover_label = Label3D.new()
	_hover_label.text = "Mine %s (Overhead Swing)" % str(rcfg.get("display_name", "Rocks"))
	_hover_label.font_size = 28
	_hover_label.pixel_size = 0.0030
	_hover_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hover_label.modulate = Color(0.0, 1.0, 1.0, 0.96)
	_hover_label.outline_size = 7
	_hover_label.position = Vector3(0.0, 1.45, 0.0)
	_hover_label.visible = false
	add_child(_hover_label)

	_progress_label = Label3D.new()
	_progress_label.font_size = 26
	_progress_label.pixel_size = 0.0028
	_progress_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_progress_label.no_depth_test = true
	_progress_label.modulate = Color(1.0, 0.82, 0.30, 0.98)
	_progress_label.outline_size = 7
	_progress_label.position = Vector3(0.0, 1.15, 0.0)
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


func show_hover_tag(duration: float = 0.25) -> void:
	if _hover_label != null and _intact_visual != null and _intact_visual.visible:
		_hover_label.visible = true
		_hover_timer = duration


func show_mine_progress(hp_ratio: float) -> void:
	if _progress_label == null:
		return
	var filled: int = clampi(roundi((1.0 - hp_ratio) * 8.0), 0, 8)
	var bar: String = ""
	for i in range(8):
		bar += "█" if i < filled else "░"
	_progress_label.text = "[%s]" % bar
	_progress_label.visible = true
	_progress_timer = 3.0


func play_impact_shudder() -> void:
	if _intact_visual == null or not _intact_visual.visible:
		return
	var tw: Tween = create_tween()
	tw.tween_property(_intact_visual, "scale", Vector3(1.04, 0.94, 1.04), 0.04)
	tw.tween_property(_intact_visual, "scale", Vector3.ONE, 0.08)


func set_depleted(depleted: bool) -> void:
	if _intact_visual != null:
		_intact_visual.visible = not depleted
	if _empty_visual != null:
		_empty_visual.visible = depleted
	if _mine_area != null:
		_mine_area.set_deferred("monitorable", not depleted)
	if depleted:
		if _hover_label != null:
			_hover_label.visible = false
		if _progress_label != null:
			_progress_label.visible = false
