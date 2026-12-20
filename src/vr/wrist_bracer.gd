class_name WristBracer
extends Node3D
## Unified OSRS Wrist Menu floating 3 cm off the left inner forearm.
## One compact OSRS stone window giving instant access to:
##  - Status Orbs (HP, Run Energy, Active Tool, Save)
##  - Skills (all 9 skills with authentic OSRS pixel icons & XP-to-next-level)
##  - Inventory (28-slot OSRS grid: click/poke any item to Equip or Use!)
##  - Equip (OSRS Equipment Paper-Doll: Main Hand, Offhand Shield, Ammo, Weight)

const LAYER_BRACER_UI: int = 32
const QUAD_SIZE: Vector2 = Vector2(0.22, 0.165)
const VIEWPORT_SIZE: Vector2i = Vector2i(720, 540)

signal eye_height_calibrate_requested()

enum Tab {
	ORBS,
	SKILLS,
	INVENTORY,
	EQUIP,
}

var is_active: bool = false
var forced_desktop_visible: bool = false
var current_tab: Tab = Tab.INVENTORY

var _look_dot_threshold: float = 0.42
var _sub_viewport: SubViewport
var _xr_comp_layer: Node3D = null
var _fallback_quad: MeshInstance3D
var _hit_area: Area3D

var _tab_buttons: Dictionary = {}
var _orbs_page: Control
var _skills_page: Control
var _inventory_page: Control
var _equip_page: Control

var _hp_btn: Button
var _run_btn: Button
var _cal_btn: Button
var _save_btn: Button
var _tool_summary_lbl: Label

var _skill_rows: Dictionary = {}
var _inv_slot_buttons: Array[Button] = []

var _eq_weapon_btn: Button
var _eq_shield_btn: Button
var _eq_ammo_btn: Button
var _eq_stats_lbl: Label

var _toast_lbl: Label
var _toast_timer: float = 0.0
var _interactive_buttons: Array[Button] = []
var _poke_cooldown: float = 0.0


func _ready() -> void:
	_look_dot_threshold = float(
		GameState.vr_config.get("wrist_bracer", {}).get("look_dot_threshold", 0.42)
	)
	var hover_off: float = float(
		GameState.vr_config.get("wrist_bracer", {}).get("forearm_hover_offset_meters", 0.03)
	)
	position.y += hover_off

	_build_viewport_ui()
	_build_display_surfaces()
	_connect_sim_signals()
	switch_tab(Tab.INVENTORY)
	_set_bracer_active(false)


func configure_xr_composition_mode(use_openxr_composition: bool) -> void:
	if use_openxr_composition and ClassDB.class_exists("OpenXRCompositionLayerQuad"):
		if _xr_comp_layer == null:
			var layer_inst: Object = ClassDB.instantiate("OpenXRCompositionLayerQuad")
			_xr_comp_layer = layer_inst as Node3D
			if _xr_comp_layer != null:
				_xr_comp_layer.name = "BracerOpenXRCompLayer"
				_xr_comp_layer.set("layer_viewport", _sub_viewport)
				_xr_comp_layer.set("quad_size", QUAD_SIZE)
				_xr_comp_layer.set("sort_order", 1)
				_xr_comp_layer.set("enable_hole_punch", false)
				add_child(_xr_comp_layer)
		if _xr_comp_layer != null:
			_fallback_quad.visible = false
			return
	_fallback_quad.visible = true


