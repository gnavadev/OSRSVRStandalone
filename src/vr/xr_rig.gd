class_name XrPlayerRig
extends CharacterBody3D
## Dual-Platform OpenXR 1.1 Rig + Desktop Fallback featuring:
##  - Base OSRS Player Character Model (player_base.glb) with idle/walk/run clips + V 3rd-person toggle
##  - Unified Right-Hand Tool/Weapon Controller (Axe, Pickaxe, Sword, Dagger, Warhammer, Rod, Net, Bow)
##  - Offhand Wooden Shield with Active Raise-to-Block (VR lift left hand / Desktop Shift)
##  - VR Two-Handed Bow + Back-Quiver Arrow Nocking & VR Two-Trigger Net / One-Trigger Rod Fishing
##  - Unified OSRS Wrist Menu (Bag 28, Equip, Skills, Orbs)

const LAYER_CHOP_TARGET: int = 4
const LAYER_INTERACTABLE: int = 8
const LAYER_SATCHEL_UI: int = 16
const LAYER_BRACER_UI: int = 32
const LAYER_MINE_TARGET: int = 64
const LAYER_FISH_SPOT: int = 128

const AVATAR_RAW_EYE_HEIGHT: float = 1.425
const AVATAR_SHOULDER_Y: float = 1.19
const AVATAR_SHOULDER_X: float = 0.175

var xr_active: bool = false
var _xr_interface: XRInterface = null

var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var desktop_camera: Camera3D
var left_controller: XRController3D
var right_controller: XRController3D
var right_poke_tip: Marker3D

var axe_tool: AxeTool
var wrist_bracer: WristBracer
var satchel: DiegeticSatchel

# OSRS Base Player Avatar + 2-Bone VR Arm IK
var _player_avatar: Node3D = null
var _avatar_anim: AnimationPlayer = null
var _avatar_head_parts: Array[Node3D] = []
var _left_arm_ik: AvatarArmIK = null
var _right_arm_ik: AvatarArmIK = null
var _avatar_scale: float = 1.123
var _third_person_desktop: bool = false

# Offhand Shield & VR Two-Handed Bow / Fishing Motion State
var _shield_holder: Node3D
var _vr_bow_arrow_drawn: bool = false
var _vr_bow_arrow_nocked: bool = false
var _vr_net_primed: bool = false
var _vr_rod_primed: bool = false
var _prev_right_pos: Vector3 = Vector3.ZERO
var _prev_left_pos: Vector3 = Vector3.ZERO

var _true_tile_indicator: Node3D
var _teleport_reticle: Node3D
var _teleport_aiming: bool = false
var _teleport_target_pos: Vector3 = Vector3.ZERO
var _teleport_valid: bool = false

var _current_plane: int = 0
var _snap_turn_latch: bool = false
var _right_trig_latched: bool = false

var _desktop_yaw_rad: float = 0.0
var _desktop_pitch_rad: float = 0.0
var _desktop_rmb_look: bool = false
var _desktop_fps_lock: bool = false
var _hovering_interactable: bool = false
var _desktop_helper_canvas: CanvasLayer = null
var _desktop_status_lbl: Label = null
var _desktop_reticle: Control = null


func _ready() -> void:
	_build_rig_hierarchy()
	_build_osrs_player_avatar()
	_init_openxr_or_fallback()
	_place_at_spawn()
	_connect_sim_signals()


func get_active_camera() -> Camera3D:
	return xr_camera if xr_active else desktop_camera


func _build_rig_hierarchy() -> void:
	collision_layer = 2
	collision_mask = 1

	var body_shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.30
	cap.height = 1.68
	body_shape.shape = cap
	body_shape.position = Vector3(0.0, 0.84, 0.0)
	add_child(body_shape)

	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	add_child(xr_origin)

	xr_camera = XRCamera3D.new()
	xr_camera.name = "XRCamera3D"
	xr_camera.near = 0.05
	xr_camera.far = 220.0
	xr_camera.current = false
	xr_origin.add_child(xr_camera)

	desktop_camera = Camera3D.new()
	desktop_camera.name = "DesktopFallbackCamera3D"
	desktop_camera.fov = 72.0
	desktop_camera.near = 0.05
	desktop_camera.far = 220.0
	desktop_camera.current = false
	xr_origin.add_child(desktop_camera)

	left_controller = XRController3D.new()
	left_controller.name = "LeftController"
	left_controller.tracker = &"left_hand"
	left_controller.pose = &"grip"
	left_controller.button_pressed.connect(_on_left_vr_button_pressed)
	xr_origin.add_child(left_controller)

	right_controller = XRController3D.new()
	right_controller.name = "RightController"
	right_controller.tracker = &"right_hand"
	right_controller.pose = &"grip"
	right_controller.button_pressed.connect(_on_right_vr_button_pressed)
	xr_origin.add_child(right_controller)

	_shield_holder = Node3D.new()
	_shield_holder.name = "OffhandShieldHolder"
	_shield_holder.position = Vector3(0.0, 0.04, -0.08)
	left_controller.add_child(_shield_holder)

	right_poke_tip = Marker3D.new()
	right_poke_tip.name = "IndexPokeTip"
	right_poke_tip.position = Vector3(0.0, 0.0, -0.09)
	right_controller.add_child(right_poke_tip)

	wrist_bracer = WristBracer.new()
	wrist_bracer.name = "FlipWristRuneBracer"
	wrist_bracer.position = Vector3(0.062, 0.048, 0.072)
	wrist_bracer.rotation_degrees = Vector3(-16.0, 78.0, 0.0)
	wrist_bracer.eye_height_calibrate_requested.connect(calibrate_eye_height_to_160m)
	left_controller.add_child(wrist_bracer)

	axe_tool = AxeTool.new()
	axe_tool.name = "ActiveAxeTool"
	axe_tool.physical_impact_felt.connect(_on_axe_physical_impact)
	right_controller.add_child(axe_tool)

	satchel = DiegeticSatchel.new()
	satchel.name = "DiegeticSatchel"
	add_child(satchel)

	_true_tile_indicator = _build_tile_outline_mesh(Color(0.24, 0.88, 0.96, 0.65))
	_true_tile_indicator.top_level = true
	_true_tile_indicator.visible = false
	add_child(_true_tile_indicator)

	_teleport_reticle = _build_tile_outline_mesh(Color(0.32, 0.98, 0.48, 0.85))
	_teleport_reticle.top_level = true
	_teleport_reticle.visible = false
	add_child(_teleport_reticle)


