class_name AxeTool
extends Node3D
## Unified Right-Hand Physical VR / Desktop Tool & Weapon Controller.
## Supports:
##  - Woodcutting Axes (side-to-side wide swing power)
##  - Mining Pickaxes (overhead downward drop + vertical arc power)
##  - Melee Swords / Daggers / Warhammers (Crush overhead, Slash sideways/diagonal, Stab thrust length)
##  - Fishing Net & Fishing Rod (cast & pull/yank motion)
##  - Shortbow (arrow nocking & draw-to-shoot on desktop; paired with left-hand bow in VR)

signal physical_impact_felt(width_ratio: float)

const LAYER_CHOP_TARGET: int = 4
const LAYER_MINE_TARGET: int = 64
const LAYER_COMBAT_TARGET: int = 256

var _visual_holder: Node3D
var _blade_tip_marker: Marker3D
var _blade_area: Area3D
var _nocked_arrow_visual: Node3D = null

var _prev_tip_global: Vector3 = Vector3.ZERO
var _prev_shaft_dir: Vector3 = Vector3.UP
var _tip_initialized: bool = false

var _current_tip_speed_mps: float = 0.0
var _accumulated_arc_deg: float = 0.0
var _accumulated_lateral_m: float = 0.0
var _accumulated_downward_m: float = 0.0
var _accumulated_forward_m: float = 0.0
var _peak_tip_y: float = -999.0
var _swing_cooldown_sec: float = 0.0

var _min_tip_vel: float = 1.20
var _min_arc_deg: float = 16.0
var _min_travel_m: float = 0.14
var _rebound_cooldown_sec: float = 0.28

# Desktop hold-to-charge swing / bow draw state
var _desktop_winding: bool = false
var _desktop_charge_ratio: float = 0.0
var _desktop_swing_active: bool = false
var _desktop_force_stab: bool = false
var _desktop_pending_arc_deg: float = 0.0
var _desktop_pending_lateral_m: float = 0.0
var _desktop_pending_downward_m: float = 0.0
var _desktop_pending_forward_m: float = 0.0
var _desktop_hand_ref: Node3D = null
var _desktop_rest_pos: Vector3 = Vector3.ZERO
var _desktop_rest_rot: Vector3 = Vector3.ZERO
var _desktop_rest_saved: bool = false


func _ready() -> void:
	var cfg: Dictionary = GameState.vr_config.get("readiness", {})
	_min_tip_vel = float(cfg.get("min_tip_velocity_mps", 1.20))
	_min_arc_deg = float(cfg.get("min_swing_arc_deg", 16.0))
	_min_travel_m = float(cfg.get("min_swing_travel_meters", 0.14))
	_rebound_cooldown_sec = float(cfg.get("swing_rebound_cooldown_sec", 0.28))

	# Flip held models 180 deg around Y so blades/picks/tips face OUTWARD (-Z)
	_visual_holder = Node3D.new()
	_visual_holder.name = "WeaponVisualHolder"
	_visual_holder.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	add_child(_visual_holder)

	_blade_tip_marker = Marker3D.new()
	_blade_tip_marker.name = "BladeTipMarker"
	_blade_tip_marker.position = Vector3(0.0, 0.44, -0.18)
	add_child(_blade_tip_marker)

	_blade_area = Area3D.new()
	_blade_area.name = "StrikeHitSensor"
	_blade_area.collision_layer = 0
	_blade_area.collision_mask = LAYER_CHOP_TARGET | LAYER_MINE_TARGET | LAYER_COMBAT_TARGET
	_blade_area.monitoring = true
	_blade_area.monitorable = false
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.28
	cs.shape = sph
	cs.position = Vector3(0.0, 0.42, -0.18)
	_blade_area.add_child(cs)
	_blade_area.area_entered.connect(_on_blade_area_entered)
	add_child(_blade_area)

	GameState.equipped_weapon_changed.connect(_refresh_equipped_mesh)
	_refresh_equipped_mesh(GameState.equipped_weapon_id)