func _build_viewport_ui() -> void:
	_sub_viewport = SubViewport.new()
	_sub_viewport.name = "BracerSubViewport"
	_sub_viewport.size = VIEWPORT_SIZE
	_sub_viewport.transparent_bg = true
	_sub_viewport.gui_embed_subwindows = true
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_sub_viewport)

	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.24, 0.21, 0.16, 0.96)
	panel_style.border_color = Color(0.46, 0.40, 0.28, 1.0)
	panel_style.set_border_width_all(5)
	panel_style.set_corner_radius_all(8)
	panel_style.set_content_margin_all(10)
	bg.add_theme_stylebox_override("panel", panel_style)
	_sub_viewport.add_child(bg)

	var stone_tex: Texture2D = OsrsUiAssets.get_sprite("side_background")
	if stone_tex != null:
		var stone_rect := TextureRect.new()
		stone_rect.texture = stone_tex
		stone_rect.stretch_mode = TextureRect.STRETCH_TILE
		stone_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stone_rect.modulate = Color(0.88, 0.85, 0.80, 0.40)
		stone_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(stone_rect)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	bg.add_child(vbox)

	# Unified OSRS Menu Top Tab Bar: Orbs | Skills | Inventory | Equip
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 6)
	vbox.add_child(top_bar)

	for tab_info in [
		{"tab": Tab.INVENTORY, "label": "Bag (28)", "icon": "slot"},
		{"tab": Tab.EQUIP, "label": "Equip", "icon": "combat"},
		{"tab": Tab.SKILLS, "label": "Skills", "icon": "stats"},
		{"tab": Tab.ORBS, "label": "Orbs", "icon": "hitpoints"},
	]:
		var t_enum: Tab = tab_info["tab"]
		var btn := _make_styled_button(
			str(tab_info["label"]),
			Color(0.30, 0.25, 0.19),
			16,
			OsrsUiAssets.get_sprite(str(tab_info["icon"]))
		)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 40)
		btn.pressed.connect(func() -> void: switch_tab(t_enum))
		top_bar.add_child(btn)
		_tab_buttons[t_enum] = btn

	# PAGE 1: 28-Slot OSRS Inventory Grid directly in the Wrist Menu!
	_inventory_page = GridContainer.new()
	_inventory_page.columns = 4
	_inventory_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inventory_page.add_theme_constant_override("h_separation", 6)
	_inventory_page.add_theme_constant_override("v_separation", 5)
	vbox.add_child(_inventory_page)

	for slot_i in range(28):
		var sbtn := _make_styled_button("", Color(0.20, 0.17, 0.13), 13)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sbtn.clip_text = true
		var captured_i: int = slot_i
		sbtn.pressed.connect(func() -> void: _on_inventory_slot_clicked(captured_i))
		_inventory_page.add_child(sbtn)
		_inv_slot_buttons.append(sbtn)

	# PAGE 2: OSRS Equipment Paper-Doll Screen
	_equip_page = VBoxContainer.new()
	_equip_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_equip_page.add_theme_constant_override("separation", 10)
	_equip_page.visible = false
	vbox.add_child(_equip_page)

	var eq_grid := GridContainer.new()
	eq_grid.columns = 2
	eq_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	eq_grid.add_theme_constant_override("h_separation", 10)
	eq_grid.add_theme_constant_override("v_separation", 10)
	_equip_page.add_child(eq_grid)

	_eq_weapon_btn = _make_styled_button("Main Hand: Empty", Color(0.28, 0.22, 0.16), 18, OsrsUiAssets.get_sprite("combat"))
	_eq_weapon_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_eq_weapon_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_eq_weapon_btn.pressed.connect(func() -> void: GameState.unequip_weapon_to_inventory())
	eq_grid.add_child(_eq_weapon_btn)

	_eq_shield_btn = _make_styled_button("Offhand Shield: Empty", Color(0.20, 0.24, 0.30), 18, OsrsUiAssets.get_skill_icon("Defence"))
	_eq_shield_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_eq_shield_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_eq_shield_btn.pressed.connect(func() -> void: GameState.unequip_shield_to_inventory())
	eq_grid.add_child(_eq_shield_btn)

	_eq_ammo_btn = _make_styled_button("Quiver Ammo: None", Color(0.22, 0.28, 0.18), 18, OsrsUiAssets.get_skill_icon("Ranged"))
	_eq_ammo_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_eq_ammo_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	eq_grid.add_child(_eq_ammo_btn)

	var eq_hint := Label.new()
	eq_hint.text = "Click an equipped slot to unequip.\nClick any item in Bag (28) to equip!"
	eq_hint.add_theme_font_size_override("font_size", 16)
	eq_hint.add_theme_color_override("font_color", Color(0.92, 0.88, 0.72))
	eq_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	eq_grid.add_child(eq_hint)

	_eq_stats_lbl = Label.new()
	_eq_stats_lbl.add_theme_font_size_override("font_size", 17)
	_eq_stats_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.38))
	_equip_page.add_child(_eq_stats_lbl)

	# PAGE 3: OSRS Skills Tab (All 9 Skills with Real Extracted OSRS Pixel Icons)
	_skills_page = GridContainer.new()
	_skills_page.columns = 3
	_skills_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_skills_page.add_theme_constant_override("h_separation", 6)
	_skills_page.add_theme_constant_override("v_separation", 6)
	_skills_page.visible = false
	vbox.add_child(_skills_page)

	for sname in SkillManager.SKILLS:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var cstyle := StyleBoxFlat.new()
		cstyle.bg_color = Color(0.20, 0.17, 0.13, 0.96)
		cstyle.border_color = Color(0.38, 0.32, 0.23)
		cstyle.set_border_width_all(2)
		cstyle.set_corner_radius_all(4)
		cstyle.set_content_margin_all(5)
		card.add_theme_stylebox_override("panel", cstyle)

		var row_hbox := HBoxContainer.new()
		row_hbox.add_theme_constant_override("separation", 6)
		card.add_child(row_hbox)

		var icon_tex: Texture2D = OsrsUiAssets.get_skill_icon(sname)
		if icon_tex != null:
			var icon_rect := TextureRect.new()
			icon_rect.texture = icon_tex
			icon_rect.custom_minimum_size = Vector2(24, 24)
			icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			row_hbox.add_child(icon_rect)

		var slbl := Label.new()
		slbl.add_theme_font_size_override("font_size", 14)
		slbl.add_theme_color_override("font_color", Color(1.0, 1.0, 0.0))
		slbl.add_theme_color_override("font_shadow_color", Color.BLACK)
		slbl.add_theme_constant_override("shadow_offset_x", 1)
		slbl.add_theme_constant_override("shadow_offset_y", 1)
		row_hbox.add_child(slbl)

		_skills_page.add_child(card)
		_skill_rows[sname] = slbl

	# PAGE 4: Status Orbs & VR Calibration
	_orbs_page = VBoxContainer.new()
	_orbs_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_orbs_page.add_theme_constant_override("separation", 10)
	_orbs_page.visible = false
	vbox.add_child(_orbs_page)

	var ogrid := GridContainer.new()
	ogrid.columns = 2
	ogrid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ogrid.add_theme_constant_override("h_separation", 10)
	ogrid.add_theme_constant_override("v_separation", 10)
	_orbs_page.add_child(ogrid)

	_hp_btn = _make_styled_button("10 / 10 HP", Color(0.38, 0.13, 0.11), 20, OsrsUiAssets.get_skill_icon("Hitpoints"))
	_hp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ogrid.add_child(_hp_btn)

	_run_btn = _make_styled_button("100% [RUN]", Color(0.38, 0.30, 0.12), 20, OsrsUiAssets.get_skill_icon("Agility"))
	_run_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_run_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_run_btn.pressed.connect(func() -> void: GameState.run_energy.toggle_run())
	ogrid.add_child(_run_btn)

	_cal_btn = _make_styled_button("Calibrate Eye 1.60m", Color(0.22, 0.28, 0.19), 18)
	_cal_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cal_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cal_btn.pressed.connect(func() -> void: eye_height_calibrate_requested.emit())
	ogrid.add_child(_cal_btn)

	_save_btn = _make_styled_button("Save Profile", Color(0.34, 0.27, 0.14), 18)
	_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_save_btn.pressed.connect(_on_manual_save)
	ogrid.add_child(_save_btn)

	_tool_summary_lbl = Label.new()
	_tool_summary_lbl.add_theme_font_size_override("font_size", 16)
	_tool_summary_lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.30))
	_orbs_page.add_child(_tool_summary_lbl)

	_toast_lbl = Label.new()
	_toast_lbl.text = "OSRS Wrist Menu: Click items in Bag (28) to equip!"
	_toast_lbl.add_theme_font_size_override("font_size", 15)
	_toast_lbl.add_theme_color_override("font_color", Color(0.95, 0.92, 0.82))
	_toast_lbl.add_theme_color_override("font_shadow_color", Color.BLACK)
	_toast_lbl.add_theme_constant_override("shadow_offset_x", 1)
	_toast_lbl.add_theme_constant_override("shadow_offset_y", 1)
	_toast_lbl.clip_text = true
	vbox.add_child(_toast_lbl)