func _build_osrs_player_avatar() -> void:
	_player_avatar = OsrsMaterialApplier.instantiate_glb("res://private_assets/osrs/player/player_base.glb")
	if _player_avatar == null:
		return
	_player_avatar.name = "OsrsBasePlayerAvatar"
	_avatar_scale = SimConstants.DEFAULT_EYE_HEIGHT_METERS / AVATAR_RAW_EYE_HEIGHT
	_player_avatar.scale = Vector3.ONE * _avatar_scale
	# OSRS models face +Z in osrsx world space; rotate 180 deg to face -Z forward with player
	_player_avatar.rotation_degrees.y = 180.0
	add_child(_player_avatar)

	_avatar_anim = _player_avatar.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _avatar_anim != null:
		for cname in ["idle", "walk", "run"]:
			if _avatar_anim.has_animation(cname):
				var a: Animation = _avatar_anim.get_animation(cname)
				if a != null:
					a.loop_mode = Animation.LOOP_LINEAR
		if _avatar_anim.has_animation("idle"):
			_avatar_anim.play("idle")

	# Index head/hair parts (body_0 hair, body_1 jaw) and hide static baked arms/hands (body_3, body_4)
	# so our live 2-bone IK arms connect the avatar's shoulders directly to the human's tracked wrists!
	_avatar_head_parts.clear()
	_collect_avatar_parts(_player_avatar)
	_apply_first_person_head_visibility()

	_left_arm_ik = AvatarArmIK.new()
	_left_arm_ik.setup(true)
	add_child(_left_arm_ik)

	_right_arm_ik = AvatarArmIK.new()
	_right_arm_ik.setup(false)
	add_child(_right_arm_ik)


func _collect_avatar_parts(node: Node) -> void:
	if node is Node3D:
		if node.name == "body_0" or node.name == "body_1":
			_avatar_head_parts.append(node as Node3D)
		elif node.name == "body_3" or node.name == "body_4":
			(node as Node3D).visible = false
	for ch in node.get_children():
		_collect_avatar_parts(ch)


func _sync_avatar_to_human_pose() -> void:
	if _player_avatar == null:
		return

	var human_eye_y: float = SimConstants.DEFAULT_EYE_HEIGHT_METERS
	if xr_active and xr_camera != null:
		human_eye_y = clampf(xr_camera.global_position.y - global_position.y, 0.95, 2.20)

	_avatar_scale = human_eye_y / AVATAR_RAW_EYE_HEIGHT
	_player_avatar.scale = Vector3.ONE * _avatar_scale

	if xr_active and xr_camera != null:
		var head_fwd: Vector3 = -xr_camera.global_transform.basis.z
		head_fwd.y = 0.0
		if head_fwd.length_squared() < 0.0001:
			head_fwd = -global_transform.basis.z
			head_fwd.y = 0.0
		head_fwd = head_fwd.normalized()

		# Follow the human's room-scale horizontal position, offset slightly behind the eyes
		var neck_offset: Vector3 = -head_fwd * (0.055 * _avatar_scale)
		_player_avatar.global_position = Vector3(
			xr_camera.global_position.x + neck_offset.x,
			global_position.y,
			xr_camera.global_position.z + neck_offset.z
		)
		# OSRS player_base.glb faces +Z locally, so atan2(fwd.x, fwd.z) aligns it with head_fwd
		_player_avatar.global_rotation = Vector3(0.0, atan2(head_fwd.x, head_fwd.z), 0.0)
	else:
		# Desktop mode: feet planted on rig ground, slight rearward neck offset in 1st-person
		var back_z: float = 0.0 if _third_person_desktop else (0.055 * _avatar_scale)
		_player_avatar.position = Vector3(0.0, 0.0, back_z)
		_player_avatar.rotation = Vector3(0.0, PI, 0.0)

	# Drive 2-bone IK arms from the avatar's scaled shoulders straight to the tracked human wrists
	var left_shoulder_w: Vector3 = _player_avatar.to_global(Vector3(AVATAR_SHOULDER_X, AVATAR_SHOULDER_Y, 0.0))
	var right_shoulder_w: Vector3 = _player_avatar.to_global(Vector3(-AVATAR_SHOULDER_X, AVATAR_SHOULDER_Y, 0.0))
	var left_pole_w: Vector3 = _player_avatar.to_global(Vector3(0.55, 0.72, -0.35))
	var right_pole_w: Vector3 = _player_avatar.to_global(Vector3(-0.55, 0.72, -0.35))

	if _left_arm_ik != null:
		_left_arm_ik.update_arm(left_shoulder_w, left_controller.global_transform, left_pole_w, _avatar_scale)
	if _right_arm_ik != null:
		_right_arm_ik.update_arm(right_shoulder_w, right_controller.global_transform, right_pole_w, _avatar_scale)