func _refresh_equipped_mesh(weapon_id: String) -> void:
	for child in _visual_holder.get_children():
		child.queue_free()
	if _nocked_arrow_visual != null and is_instance_valid(_nocked_arrow_visual):
		_nocked_arrow_visual.queue_free()
		_nocked_arrow_visual = null

	var has_tool: bool = not weapon_id.is_empty() and GameState.item_db.has_item(weapon_id)
	visible = has_tool
	_blade_area.monitoring = has_tool
	_tip_initialized = false

	if not has_tool:
		return

	var cat: String = GameState.item_db.get_category(weapon_id)
	# Bow is displayed in Left Hand in VR, and in Right Hand on desktop fallback
	var mesh_path: String = GameState.item_db.get_held_mesh_path(weapon_id)
	var inst: Node3D = OsrsMaterialApplier.instantiate_glb(mesh_path)
	if inst != null:
		if cat == "bow":
			inst.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		_visual_holder.add_child(inst)


func _process(delta: float) -> void:
	if not visible:
		return

	if _desktop_winding and _desktop_hand_ref != null and not _desktop_swing_active:
		_desktop_charge_ratio = minf(1.0, _desktop_charge_ratio + delta * 1.9)
		var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
		var pref: Array = GameState.item_db.get_item(GameState.equipped_weapon_id).get("preferred_styles", [])
		var is_overhead_tool: bool = (cat == "pickaxe") or (cat == "melee" and pref.has("crush") and not _desktop_force_stab)
		var is_stab_tool: bool = _desktop_force_stab or (cat == "melee" and pref.size() == 1 and pref.has("stab"))

		var pull_rot: Vector3
		var pull_pos: Vector3
		if cat == "bow":
			# Raise bow into center aim and draw arrow back
			pull_rot = _desktop_rest_rot + Vector3(0.0, 6.0, 0.0)
			pull_pos = _desktop_rest_pos + Vector3(-0.18, 0.14, -0.06)
			_update_nocked_arrow_preview(true, _desktop_charge_ratio)
		elif is_overhead_tool:
			# High overhead windup for Mining Pickaxe & Crush Warhammer!
			pull_rot = _desktop_rest_rot + Vector3(lerpf(25.0, 82.0, _desktop_charge_ratio), 0.0, 0.0)
			pull_pos = _desktop_rest_pos + Vector3(0.0, lerpf(0.08, 0.34, _desktop_charge_ratio), 0.08)
		elif is_stab_tool:
			# Pull dagger/sword straight back horizontally for deep forward Stab!
			pull_rot = _desktop_rest_rot + Vector3(-75.0, 0.0, 0.0)
			pull_pos = _desktop_rest_pos + Vector3(-0.04, 0.02, lerpf(0.06, 0.24, _desktop_charge_ratio))
		else:
			# Wide lateral windup for Woodcutting Axe & Slash Sword
			pull_rot = _desktop_rest_rot + Vector3(
				lerpf(12.0, 48.0, _desktop_charge_ratio),
				lerpf(-8.0, -32.0, _desktop_charge_ratio),
				lerpf(-6.0, -24.0, _desktop_charge_ratio)
			)
			pull_pos = _desktop_rest_pos + Vector3(
				lerpf(0.04, 0.22, _desktop_charge_ratio),
				lerpf(0.03, 0.14, _desktop_charge_ratio),
				lerpf(0.02, 0.12, _desktop_charge_ratio)
			)

		_desktop_hand_ref.rotation_degrees = _desktop_hand_ref.rotation_degrees.lerp(pull_rot, clampf(delta * 14.0, 0.0, 1.0))
		_desktop_hand_ref.position = _desktop_hand_ref.position.lerp(pull_pos, clampf(delta * 14.0, 0.0, 1.0))


