class_name DiegeticSatchel
extends Node3D
## Diegetic 3D Leather Satchel: chest-height, torso-yaw-locked 4x7 spatial grid
## holding genuine miniature 3D .glb item meshes across all 28 OSRS slots.
## Zero 2D flat icons; supports physical grab-to-wield, holster, and drag-outside-to-drop.

const LAYER_SATCHEL_UI: int = 16

var is_open: bool = false
var _cols: int = 4
var _rows: int = 7
var _spacing: float = 0.082
var _forward_offset: float = 0.44
var _vertical_offset: float = -0.28

var _panel_root: Node3D
var _slot_holders: Array[Node3D] = []
var _slot_item_pivots: Array[Node3D] = []
var _slot_qty_labels: Array[Label3D] = []
var _slot_bg_meshes: Array[MeshInstance3D] = []
var _header_label: Label3D
var _tooltip_label: Label3D

var _hovered_slot: int = -1
var _grabbed_slot: int = -1
var _drag_preview: Node3D = null

var _slot_mat_idle: StandardMaterial3D
var _slot_mat_hover: StandardMaterial3D


func _ready() -> void:
	var inv_cfg: Dictionary = GameState.vr_config.get("inventory", {})
	_cols = int(inv_cfg.get("grid_cols", 4))
	_rows = int(inv_cfg.get("grid_rows", 7))
	_spacing = float(inv_cfg.get("slot_spacing_meters", 0.082))
	_forward_offset = float(inv_cfg.get("satchel_forward_offset_meters", 0.44))
	_vertical_offset = float(inv_cfg.get("satchel_vertical_offset_meters", -0.28))

	_build_satchel_geometry()
	GameState.inventory.inventory_changed.connect(refresh_slots)
	GameState.equipped_weapon_changed.connect(func(_w: String) -> void: _update_header_text())
	refresh_slots()
	set_satchel_open(false)