func _apply_first_person_head_visibility() -> void:
	var show_head: bool = _third_person_desktop and not xr_active
	for hp in _avatar_head_parts:
		if is_instance_valid(hp):
			hp.visible = show_head


func _make_hand_glove_mesh(col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.065, 0.050, 0.105)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.88
	mi.material_override = mat
	return mi


func _build_tile_outline_mesh(col: Color) -> Node3D:
	var holder := Node3D.new()
	var s: float = SimConstants.TILE_SIZE_METERS
	var thickness: float = 0.042
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col

	for bar_cfg in [
		{"pos": Vector3(0.0, 0.03, -s * 0.5), "sz": Vector3(s, 0.015, thickness)},
		{"pos": Vector3(0.0, 0.03, s * 0.5), "sz": Vector3(s, 0.015, thickness)},
		{"pos": Vector3(-s * 0.5, 0.03, 0.0), "sz": Vector3(thickness, 0.015, s)},
		{"pos": Vector3(s * 0.5, 0.03, 0.0), "sz": Vector3(thickness, 0.015, s)},
	]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = bar_cfg["sz"]
		mi.mesh = bm
		mi.position = bar_cfg["pos"]
		mi.material_override = mat
		holder.add_child(mi)
	return holder


func _init_openxr_or_fallback() -> void:
	var is_headless: bool = DisplayServer.get_name() == "headless"
	if not is_headless:
		_xr_interface = XRServer.find_interface("OpenXR")
		if _xr_interface != null and _xr_interface.is_initialized():
			xr_active = true
		elif _xr_interface != null:
			xr_active = _xr_interface.initialize()

	if xr_active and _xr_interface != null:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		get_viewport().vrs_mode = Viewport.VRS_XR
		desktop_camera.current = false
		xr_camera.current = true
		var refresh: float = 0.0
		if _xr_interface.has_method("get_display_refresh_rate"):
			refresh = float(_xr_interface.call("get_display_refresh_rate"))
		if refresh >= 60.0:
			Engine.physics_ticks_per_second = roundi(refresh)
		wrist_bracer.configure_xr_composition_mode(true)
		print("[XrPlayerRig] OpenXR 1.1 active (physics %d Hz)." % Engine.physics_ticks_per_second)
	else:
		xr_active = false
		get_viewport().use_xr = false
		get_viewport().vrs_mode = Viewport.VRS_DISABLED
		xr_camera.current = false
		_setup_flatscreen_fallback_poses()
		_build_desktop_only_keybind_pill()
		wrist_bracer.configure_xr_composition_mode(false)
		print("[XrPlayerRig] OpenXR unavailable -> Graceful Flatscreen Desktop Fallback active.")


func _setup_flatscreen_fallback_poses() -> void:
	xr_origin.position.y = GameState.eye_height_offset_y
	desktop_camera.position = Vector3(0.0, SimConstants.DEFAULT_EYE_HEIGHT_METERS, 0.0)
	desktop_camera.make_current()

	right_controller.position = Vector3(0.36, 1.18, -0.52)
	right_controller.rotation_degrees = Vector3(12.0, 8.0, 5.0)

	left_controller.position = Vector3(-0.32, 1.08, -0.40)
	left_controller.rotation_degrees = Vector3.ZERO

	if GameState.equipped_weapon_id.is_empty():
		call_deferred("_quick_draw_or_holster_axe")


func _build_desktop_only_keybind_pill() -> void:
	_desktop_helper_canvas = CanvasLayer.new()
	_desktop_helper_canvas.name = "DesktopDebugPill"
	add_child(_desktop_helper_canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(12, 10)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.15, 0.11, 0.86)
	style.border_color = Color(0.46, 0.39, 0.25, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	_desktop_helper_canvas.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	panel.add_child(hbox)

	var wc_tex: Texture2D = OsrsUiAssets.get_skill_icon("Woodcutting")
	if wc_tex != null:
		var icon_rect := TextureRect.new()
		icon_rect.texture = wc_tex
		icon_rect.custom_minimum_size = Vector2(22, 22)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		hbox.add_child(icon_rect)

	_desktop_status_lbl = Label.new()
	_desktop_status_lbl.add_theme_font_size_override("font_size", 13)
	_desktop_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.45))
	_desktop_status_lbl.add_theme_color_override("font_shadow_color", Color.BLACK)
	_desktop_status_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_desktop_status_lbl.add_theme_constant_override("shadow_offset_y", 1)
	hbox.add_child(_desktop_status_lbl)

	var reticle_rect := ColorRect.new()
	reticle_rect.color = Color(1.0, 0.96, 0.72, 0.75)
	reticle_rect.size = Vector2(4, 4)
	reticle_rect.set_anchors_preset(Control.PRESET_CENTER)
	reticle_rect.position = Vector2(-2, -2)
	reticle_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle_rect.visible = false
	_desktop_helper_canvas.add_child(reticle_rect)
	_desktop_reticle = reticle_rect