func _update_nocked_arrow_preview(show_arrow: bool, draw_ratio: float) -> void:
	if not show_arrow:
		if _nocked_arrow_visual != null and is_instance_valid(_nocked_arrow_visual):
			_nocked_arrow_visual.visible = false
		return
	if _nocked_arrow_visual == null:
		_nocked_arrow_visual = OsrsMaterialApplier.instantiate_glb(GameState.item_db.get_mesh_path("bronze_arrow"))
		if _nocked_arrow_visual != null:
			_nocked_arrow_visual.scale = Vector3.ONE * 0.72
			add_child(_nocked_arrow_visual)
	if _nocked_arrow_visual != null:
		_nocked_arrow_visual.visible = true
		_nocked_arrow_visual.position = Vector3(0.0, 0.02, lerpf(-0.10, 0.26, draw_ratio))


func _physics_process(delta: float) -> void:
	if not visible or delta <= 0.0:
		return

	if _swing_cooldown_sec > 0.0:
		_swing_cooldown_sec -= delta

	var tip_now: Vector3 = _blade_tip_marker.global_position
	var shaft_dir_now: Vector3 = global_transform.basis.y.normalized()

	if not _tip_initialized:
		_prev_tip_global = tip_now
		_prev_shaft_dir = shaft_dir_now
		_peak_tip_y = tip_now.y
		_tip_initialized = true
		return

	var move_vec: Vector3 = tip_now - _prev_tip_global
	var frame_dist: float = move_vec.length()
	_current_tip_speed_mps = frame_dist / delta
	var frame_ang_deg: float = rad_to_deg(_prev_shaft_dir.angle_to(shaft_dir_now))

	var fwd_axis: Vector3 = -global_transform.basis.z
	fwd_axis.y = 0.0
	if fwd_axis.length_squared() > 0.001:
		fwd_axis = fwd_axis.normalized()

	if _current_tip_speed_mps >= 0.50:
		_accumulated_arc_deg = minf(165.0, _accumulated_arc_deg + frame_ang_deg)
		_peak_tip_y = maxf(_peak_tip_y, tip_now.y)
		var horiz_vec := Vector3(move_vec.x, 0.0, move_vec.z)
		var fwd_comp: float = maxf(0.0, horiz_vec.dot(fwd_axis))
		var lat_comp: float = (horiz_vec - fwd_axis * fwd_comp).length()
		_accumulated_lateral_m = minf(1.50, _accumulated_lateral_m + lat_comp)
		_accumulated_forward_m = minf(1.20, _accumulated_forward_m + fwd_comp)
		if move_vec.y < 0.0:
			_accumulated_downward_m = minf(1.40, _accumulated_downward_m + (-move_vec.y))
	else:
		_accumulated_arc_deg = maxf(0.0, _accumulated_arc_deg - 160.0 * delta)
		_accumulated_lateral_m = maxf(0.0, _accumulated_lateral_m - 1.3 * delta)
		_accumulated_downward_m = maxf(0.0, _accumulated_downward_m - 1.3 * delta)
		_accumulated_forward_m = maxf(0.0, _accumulated_forward_m - 1.3 * delta)
		_peak_tip_y = tip_now.y

	_prev_tip_global = tip_now
	_prev_shaft_dir = shaft_dir_now

	if _swing_cooldown_sec <= 0.0 and _blade_area.monitoring:
		for area in _blade_area.get_overlapping_areas():
			if _handle_target_contact(area):
				break


func _on_blade_area_entered(area: Area3D) -> void:
	if _swing_cooldown_sec <= 0.0:
		_handle_target_contact(area)