func _build_satchel_geometry() -> void:
	_panel_root = Node3D.new()
	_panel_root.name = "SatchelSpatialFrame"
	add_child(_panel_root)

	var width: float = float(_cols) * _spacing + 0.06
	var height: float = float(_rows) * _spacing + 0.13

	# Translucent dark leather backing frame with brass trim
	var back_mi := MeshInstance3D.new()
	var back_box := BoxMesh.new()
	back_box.size = Vector3(width, height, 0.016)
	back_mi.mesh = back_box
	back_mi.position = Vector3(0.0, 0.01, -0.02)
	var leather_mat := StandardMaterial3D.new()
	leather_mat.albedo_color = Color(0.18, 0.12, 0.07, 0.84)
	leather_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	leather_mat.roughness = 0.92
	back_mi.material_override = leather_mat
	_panel_root.add_child(back_mi)

	var trim_mi := MeshInstance3D.new()
	var trim_box := BoxMesh.new()
	trim_box.size = Vector3(width + 0.012, 0.022, 0.022)
	trim_mi.mesh = trim_box
	trim_mi.position = Vector3(0.0, height * 0.5 + 0.005, -0.015)
	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.76, 0.60, 0.22, 0.95)
	brass_mat.roughness = 0.45
	trim_mi.material_override = brass_mat
	_panel_root.add_child(trim_mi)

	_header_label = Label3D.new()
	_header_label.pixel_size = 0.0014
	_header_label.font_size = 24
	_header_label.modulate = Color(0.96, 0.86, 0.56)
	_header_label.outline_size = 5
	_header_label.position = Vector3(0.0, height * 0.5 - 0.025, 0.0)
	_panel_root.add_child(_header_label)

	# Holster bar at top of satchel to stow active wielded axe
	var holster_area := Area3D.new()
	holster_area.collision_layer = LAYER_SATCHEL_UI
	holster_area.collision_mask = 0
	holster_area.monitoring = false
	holster_area.monitorable = true
	holster_area.set_meta("satchel_action", "holster")
	var h_cs := CollisionShape3D.new()
	var h_box := BoxShape3D.new()
	h_box.size = Vector3(width * 0.9, 0.048, 0.045)
	h_cs.shape = h_box
	holster_area.position = Vector3(0.0, height * 0.5 - 0.045, 0.005)
	holster_area.add_child(h_cs)
	_panel_root.add_child(holster_area)

	_tooltip_label = Label3D.new()
	_tooltip_label.pixel_size = 0.00095
	_tooltip_label.font_size = 20
	_tooltip_label.modulate = Color(0.95, 0.92, 0.78)
	_tooltip_label.outline_size = 5
	_tooltip_label.position = Vector3(0.0, -height * 0.5 - 0.020, 0.0)
	_tooltip_label.text = "Click Axe to Wield | Right-Click / G to Drop"
	_panel_root.add_child(_tooltip_label)

	_slot_mat_idle = StandardMaterial3D.new()
	_slot_mat_idle.albedo_color = Color(0.28, 0.20, 0.12, 0.62)
	_slot_mat_idle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_slot_mat_idle.roughness = 0.9

	_slot_mat_hover = StandardMaterial3D.new()
	_slot_mat_hover.albedo_color = Color(0.88, 0.72, 0.26, 0.85)
	_slot_mat_hover.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_slot_mat_hover.roughness = 0.6

	var start_x: float = -float(_cols - 1) * _spacing * 0.5
	var start_y: float = float(_rows - 1) * _spacing * 0.5 - 0.022

	var total_slots: int = _cols * _rows
	for idx in range(total_slots):
		var c: int = idx % _cols
		var r: int = floori(float(idx) / float(_cols))
		var cell := Node3D.new()
		cell.name = "Slot_%02d" % idx
		cell.position = Vector3(start_x + float(c) * _spacing, start_y - float(r) * _spacing, 0.0)
		_panel_root.add_child(cell)
		_slot_holders.append(cell)

		var bg := MeshInstance3D.new()
		var q := BoxMesh.new()
		q.size = Vector3(_spacing * 0.86, _spacing * 0.86, 0.008)
		bg.mesh = q
		bg.position.z = -0.006
		bg.material_override = _slot_mat_idle
		cell.add_child(bg)
		_slot_bg_meshes.append(bg)

		var pivot := Node3D.new()
		pivot.name = "MiniItemPivot"
		pivot.position.z = 0.018
		cell.add_child(pivot)
		_slot_item_pivots.append(pivot)

		var qlbl := Label3D.new()
		qlbl.pixel_size = 0.0011
		qlbl.font_size = 22
		qlbl.modulate = Color(1.0, 0.94, 0.30)
		qlbl.outline_size = 5
		qlbl.position = Vector3(-_spacing * 0.28, _spacing * 0.26, 0.032)
		qlbl.visible = false
		cell.add_child(qlbl)
		_slot_qty_labels.append(qlbl)

		var s_area := Area3D.new()
		s_area.collision_layer = LAYER_SATCHEL_UI
		s_area.collision_mask = 0
		s_area.monitoring = false
		s_area.monitorable = true
		s_area.set_meta("satchel_action", "slot")
		s_area.set_meta("slot_index", idx)
		var cs := CollisionShape3D.new()
		var bshape := BoxShape3D.new()
		bshape.size = Vector3(_spacing * 0.86, _spacing * 0.86, 0.055)
		cs.shape = bshape
		s_area.add_child(cs)
		cell.add_child(s_area)


func set_satchel_open(open_state: bool) -> void:
	is_open = open_state
	visible = open_state
	_set_areas_monitorable_recursive(_panel_root, open_state)
	if not open_state:
		_cancel_drag()
		set_hovered_slot(-1)


func toggle_satchel(anchor_head: Node3D = null) -> bool:
	var next_open: bool = not is_open
	if next_open and anchor_head != null:
		align_to_torso(anchor_head, true)
	set_satchel_open(next_open)
	return is_open