func _update_desktop_pill() -> void:
	if _desktop_status_lbl == null:
		return
	var held: String = (
		"Unarmed"
		if GameState.equipped_weapon_id.is_empty()
		else GameState.item_db.get_display_name(GameState.equipped_weapon_id)
	)
	var sh_txt: String = ""
	if not GameState.equipped_shield_id.is_empty():
		sh_txt = " + %s%s" % [
			GameState.item_db.get_display_name(GameState.equipped_shield_id),
			" [BLOCKING]" if GameState.is_shield_raised else "",
		]
	_desktop_status_lbl.text = (
		"HP %d/%d | Held: %s%s | Bag %d/28 | RUN %d%%\n"
		% [
			GameState.hitpoints_current,
			GameState.skills.get_level("Hitpoints"),
			held,
			sh_txt,
			GameState.inventory.get_used_slot_count(),
			GameState.run_energy.get_display_percent(),
		]
		+ "[WASD] Move [RMB-Drag/M] Look [Hold LMB] Swing/Mine/Cast/Bow [X] Stab [Shift] Raise Shield [C] Wrist Menu (Bag/Equip/Skills) [V] 3rd-Person [1-9] Quick Equip"
	)


func _place_at_spawn() -> void:
	var tile: Vector2i = GameState.player_logical_tile
	var plane: int = GameState.player_plane
	_current_plane = plane
	var c: Vector3 = SimConstants.tile_to_world_center(tile, 0.0)
	var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, plane)
	global_position = Vector3(c.x, float(elev["y"]), c.z)

	_desktop_yaw_rad = deg_to_rad(GameState.tile_grid.spawn_yaw_deg)
	if not xr_active:
		rotation.y = _desktop_yaw_rad
	else:
		xr_origin.rotation.y = _desktop_yaw_rad
		xr_origin.position.y = GameState.eye_height_offset_y

	GameState.report_player_world_position(global_position, _current_plane)


func _connect_sim_signals() -> void:
	GameState.equipped_shield_changed.connect(_refresh_offhand_shield)
	GameState.player_respawned.connect(_place_at_spawn)
	GameState.woodcutting.log_chopped.connect(func(_t: String, _l: String, _x: float) -> void: _fire_impact_haptic(0.8))
	GameState.mining.ore_mined.connect(func(_r: String, _o: String, _x: float) -> void: _fire_impact_haptic(0.85))
	GameState.combat.player_blocked_attack.connect(func(_a: String) -> void: _fire_left_haptic(0.9, 0.08))
	_refresh_offhand_shield(GameState.equipped_shield_id)


func _refresh_offhand_shield(shield_id: String) -> void:
	for ch in _shield_holder.get_children():
		ch.queue_free()
	if shield_id.is_empty():
		return
	var mesh_path: String = GameState.item_db.get_held_mesh_path(shield_id)
	var inst: Node3D = OsrsMaterialApplier.instantiate_glb(mesh_path)
	if inst != null:
		_shield_holder.add_child(inst)


func calibrate_eye_height_to_160m() -> void:
	var target_eye: float = float(
		GameState.vr_config.get("scale", {}).get("default_eye_height_meters", 1.60)
	)
	var current_cam_local_y: float = get_active_camera().position.y
	if current_cam_local_y > 0.25:
		GameState.eye_height_offset_y = clampf(target_eye - current_cam_local_y, -0.85, 0.85)
		xr_origin.position.y = GameState.eye_height_offset_y


func _on_axe_physical_impact(width_ratio: float = 0.6) -> void:
	_fire_impact_haptic(width_ratio)


func _fire_impact_haptic(width_ratio: float = 0.7) -> void:
	if not xr_active:
		return
	var amp: float = clampf(lerpf(0.35, 0.98, width_ratio), 0.25, 1.0)
	var dur_s: float = lerpf(0.045, 0.095, width_ratio)
	right_controller.trigger_haptic_pulse("haptic_pulse", 160.0, amp, dur_s, 0.0)