func _make_styled_button(txt: String, bg_col: Color, font_sz: int, icon_tex: Texture2D = null) -> Button:
	var b := Button.new()
	b.text = txt
	if icon_tex != null:
		b.icon = icon_tex
		b.expand_icon = false
	b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	b.add_theme_font_size_override("font_size", font_sz)
	b.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_col
	normal.border_color = Color(0.54, 0.46, 0.30)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(5)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg_col.lightened(0.18)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	_interactive_buttons.append(b)
	return b


func _build_display_surfaces() -> void:
	_fallback_quad = MeshInstance3D.new()
	_fallback_quad.name = "BracerQuadFallback"
	var qm := QuadMesh.new()
	qm.size = QUAD_SIZE
	_fallback_quad.mesh = qm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _sub_viewport.get_texture()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fallback_quad.material_override = mat
	add_child(_fallback_quad)

	_hit_area = Area3D.new()
	_hit_area.name = "BracerTouchSurface"
	_hit_area.collision_layer = LAYER_BRACER_UI
	_hit_area.collision_mask = 0
	_hit_area.monitoring = false
	_hit_area.monitorable = true
	_hit_area.set_meta("interact_type", "wrist_bracer")
	var cs := CollisionShape3D.new()
	var bshape := BoxShape3D.new()
	bshape.size = Vector3(QUAD_SIZE.x, QUAD_SIZE.y, 0.022)
	cs.shape = bshape
	_hit_area.add_child(cs)
	add_child(_hit_area)