func _handle_target_contact(area: Area3D) -> bool:
	if area == null:
		return false
	var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
	var arc_use: float = maxf(_accumulated_arc_deg, _desktop_pending_arc_deg)
	var lat_use: float = maxf(_accumulated_lateral_m, _desktop_pending_lateral_m)
	var down_use: float = maxf(_accumulated_downward_m, _desktop_pending_downward_m)
	var fwd_use: float = maxf(_accumulated_forward_m, _desktop_pending_forward_m)
	var total_travel: float = maxf(lat_use, maxf(down_use, fwd_use))

	if not _desktop_swing_active:
		if _current_tip_speed_mps < _min_tip_vel or (arc_use < _min_arc_deg and fwd_use < 0.16) or total_travel < _min_travel_m:
			return false

	# 1. Tree Woodcutting (side-to-side swing width)
	if area.has_meta("tree_id") and cat == "axe":
		var res: Dictionary = GameState.perform_physical_vr_chop(
			str(area.get_meta("tree_id")),
			arc_use,
			maxf(lat_use, total_travel * 0.65)
		)
		if bool(res.get("ok", false)):
			_consume_swing(float(res.get("width_ratio", 0.5)))
			return true

	# 2. Mining Rock (overhead downward vertical drop + pitch arc!)
	elif area.has_meta("rock_id") and cat == "pickaxe":
		var res_m: Dictionary = GameState.perform_physical_vr_mine(
			str(area.get_meta("rock_id")),
			arc_use,
			down_use
		)
		if bool(res_m.get("ok", false)):
			_consume_swing(float(res_m.get("overhead_ratio", 0.5)))
			return true

	# 3. Melee Combat NPC (Overhead Crush / Sideways-Diagonal Slash / Forward Stab!)
	elif area.has_meta("combat_npc") and cat in ["melee", "axe", "pickaxe"]:
		var npc: LumbridgeNpc = area.get_meta("combat_npc") as LumbridgeNpc
		if npc != null and is_instance_valid(npc) and not npc.is_dead:
			var res_c: Dictionary = GameState.perform_physical_melee_strike(
				npc.name,
				down_use,
				lat_use,
				fwd_use,
				arc_use,
				npc.global_position + Vector3(0.0, 1.1, 0.0)
			)
			npc.take_damage(int(res_c["damage"]), str(res_c["style"]))
			_consume_swing(float(res_c.get("power_ratio", 0.6)))
			return true

	return false


func _consume_swing(power_ratio: float) -> void:
	_swing_cooldown_sec = _rebound_cooldown_sec
	_accumulated_arc_deg = 0.0
	_accumulated_lateral_m = 0.0
	_accumulated_downward_m = 0.0
	_accumulated_forward_m = 0.0
	_desktop_pending_arc_deg = 0.0
	_desktop_pending_lateral_m = 0.0
	_desktop_pending_downward_m = 0.0
	_desktop_pending_forward_m = 0.0
	physical_impact_felt.emit(power_ratio)


func begin_desktop_windup(parent_hand: Node3D, force_stab: bool = false) -> void:
	if not visible or parent_hand == null or _desktop_swing_active:
		return
	_desktop_hand_ref = parent_hand
	_desktop_force_stab = force_stab
	if not _desktop_rest_saved:
		_desktop_rest_pos = parent_hand.position
		_desktop_rest_rot = parent_hand.rotation_degrees
		_desktop_rest_saved = true
	_desktop_winding = true
	_desktop_charge_ratio = 0.25


func release_desktop_swing(parent_hand: Node3D, cam: Camera3D = null) -> void:
	if not _desktop_winding:
		return
	_desktop_winding = false
	var charge: float = clampf(_desktop_charge_ratio, 0.25, 1.0)
	_desktop_charge_ratio = 0.0
	_update_nocked_arrow_preview(false, 0.0)

	var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
	if cat == "bow":
		_fire_bow_arrow(cam, charge)
		if parent_hand != null:
			parent_hand.position = _desktop_rest_pos
			parent_hand.rotation_degrees = _desktop_rest_rot
		return

	_execute_desktop_swing(parent_hand, charge)