func align_to_torso(head_node: Node3D, snap_immediately: bool = false) -> void:
	if head_node == null:
		return
	var head_pos: Vector3 = head_node.global_position
	var flat_fwd: Vector3 = -head_node.global_transform.basis.z
	flat_fwd.y = 0.0
	if flat_fwd.length_squared() < 0.0001:
		flat_fwd = Vector3.FORWARD
	else:
		flat_fwd = flat_fwd.normalized()

	var target_pos: Vector3 = head_pos + flat_fwd * _forward_offset + Vector3(0.0, _vertical_offset, 0.0)
	var target_yaw: float = atan2(-flat_fwd.x, -flat_fwd.z)

	if snap_immediately:
		global_position = target_pos
		global_rotation = Vector3(deg_to_rad(-10.0), target_yaw, 0.0)
	else:
		global_position = global_position.lerp(target_pos, 0.14)
		var cur_y: float = global_rotation.y
		global_rotation = Vector3(deg_to_rad(-10.0), lerp_angle(cur_y, target_yaw, 0.12), 0.0)


func _process(delta: float) -> void:
	if not is_open:
		return
	for pivot in _slot_item_pivots:
		if pivot.get_child_count() > 0:
			pivot.rotate_y(delta * 1.15)


func refresh_slots() -> void:
	_update_header_text()
	var count: int = mini(_slot_item_pivots.size(), GameState.inventory.max_slots)
	for i in range(count):
		var pivot: Node3D = _slot_item_pivots[i]
		for ch in pivot.get_children():
			ch.queue_free()
		var qlbl: Label3D = _slot_qty_labels[i]
		var slot_data: Dictionary = GameState.inventory.get_slot(i)
		if slot_data.is_empty():
			qlbl.visible = false
			continue

		var item_id: String = str(slot_data["item_id"])
		var qty: int = int(slot_data["quantity"])
		var mesh_path: String = GameState.item_db.get_mesh_path(item_id)
		var mini_mesh: Node3D = OsrsMaterialApplier.instantiate_glb(mesh_path)
		if mini_mesh != null:
			if GameState.item_db.is_axe(item_id):
				mini_mesh.scale = Vector3.ONE * 0.085
				mini_mesh.position = Vector3(0.0, -0.005, 0.0)
				mini_mesh.rotation_degrees = Vector3(55.0, 20.0, -35.0)
			elif item_id == "coins":
				mini_mesh.scale = Vector3.ONE * 0.12
				mini_mesh.position = Vector3(0.0, -0.012, 0.0)
				mini_mesh.rotation_degrees = Vector3(32.0, 0.0, 0.0)
			else:
				mini_mesh.scale = Vector3.ONE * 0.095
				mini_mesh.position = Vector3(0.0, -0.014, 0.0)
				mini_mesh.rotation_degrees = Vector3(28.0, 25.0, 0.0)
			pivot.add_child(mini_mesh)

		if qty > 1:
			qlbl.text = str(qty)
			qlbl.visible = true
		else:
			qlbl.visible = false


func _update_header_text() -> void:
	if _header_label == null:
		return
	var used: int = GameState.inventory.get_used_slot_count()
	var held: String = "None (Click/Holster)"
	if not GameState.equipped_weapon_id.is_empty():
		held = GameState.item_db.get_display_name(GameState.equipped_weapon_id)
	_header_label.text = "SATCHEL (%d/28) | Held: %s" % [used, held]