func _connect_sim_signals() -> void:
	GameState.run_energy.run_energy_changed.connect(func(_e: float, _p: int, _r: bool) -> void: _refresh_orbs())
	GameState.equipment_changed.connect(refresh_all_ui)
	GameState.inventory.inventory_changed.connect(refresh_all_ui)
	GameState.skills.xp_gained.connect(func(_s: String, _a: float, _t: float) -> void: _refresh_skills())
	GameState.skills.level_up.connect(func(_s: String, _l: int) -> void: refresh_all_ui())
	GameState.status_notification.connect(_show_toast)


func _on_inventory_slot_clicked(slot_idx: int) -> void:
	var sdata: Dictionary = GameState.inventory.get_slot(slot_idx)
	if sdata.is_empty():
		return
	var iid: String = str(sdata["item_id"])
	if GameState.item_db.is_wieldable(iid):
		GameState.equip_from_inventory_slot(slot_idx)
	else:
		_show_toast("%s (%s)" % [GameState.item_db.get_display_name(iid), str(GameState.item_db.get_item(iid).get("examine", ""))], false)


func update_wrist_visibility(head_camera: Camera3D, right_poke_world_pos: Vector3, right_hand_valid: bool) -> void:
	if head_camera == null:
		return

	var should_show: bool = forced_desktop_visible
	if not should_show:
		var panel_normal: Vector3 = global_transform.basis.z.normalized()
		var to_eye: Vector3 = (head_camera.global_position - global_position).normalized()
		var facing_dot: float = panel_normal.dot(to_eye)
		var dist_eye: float = head_camera.global_position.distance_to(global_position)
		should_show = (facing_dot >= _look_dot_threshold) and (dist_eye <= 0.95)
		if is_active and facing_dot >= (_look_dot_threshold - 0.12) and dist_eye <= 1.05:
			should_show = true

	if should_show != is_active:
		_set_bracer_active(should_show)

	if is_active and right_hand_valid and _poke_cooldown <= 0.0:
		var local_pt: Vector3 = to_local(right_poke_world_pos)
		if (
			absf(local_pt.z) <= 0.032
			and absf(local_pt.x) <= QUAD_SIZE.x * 0.5
			and absf(local_pt.y) <= QUAD_SIZE.y * 0.5
		):
			if click_at_local_point(local_pt):
				_poke_cooldown = 0.35


func _process(delta: float) -> void:
	if _poke_cooldown > 0.0:
		_poke_cooldown -= delta
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_lbl != null:
			_toast_lbl.add_theme_color_override("font_color", Color(0.95, 0.92, 0.82))


func _set_bracer_active(active: bool) -> void:
	is_active = active
	visible = active
	if _xr_comp_layer != null:
		_xr_comp_layer.visible = active
	if _hit_area != null:
		_hit_area.set_deferred("monitorable", active)


func click_at_world_point(world_hit_pos: Vector3) -> bool:
	return click_at_local_point(to_local(world_hit_pos))


func click_at_local_point(local_pt: Vector3) -> bool:
	if not is_active:
		return false
	var u: float = clampf((local_pt.x / QUAD_SIZE.x) + 0.5, 0.0, 1.0)
	var v: float = clampf(0.5 - (local_pt.y / QUAD_SIZE.y), 0.0, 1.0)
	var vp_pt := Vector2(u * float(VIEWPORT_SIZE.x), v * float(VIEWPORT_SIZE.y))

	for btn in _interactive_buttons:
		if btn.is_visible_in_tree():
			var rect: Rect2 = btn.get_global_rect()
			if rect.has_point(vp_pt):
				btn.pressed.emit()
				return true
	return false