func _fire_bow_arrow(cam: Camera3D, draw_ratio: float) -> void:
	var ammo_id: String = GameState.consume_arrow_for_bow_shot()
	if ammo_id.is_empty():
		return
	var start_pos: Vector3 = global_position + Vector3(0.0, 0.05, 0.0)
	var dir: Vector3 = -global_transform.basis.z
	if cam != null:
		start_pos = cam.global_position + (-cam.global_transform.basis.z) * 0.45 + Vector3(0.0, -0.08, 0.0)
		dir = -cam.global_transform.basis.z
	var proj := ArrowProjectile.new()
	get_tree().current_scene.add_child(proj)
	proj.setup(start_pos, dir, draw_ratio, GameState.equipped_weapon_id, ammo_id)


func trigger_desktop_physical_swing(parent_hand: Node3D, charge_ratio: float = 0.55) -> void:
	if not visible or parent_hand == null or _desktop_swing_active:
		return
	if not _desktop_rest_saved:
		_desktop_rest_pos = parent_hand.position
		_desktop_rest_rot = parent_hand.rotation_degrees
		_desktop_rest_saved = true
	_execute_desktop_swing(parent_hand, clampf(charge_ratio, 0.25, 1.0))


func _execute_desktop_swing(parent_hand: Node3D, charge: float) -> void:
	if _desktop_swing_active or parent_hand == null:
		return
	_desktop_swing_active = true
	var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
	var pref: Array = GameState.item_db.get_item(GameState.equipped_weapon_id).get("preferred_styles", [])
	var is_overhead: bool = (cat == "pickaxe") or (cat == "melee" and pref.has("crush") and not _desktop_force_stab)
	var is_stab: bool = _desktop_force_stab or (cat == "melee" and pref.size() == 1 and pref.has("stab"))

	_desktop_pending_arc_deg = lerpf(32.0, 120.0, charge)
	if is_overhead:
		_desktop_pending_downward_m = lerpf(0.28, 0.90, charge)
		_desktop_pending_lateral_m = 0.08
		_desktop_pending_forward_m = 0.08
	elif is_stab:
		_desktop_pending_forward_m = lerpf(0.22, 0.72, charge)
		_desktop_pending_lateral_m = 0.05
		_desktop_pending_downward_m = 0.05
	else:
		_desktop_pending_lateral_m = lerpf(0.30, 0.96, charge)
		_desktop_pending_downward_m = 0.14
		_desktop_pending_forward_m = 0.10

	var strike_rot: Vector3
	var strike_pos: Vector3
	if is_overhead:
		strike_rot = _desktop_rest_rot + Vector3(-84.0, 0.0, 0.0)
		strike_pos = _desktop_rest_pos + Vector3(-0.06, -0.22, -0.58)
	elif is_stab:
		strike_rot = _desktop_rest_rot + Vector3(-82.0, 0.0, 0.0)
		strike_pos = _desktop_rest_pos + Vector3(-0.08, 0.0, lerpf(-0.45, -0.78, charge))
	else:
		strike_rot = _desktop_rest_rot + Vector3(lerpf(-42.0, -72.0, charge), 26.0, 14.0)
		strike_pos = _desktop_rest_pos + Vector3(-0.22, -0.06, lerpf(-0.44, -0.60, charge))

	var tw: Tween = create_tween()
	tw.tween_property(parent_hand, "rotation_degrees", strike_rot, 0.095)
	tw.parallel().tween_property(parent_hand, "position", strike_pos, 0.095)
	tw.tween_property(parent_hand, "rotation_degrees", _desktop_rest_rot, 0.14)
	tw.parallel().tween_property(parent_hand, "position", _desktop_rest_pos, 0.14)
	tw.finished.connect(func() -> void:
		_desktop_swing_active = false
		_desktop_force_stab = false
		_desktop_pending_arc_deg = 0.0
		_desktop_pending_lateral_m = 0.0
		_desktop_pending_downward_m = 0.0
		_desktop_pending_forward_m = 0.0
	)