func _fire_left_haptic(amp: float, dur_s: float) -> void:
	if xr_active:
		left_controller.trigger_haptic_pulse("haptic_pulse", 160.0, amp, dur_s, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if xr_active:
		return

	var cam: Camera3D = get_active_camera()

	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event as InputEventKey
		match k.keycode:
			KEY_F1:
				if _desktop_helper_canvas != null:
					_desktop_helper_canvas.visible = not _desktop_helper_canvas.visible
			KEY_V:
				_toggle_third_person_camera()
			KEY_TAB, KEY_I:
				satchel.toggle_satchel(cam)
			KEY_C:
				_toggle_desktop_wrist_bracer()
			KEY_R:
				GameState.run_energy.toggle_run()
			KEY_X:
				axe_tool.begin_desktop_windup(right_controller, true)
				axe_tool.release_desktop_swing(right_controller, cam)
			KEY_Q:
				_apply_yaw_turn(deg_to_rad(GameState.snap_turn_degrees))
			KEY_E:
				_apply_yaw_turn(deg_to_rad(-GameState.snap_turn_degrees))
			KEY_SPACE:
				_handle_desktop_space_action()
			KEY_M:
				_desktop_fps_lock = not _desktop_fps_lock
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _desktop_fps_lock else Input.MOUSE_MODE_VISIBLE
				if _desktop_reticle != null:
					_desktop_reticle.visible = _desktop_fps_lock
			KEY_ESCAPE:
				_desktop_fps_lock = false
				_desktop_rmb_look = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				if _desktop_reticle != null:
					_desktop_reticle.visible = false
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
				_quick_equip_by_number(k.keycode - KEY_1)

	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and satchel.is_open and satchel._hovered_slot >= 0:
				satchel.drop_slot_to_world(
					satchel._hovered_slot,
					global_position + (-cam.global_transform.basis.z) * 0.85
				)
			else:
				_desktop_rmb_look = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var click_pt: Vector2 = (
					get_viewport().get_visible_rect().size * 0.5
					if _desktop_fps_lock
					else mb.position
				)
				if not _handle_desktop_ray_click(click_pt):
					var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
					if cat == "fishing_net" or cat == "fishing_rod":
						_handle_desktop_fishing_press()
					else:
						if GameState.equipped_weapon_id.is_empty():
							_quick_draw_or_holster_axe()
						axe_tool.begin_desktop_windup(right_controller, false)
			else:
				var cat_rel: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
				if cat_rel == "fishing_net" or cat_rel == "fishing_rod":
					_handle_desktop_fishing_release()
				else:
					axe_tool.release_desktop_swing(right_controller, cam)

	elif event is InputEventMouseMotion:
		if _desktop_rmb_look or _desktop_fps_lock:
			var mm: InputEventMouseMotion = event as InputEventMouseMotion
			_apply_yaw_turn(-mm.relative.x * 0.0032)
			_desktop_pitch_rad = clampf(_desktop_pitch_rad - mm.relative.y * 0.0028, -1.25, 1.25)
			desktop_camera.rotation.x = _desktop_pitch_rad


func _quick_equip_by_number(idx: int) -> void:
	var order: Array[String] = [
		"bronze_axe",
		"bronze_pickaxe",
		"fishing_rod",
		"small_fishing_net",
		"bronze_sword",
		"bronze_dagger",
		"bronze_warhammer",
		"wooden_shield",
		"shortbow",
	]
	if idx < 0 or idx >= order.size():
		return
	var target_id: String = order[idx]
	var slot: int = GameState.inventory.find_item_slot(target_id, false)
	if slot >= 0:
		GameState.equip_from_inventory_slot(slot)


func _toggle_third_person_camera() -> void:
	_third_person_desktop = not _third_person_desktop
	if _third_person_desktop:
		desktop_camera.position = Vector3(0.0, 2.35, 3.0)
		desktop_camera.rotation_degrees.x = -16.0
	else:
		desktop_camera.position = Vector3(0.0, SimConstants.DEFAULT_EYE_HEIGHT_METERS, 0.0)
		desktop_camera.rotation.x = _desktop_pitch_rad
	_apply_first_person_head_visibility()


func _handle_desktop_space_action() -> void:
	var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
	if (cat == "fishing_net" or cat == "fishing_rod") and GameState.fishing.state != FishingSystem.State.IDLE:
		GameState.fishing.attempt_haul(GameState.equipped_weapon_id)
		return
	if GameState.equipped_weapon_id.is_empty():
		_quick_draw_or_holster_axe()
	axe_tool.trigger_desktop_physical_swing(right_controller, 0.65)


func _handle_desktop_fishing_press() -> void:
	if GameState.fishing.state == FishingSystem.State.BITE_READY:
		GameState.fishing.attempt_haul(GameState.equipped_weapon_id)
		return
	# Wind up cast
	axe_tool.begin_desktop_windup(right_controller, false)


func _handle_desktop_fishing_release() -> void:
	axe_tool._desktop_winding = false
	axe_tool._desktop_charge_ratio = 0.0
	if GameState.fishing.state != FishingSystem.State.IDLE:
		return
	var spot_info: Dictionary = _find_nearest_fishing_spot(7.5)
	if spot_info.is_empty():
		GameState.status_notification.emit("Walk closer to a River Lum Fishing Spot to cast!", true)
		return
	GameState.fishing.start_cast(str(spot_info["id"]), GameState.equipped_weapon_id, spot_info["pos"])


func _find_nearest_fishing_spot(max_dist: float) -> Dictionary:
	var world: LumbridgeWorld = get_parent().get_node_or_null("LumbridgeWorld") as LumbridgeWorld
	if world == null:
		return {}
	var best_id: String = ""
	var best_pos: Vector3 = Vector3.ZERO
	var best_d: float = max_dist
	for sid in world._fishing_spots.keys():
		var fn: FishingSpotNode = world._fishing_spots[sid]
		if fn != null:
			var d: float = global_position.distance_to(fn.global_position)
			if d < best_d:
				best_d = d
				best_id = str(sid)
				best_pos = fn.global_position
	if best_id.is_empty():
		return {}
	return {"id": best_id, "pos": best_pos}


func _toggle_desktop_wrist_bracer() -> void:
	wrist_bracer.forced_desktop_visible = not wrist_bracer.forced_desktop_visible
	if wrist_bracer.forced_desktop_visible:
		left_controller.position = Vector3(-0.06, 1.50, -0.36)
		left_controller.rotation_degrees = Vector3(4.0, -90.0, 0.0)
	else:
		left_controller.position = Vector3(-0.32, 1.08, -0.40)
		left_controller.rotation_degrees = Vector3.ZERO


func _quick_draw_or_holster_axe() -> void:
	if not GameState.equipped_weapon_id.is_empty():
		GameState.unequip_weapon_to_inventory()
		return
	var best_axe: String = GameState.inventory.find_best_axe_id(GameState.skills.get_level("Woodcutting"))
	if not best_axe.is_empty():
		var slot: int = GameState.inventory.find_item_slot(best_axe, false)
		if slot >= 0:
			GameState.equip_from_inventory_slot(slot)


func _handle_desktop_ray_click(screen_pos: Vector2) -> bool:
	var cam: Camera3D = get_active_camera()
	var origin: Vector3 = cam.project_ray_origin(screen_pos)
	var dir: Vector3 = cam.project_ray_normal(screen_pos)
	var hit: Dictionary = _raycast_areas(
		origin,
		origin + dir * 4.2,
		LAYER_BRACER_UI | LAYER_SATCHEL_UI | LAYER_INTERACTABLE
	)
	if hit.is_empty():
		return false
	var collider: Area3D = hit["collider"] as Area3D
	var hit_pos: Vector3 = hit["position"]
	return _dispatch_area_interaction(collider, hit_pos)


func _dispatch_area_interaction(area: Area3D, hit_pos: Vector3) -> bool:
	if area == null:
		return false
	if area.has_meta("interact_type"):
		var itype: String = str(area.get_meta("interact_type"))
		if itype == "wrist_bracer":
			return wrist_bracer.click_at_world_point(hit_pos)
		elif itype == "ground_item":
			return GameState.pickup_ground_item(int(area.get_meta("ground_uid")))
		elif itype == "axe_pedestal":
			return GameState.equip_world_display_axe(str(area.get_meta("axe_id")))
		elif itype == "castle_stairs":
			_climb_castle_staircase(area.get_meta("stair_tile") as Vector2i)
			return true
	if area.has_meta("satchel_action"):
		var sact: String = str(area.get_meta("satchel_action"))
		if sact == "holster":
			return GameState.unequip_weapon_to_inventory()
		elif sact == "slot":
			satchel.activate_slot_primary(int(area.get_meta("slot_index")))
			return true
	return false


func _climb_castle_staircase(stile: Vector2i) -> void:
	_current_plane = (_current_plane + 1) % 3
	var land_tile := Vector2i(stile.x + 2, stile.y)
	var c: Vector3 = SimConstants.tile_to_world_center(land_tile, 0.0)
	var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, _current_plane)
	global_position = Vector3(c.x, float(elev["y"]), c.z)
	GameState.report_player_world_position(global_position, _current_plane)
	GameState.status_notification.emit("Climbed Lumbridge Castle stairs to Floor %d." % _current_plane, false)