func switch_tab(tab: Tab) -> void:
	current_tab = tab
	_inventory_page.visible = (tab == Tab.INVENTORY)
	_equip_page.visible = (tab == Tab.EQUIP)
	_skills_page.visible = (tab == Tab.SKILLS)
	_orbs_page.visible = (tab == Tab.ORBS)
	refresh_all_ui()


func refresh_all_ui() -> void:
	_refresh_inventory()
	_refresh_equip()
	_refresh_skills()
	_refresh_orbs()


func _refresh_inventory() -> void:
	for i in range(mini(_inv_slot_buttons.size(), GameState.inventory.max_slots)):
		var btn: Button = _inv_slot_buttons[i]
		var sdata: Dictionary = GameState.inventory.get_slot(i)
		if sdata.is_empty():
			btn.text = ""
			continue
		var iid: String = str(sdata["item_id"])
		var qty: int = int(sdata["quantity"])
		var dname: String = GameState.item_db.get_display_name(iid)
		btn.text = "%s x%d" % [dname, qty] if qty > 1 else dname


func _refresh_equip() -> void:
	if _eq_weapon_btn == null:
		return
	var w_name: String = (
		"Empty"
		if GameState.equipped_weapon_id.is_empty()
		else GameState.item_db.get_display_name(GameState.equipped_weapon_id)
	)
	var s_name: String = (
		"Empty"
		if GameState.equipped_shield_id.is_empty()
		else GameState.item_db.get_display_name(GameState.equipped_shield_id)
	)
	var a_name: String = "None"
	if not GameState.equipped_ammo_id.is_empty():
		var cnt: int = GameState.inventory.count_item(GameState.equipped_ammo_id, false)
		a_name = "%s (%d)" % [GameState.item_db.get_display_name(GameState.equipped_ammo_id), cnt]

	_eq_weapon_btn.text = "Main Hand:\n%s" % w_name
	_eq_shield_btn.text = "Offhand Shield:\n%s" % s_name
	_eq_ammo_btn.text = "Quiver Ammo:\n%s" % a_name
	_eq_stats_lbl.text = "Total Weight: %.1f kg  |  Bag Slots: %d/28" % [
		GameState.get_total_carried_weight_kg(),
		GameState.inventory.get_used_slot_count(),
	]


func _refresh_orbs() -> void:
	if _hp_btn == null:
		return
	var max_hp: int = GameState.skills.get_level("Hitpoints")
	_hp_btn.text = "%d / %d HP" % [GameState.hitpoints_current, max_hp]
	var pct: int = GameState.run_energy.get_display_percent()
	var r_tag: String = "RUN" if GameState.run_energy.is_actively_running() else "WALK"
	_run_btn.text = "%d%% [%s]" % [pct, r_tag]
	var held_name: String = (
		"Unarmed"
		if GameState.equipped_weapon_id.is_empty()
		else GameState.item_db.get_display_name(GameState.equipped_weapon_id)
	)
	_tool_summary_lbl.text = "Held: %s  |  Offhand: %s  |  Load: %.1f kg" % [
		held_name,
		"None" if GameState.equipped_shield_id.is_empty() else GameState.item_db.get_display_name(GameState.equipped_shield_id),
		GameState.get_total_carried_weight_kg(),
	]


func _refresh_skills() -> void:
	for sname in _skill_rows.keys():
		var lbl: Label = _skill_rows[sname]
		var lvl: int = GameState.skills.get_level(sname)
		var xp_int: int = GameState.skills.get_display_xp(sname)
		var rem: int = GameState.skills.get_xp_to_next_level(sname)
		lbl.text = "%s %d\nXP:%d (-%d)" % [sname.substr(0, 6), lvl, xp_int, rem]


func _on_manual_save() -> void:
	if GameState.save_game_profile():
		_show_toast("Saved profile to user://save_profile.json", false)


func _show_toast(msg: String, is_warning: bool) -> void:
	if _toast_lbl == null:
		return
	_toast_lbl.text = msg
	_toast_lbl.add_theme_color_override(
		"font_color",
		Color(1.0, 0.45, 0.35) if is_warning else Color(0.45, 1.0, 0.55)
	)
	_toast_timer = 3.5