func set_hovered_slot(slot_index: int) -> void:
	if _hovered_slot == slot_index:
		return
	if _hovered_slot >= 0 and _hovered_slot < _slot_bg_meshes.size():
		_slot_bg_meshes[_hovered_slot].material_override = _slot_mat_idle
	_hovered_slot = slot_index
	if _hovered_slot >= 0 and _hovered_slot < _slot_bg_meshes.size():
		_slot_bg_meshes[_hovered_slot].material_override = _slot_mat_hover
		var sdata: Dictionary = GameState.inventory.get_slot(_hovered_slot)
		if not sdata.is_empty():
			var iid: String = str(sdata["item_id"])
			var dname: String = GameState.item_db.get_display_name(iid)
			var qty: int = int(sdata["quantity"])
			if GameState.item_db.is_axe(iid):
				var req: int = GameState.item_db.get_wc_level_req(iid)
				_tooltip_label.text = "%s (WC Lv %d) - Grab/Click to Wield" % [dname, req]
			else:
				_tooltip_label.text = "%s x%d - Drag Out or Right-Click to Drop" % [dname, qty]
		else:
			_tooltip_label.text = "Empty Slot (%d/28)" % [GameState.inventory.get_used_slot_count()]
	else:
		_tooltip_label.text = "Grab/Click Axe to Wield | Drag Out or Right-Click to Drop"


func activate_slot_primary(slot_index: int) -> void:
	var sdata: Dictionary = GameState.inventory.get_slot(slot_index)
	if sdata.is_empty():
		if not GameState.equipped_weapon_id.is_empty():
			GameState.unequip_weapon_to_inventory()
		return
	var iid: String = str(sdata["item_id"])
	if GameState.item_db.is_wieldable(iid):
		GameState.equip_from_inventory_slot(slot_index)
	else:
		GameState.status_notification.emit(
			"%s: Drag outside satchel or Right-Click/G to drop." % GameState.item_db.get_display_name(iid),
			false
		)


func drop_slot_to_world(slot_index: int, drop_pos: Vector3) -> void:
	GameState.drop_inventory_slot_to_ground(slot_index, drop_pos)


func begin_vr_slot_grab(slot_index: int, hand_node: Node3D) -> void:
	var sdata: Dictionary = GameState.inventory.get_slot(slot_index)
	if sdata.is_empty():
		return
	_cancel_drag()
	_grabbed_slot = slot_index
	var iid: String = str(sdata["item_id"])
	_drag_preview = OsrsMaterialApplier.instantiate_glb(GameState.item_db.get_mesh_path(iid))
	if _drag_preview != null and hand_node != null:
		_drag_preview.scale = Vector3.ONE * 0.24
		hand_node.add_child(_drag_preview)


func end_vr_slot_grab(release_world_pos: Vector3) -> void:
	if _grabbed_slot < 0:
		return
	var slot_idx: int = _grabbed_slot
	_cancel_drag()

	var local_rel: Vector3 = to_local(release_world_pos)
	var half_w: float = (float(_cols) * _spacing + 0.09) * 0.5
	var half_h: float = (float(_rows) * _spacing + 0.16) * 0.5
	var outside_perimeter: bool = (
		absf(local_rel.x) > half_w
		or absf(local_rel.y) > half_h
		or absf(local_rel.z) > 0.24
	)

	if outside_perimeter:
		var sdata: Dictionary = GameState.inventory.get_slot(slot_idx)
		if not sdata.is_empty() and GameState.item_db.is_wieldable(str(sdata["item_id"])):
			# Grabbing an axe out of the satchel into your hand wields it;
			# non-wieldable items (logs/coins) dropped outside fall onto the ground tile!
			GameState.equip_from_inventory_slot(slot_idx)
		else:
			drop_slot_to_world(slot_idx, release_world_pos)
	else:
		activate_slot_primary(slot_idx)


func _cancel_drag() -> void:
	_grabbed_slot = -1
	if _drag_preview != null and is_instance_valid(_drag_preview):
		_drag_preview.queue_free()
	_drag_preview = null


func _set_areas_monitorable_recursive(node: Node, enabled: bool) -> void:
	if node is Area3D:
		(node as Area3D).set_deferred("monitorable", enabled)
	for ch in node.get_children():
		_set_areas_monitorable_recursive(ch, enabled)