func _physics_process(delta: float) -> void:
	var cam: Camera3D = get_active_camera()
	if xr_active:
		_process_vr_inputs(delta)
	else:
		_process_desktop_hover()
		_process_desktop_shield_raise(delta)
		_update_desktop_pill()

	_process_smooth_locomotion(delta)
	_sync_avatar_to_human_pose()

	if satchel.is_open:
		satchel.align_to_torso(cam, false)

	wrist_bracer.update_wrist_visibility(cam, right_poke_tip.global_position, xr_active)
	if _shield_holder != null:
		_shield_holder.visible = not wrist_bracer.is_active
	_update_true_tile_visual()


func _process_desktop_shield_raise(delta: float) -> void:
	var want_block: bool = (not GameState.equipped_shield_id.is_empty()) and Input.is_key_pressed(KEY_SHIFT)
	GameState.is_shield_raised = want_block
	if not wrist_bracer.forced_desktop_visible:
		var target_pos: Vector3 = Vector3(-0.18, 1.44, -0.44) if want_block else Vector3(-0.32, 1.08, -0.40)
		left_controller.position = left_controller.position.lerp(target_pos, clampf(delta * 14.0, 0.0, 1.0))


func _process_vr_inputs(delta: float) -> void:
	var cam: Camera3D = get_active_camera()
	var turn_vec: Vector2 = right_controller.get_vector2("turn_axis")
	if GameState.smooth_turn_enabled:
		if absf(turn_vec.x) > 0.18:
			_apply_yaw_turn(-turn_vec.x * 1.85 * delta)
	else:
		if absf(turn_vec.x) > 0.65 and not _snap_turn_latch:
			_snap_turn_latch = true
			var sign_dir: float = -1.0 if turn_vec.x > 0.0 else 1.0
			_apply_yaw_turn(sign_dir * deg_to_rad(GameState.snap_turn_degrees))
		elif absf(turn_vec.x) < 0.30:
			_snap_turn_latch = false

	# Active VR Shield Raise Detection (raise left hand above chest to block!)
	if not GameState.equipped_shield_id.is_empty():
		var chest_y: float = xr_camera.position.y - 0.44
		GameState.is_shield_raised = (left_controller.position.y >= chest_y)
	else:
		GameState.is_shield_raised = false

	# VR Fishing Net (both triggers cast, 1 or 2 triggers pull) & Rod (right trigger cast & yank up)
	var l_trig: float = left_controller.get_float("primary_interact")
	var r_trig: float = right_controller.get_float("primary_interact")
	var r_vel: Vector3 = (right_controller.global_position - _prev_right_pos) / maxf(0.001, delta)
	var l_vel: Vector3 = (left_controller.global_position - _prev_left_pos) / maxf(0.001, delta)
	var cam_fwd: Vector3 = -cam.global_transform.basis.z
	cam_fwd.y = 0.0
	cam_fwd = cam_fwd.normalized() if cam_fwd.length_squared() > 0.001 else Vector3.FORWARD

	var cat: String = GameState.item_db.get_category(GameState.equipped_weapon_id)
	if cat == "fishing_net":
		if GameState.fishing.state == FishingSystem.State.IDLE:
			if l_trig > 0.6 and r_trig > 0.6:
				_vr_net_primed = true
			elif _vr_net_primed and l_trig < 0.35 and r_trig < 0.35:
				_vr_net_primed = false
				if r_vel.dot(cam_fwd) > 0.7 or l_vel.dot(cam_fwd) > 0.7:
					var sp: Dictionary = _find_nearest_fishing_spot(7.5)
					if not sp.is_empty():
						GameState.fishing.start_cast(str(sp["id"]), "small_fishing_net", sp["pos"])
		elif GameState.fishing.state == FishingSystem.State.BITE_READY:
			if (l_trig > 0.6 or r_trig > 0.6) and (r_vel.dot(-cam_fwd) > 0.85 or l_vel.dot(-cam_fwd) > 0.85):
				GameState.fishing.attempt_haul("small_fishing_net")

	elif cat == "fishing_rod":
		if GameState.fishing.state == FishingSystem.State.IDLE:
			if r_trig > 0.6:
				_vr_rod_primed = true
			elif _vr_rod_primed and r_trig < 0.35:
				_vr_rod_primed = false
				if r_vel.dot(cam_fwd) > 0.75:
					var sp: Dictionary = _find_nearest_fishing_spot(7.5)
					if not sp.is_empty():
						GameState.fishing.start_cast(str(sp["id"]), "fishing_rod", sp["pos"])
		elif GameState.fishing.state == FishingSystem.State.BITE_READY:
			if r_trig > 0.6 and r_vel.y > 0.85:
				GameState.fishing.attempt_haul("fishing_rod")

	elif cat == "bow":
		# VR Two-Handed Bow: reach right hand over right shoulder + hold right trigger to draw arrow,
		# touch bow nock point to attach & pull string back, release right trigger to loose!
		var back_quiver: Vector3 = cam.global_position + cam.global_transform.basis.x * 0.22 + Vector3(0.0, -0.10, 0.14)
		if r_trig > 0.6:
			if not _vr_bow_arrow_drawn and right_controller.global_position.distance_to(back_quiver) <= 0.36:
				_vr_bow_arrow_drawn = true
				_fire_impact_haptic(0.35)
			if _vr_bow_arrow_drawn and not _vr_bow_arrow_nocked:
				if right_controller.global_position.distance_to(left_controller.global_position) <= 0.28:
					_vr_bow_arrow_nocked = true
					_fire_left_haptic(0.4, 0.04)
		elif _vr_bow_arrow_nocked and r_trig < 0.35:
			var draw_dist: float = left_controller.global_position.distance_to(right_controller.global_position)
			var draw_ratio: float = clampf((draw_dist - 0.12) / 0.52, 0.2, 1.0)
			var shoot_dir: Vector3 = (left_controller.global_position - right_controller.global_position).normalized()
			var ammo: String = GameState.consume_arrow_for_bow_shot()
			if not ammo.is_empty():
				var proj := ArrowProjectile.new()
				get_tree().current_scene.add_child(proj)
				proj.setup(left_controller.global_position, shoot_dir, draw_ratio, GameState.equipped_weapon_id, ammo)
			_vr_bow_arrow_drawn = false
			_vr_bow_arrow_nocked = false
		elif r_trig < 0.35:
			_vr_bow_arrow_drawn = false
			_vr_bow_arrow_nocked = false

	_prev_right_pos = right_controller.global_position
	_prev_left_pos = left_controller.global_position

	# Laser interact on Right Trigger when not holding bow/fishing
	if cat not in ["bow", "fishing_net", "fishing_rod"]:
		if r_trig > 0.65 and not _right_trig_latched:
			_right_trig_latched = true
			var ro: Vector3 = right_controller.global_position
			var rd: Vector3 = -right_controller.global_transform.basis.z
			var hit: Dictionary = _raycast_areas(
				ro, ro + rd * 3.5, LAYER_BRACER_UI | LAYER_SATCHEL_UI | LAYER_INTERACTABLE
			)
			if not hit.is_empty():
				_dispatch_area_interaction(hit["collider"] as Area3D, hit["position"])
		elif r_trig < 0.30:
			_right_trig_latched = false


func _on_left_vr_button_pressed(action_name: String) -> void:
	match action_name:
		"toggle_run":
			GameState.run_energy.toggle_run()
		"quick_satchel":
			satchel.toggle_satchel(get_active_camera())


func _on_right_vr_button_pressed(action_name: String) -> void:
	match action_name:
		"combat_style_cycle":
			GameState.cycle_combat_style()
		"weapon_special":
			GameState.trigger_weapon_special()


func _process_smooth_locomotion(delta: float) -> void:
	var cam: Camera3D = get_active_camera()
	var input_2d := Vector2.ZERO
	if xr_active:
		input_2d = left_controller.get_vector2("move_axis")
	else:
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			input_2d.x += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			input_2d.x -= 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			input_2d.y += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			input_2d.y -= 1.0
		if input_2d.length() > 1.0:
			input_2d = input_2d.normalized()

		if Input.is_key_pressed(KEY_T):
			_teleport_aiming = true
			_update_teleport_aim(cam.global_position, -cam.global_transform.basis.z)
		elif _teleport_aiming:
			_teleport_aiming = false
			_teleport_reticle.visible = false
			if _teleport_valid:
				global_position = _teleport_target_pos

	var moving_now: bool = input_2d.length_squared() > 0.01
	if moving_now:
		var fwd: Vector3 = -cam.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD
		var right_v: Vector3 = cam.global_transform.basis.x
		right_v.y = 0.0
		right_v = right_v.normalized() if right_v.length_squared() > 0.0001 else Vector3.RIGHT

		var wish_dir: Vector3 = (right_v * input_2d.x + fwd * input_2d.y)
		if wish_dir.length() > 1.0:
			wish_dir = wish_dir.normalized()

		var speed_cap: float = GameState.run_energy.get_speed_cap_mps()
		var step: Vector3 = wish_dir * speed_cap * delta
		_move_with_tile_collision(step)

	# Drive OSRS base player avatar idle / walk / run animation
	if _avatar_anim != null:
		var target_clip: String = "idle"
		if moving_now:
			target_clip = "run" if GameState.run_energy.is_actively_running() else "walk"
		if _avatar_anim.has_animation(target_clip) and _avatar_anim.current_animation != target_clip:
			_avatar_anim.play(target_clip)

	var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(
		global_position.x, global_position.z, _current_plane
	)
	_current_plane = int(elev["plane"])
	global_position.y = lerpf(global_position.y, float(elev["y"]), clampf(delta * 18.0, 0.0, 1.0))

	GameState.report_player_world_position(global_position, _current_plane)


func _move_with_tile_collision(step: Vector3) -> void:
	var margin: float = 0.24
	var try_x: Vector3 = global_position + Vector3(step.x, 0.0, 0.0)
	var check_x: float = try_x.x + (margin if step.x >= 0.0 else -margin)
	if _current_plane > 0 or GameState.tile_grid.is_walkable(SimConstants.world_to_tile(Vector3(check_x, 0.0, global_position.z))):
		global_position.x = try_x.x

	var try_z: Vector3 = global_position + Vector3(0.0, 0.0, step.z)
	var check_z: float = try_z.z + (margin if step.z >= 0.0 else -margin)
	if _current_plane > 0 or GameState.tile_grid.is_walkable(SimConstants.world_to_tile(Vector3(global_position.x, 0.0, check_z))):
		global_position.z = try_z.z


func _update_teleport_aim(origin: Vector3, dir: Vector3) -> void:
	var max_d: float = float(
		GameState.vr_config.get("locomotion", {}).get("teleport_max_distance_meters", 12.0)
	)
	var flat_dir := Vector3(dir.x, 0.0, dir.z)
	if flat_dir.length_squared() < 0.001:
		_teleport_valid = false
		_teleport_reticle.visible = false
		return
	flat_dir = flat_dir.normalized()
	var pitch_factor: float = clampf(0.55 + dir.y * 0.85, 0.18, 1.0)
	var cand_world: Vector3 = origin + flat_dir * (max_d * pitch_factor)
	var cand_tile: Vector2i = SimConstants.world_to_tile(cand_world)

	if GameState.tile_grid.is_walkable(cand_tile):
		var c: Vector3 = SimConstants.tile_to_world_center(cand_tile, 0.0)
		var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, _current_plane)
		_teleport_target_pos = Vector3(c.x, float(elev["y"]), c.z)
		_teleport_reticle.global_position = _teleport_target_pos
		_teleport_reticle.visible = true
		_teleport_valid = true
	else:
		_teleport_valid = false
		_teleport_reticle.visible = false


func _process_desktop_hover() -> void:
	_hovering_interactable = false
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var cam: Camera3D = get_active_camera()
	var mpos: Vector2 = (
		vp.get_visible_rect().size * 0.5
		if _desktop_fps_lock
		else vp.get_mouse_position()
	)
	var ro: Vector3 = cam.project_ray_origin(mpos)
	var rd: Vector3 = cam.project_ray_normal(mpos)
	var hit: Dictionary = _raycast_areas(
		ro,
		ro + rd * 4.5,
		LAYER_SATCHEL_UI | LAYER_CHOP_TARGET | LAYER_MINE_TARGET | LAYER_INTERACTABLE
	)
	if hit.is_empty():
		if satchel.is_open:
			satchel.set_hovered_slot(-1)
		return

	var area: Area3D = hit["collider"] as Area3D
	if area == null:
		return

	if area.has_meta("satchel_action") and str(area.get_meta("satchel_action")) == "slot":
		satchel.set_hovered_slot(int(area.get_meta("slot_index")))
		return
	elif satchel.is_open:
		satchel.set_hovered_slot(-1)

	if area.has_meta("tree_id"):
		_hovering_interactable = true
		var pnode: Node = area.get_parent()
		if pnode is TreeNode:
			(pnode as TreeNode).show_hover_tag(0.15)
	elif area.has_meta("rock_id"):
		_hovering_interactable = true
		var rnode: Node = area.get_parent()
		if rnode is MiningRockNode:
			(rnode as MiningRockNode).show_hover_tag(0.15)
	elif area.has_meta("interact_type"):
		_hovering_interactable = true


func _update_true_tile_visual() -> void:
	var show_tile: bool = GameState.show_true_tile_always or _hovering_interactable
	_true_tile_indicator.visible = show_tile
	if show_tile:
		var t: Vector2i = GameState.player_logical_tile
		var c: Vector3 = SimConstants.tile_to_world_center(t, 0.0)
		var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, _current_plane)
		_true_tile_indicator.global_position = Vector3(c.x, float(elev["y"]), c.z)


func _apply_yaw_turn(delta_yaw_rad: float) -> void:
	if xr_active:
		xr_origin.rotate_y(delta_yaw_rad)
	else:
		_desktop_yaw_rad += delta_yaw_rad
		rotation.y = _desktop_yaw_rad


func _raycast_areas(from_pos: Vector3, to_pos: Vector3, mask: int) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from_pos, to_pos, mask)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	return space.intersect_ray(q)
