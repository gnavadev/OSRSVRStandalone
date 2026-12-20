extends Node
## Central Deterministic Simulation Coordinator (Autoload: GameState).
## Owns Skills, 28-Slot Inventory, Equipment (Weapon/Shield/Ammo), Run Energy,
## Woodcutting, Mining, Fishing, Directional Melee/Ranged Combat, and Save Persistence.

const COMBAT_STYLES: Array[String] = [
	"Accurate",
	"Aggressive",
	"Defensive",
	"Controlled",
]

signal equipped_weapon_changed(weapon_id: String)
signal equipped_shield_changed(shield_id: String)
signal equipped_ammo_changed(ammo_id: String)
signal equipment_changed()
signal combat_style_changed(style_name: String)
signal ground_item_spawned(uid: int, item_id: String, quantity: int, tile: Vector2i, world_pos: Vector3)
signal ground_item_picked_up(uid: int)
signal status_notification(message: String, is_warning: bool)
signal player_tile_committed(logical_tile: Vector2i, osrs_tile: Vector2i, plane: int)
signal player_respawned()

var vr_config: Dictionary = {}
var item_db: ItemDatabase
var skills: SkillManager
var inventory: InventoryManager
var run_energy: RunEnergySystem
var tile_grid: TileGrid
var readiness: ReadinessController
var woodcutting: WoodcuttingSystem
var mining: MiningSystem
var fishing: FishingSystem
var combat: CombatSystem

var equipped_weapon_id: String = ""
var equipped_shield_id: String = ""
var equipped_ammo_id: String = ""
var is_shield_raised: bool = false

var combat_style_index: int = 0
var hitpoints_current: int = 10

var player_logical_tile: Vector2i = Vector2i(22, 18)
var player_plane: int = 0
var _tick_start_world_pos: Vector3 = Vector3.ZERO
var _latest_world_pos: Vector3 = Vector3.ZERO
var _pos_initialized: bool = false

# Comfort & calibration settings
var show_true_tile_always: bool = false
var snap_turn_degrees: float = 45.0
var smooth_turn_enabled: bool = false
var eye_height_offset_y: float = 0.0

var _ground_items: Dictionary = {}
var _next_ground_uid: int = 1


func _ready() -> void:
	initialize_simulation(false)
	if TickClock != null and not TickClock.tick_advanced.is_connected(_on_tick_advanced):
		TickClock.tick_advanced.connect(_on_tick_advanced)


func _process(delta: float) -> void:
	if fishing != null:
		fishing.process_delta(delta)


func initialize_simulation(try_load_existing_save: bool = false) -> void:
	_load_vr_config()

	item_db = ItemDatabase.new()
	item_db.load_from_json_file("res://data/items.json")

	skills = SkillManager.new()
	var inv_slots: int = int(vr_config.get("inventory", {}).get("max_slots", 28))
	inventory = InventoryManager.new(item_db, inv_slots)
	run_energy = RunEnergySystem.new()

	tile_grid = TileGrid.new()
	tile_grid.load_from_json_file("res://private_assets/osrs/maps/50_50.json")
	player_logical_tile = tile_grid.spawn_tile
	_latest_world_pos = tile_grid.spawn_world_pos
	_tick_start_world_pos = _latest_world_pos
	_pos_initialized = true

	readiness = ReadinessController.new()
	readiness.configure_from_dict(vr_config.get("readiness", {}))

	woodcutting = WoodcuttingSystem.new(item_db, skills, inventory, tile_grid)
	woodcutting.load_from_json_file("res://data/woodcutting_rates.json")
	woodcutting.max_chop_chebyshev = int(vr_config.get("readiness", {}).get("max_chop_tile_chebyshev", 3))
	woodcutting.register_trees_from_map(tile_grid.trees_data)

	mining = MiningSystem.new(item_db, skills, inventory, tile_grid)
	mining.load_from_json_file("res://data/mining_rates.json")

	fishing = FishingSystem.new(item_db, skills, inventory)
	combat = CombatSystem.new(item_db, skills)

	readiness.strike_discharged.connect(_on_readiness_strike_discharged)
	skills.level_up.connect(_on_skill_level_up)
	woodcutting.chop_blocked.connect(_on_chop_blocked)
	mining.mine_blocked.connect(func(_r: String, reason: String) -> void: status_notification.emit(reason, true))
	fishing.fish_escaped.connect(func(_s: String, reason: String) -> void: status_notification.emit(reason, true))

	_ground_items.clear()
	_next_ground_uid = 1
	equipped_weapon_id = ""
	equipped_shield_id = ""
	equipped_ammo_id = ""
	is_shield_raised = false
	combat_style_index = 0

	if try_load_existing_save and SaveManager.has_save():
		load_game_profile()
	else:
		setup_starter_mvp_loadout()


func _load_vr_config() -> void:
	var cfg_path: String = "res://data/vr_config.json"
	if FileAccess.file_exists(cfg_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
		if typeof(parsed) == TYPE_DICTIONARY:
			vr_config = parsed as Dictionary


func setup_starter_mvp_loadout() -> void:
	skills.reset_fresh_profile()
	hitpoints_current = skills.get_level("Hitpoints")
	inventory.clear()
	# Starter testing kit with every tool, weapon, shield, bow, and ammo!
	inventory.add_item("bronze_axe", 1, false)
	inventory.add_item("bronze_pickaxe", 1, false)
	inventory.add_item("fishing_rod", 1, false)
	inventory.add_item("small_fishing_net", 1, false)
	inventory.add_item("bronze_sword", 1, false)
	inventory.add_item("bronze_dagger", 1, false)
	inventory.add_item("bronze_warhammer", 1, false)
	inventory.add_item("wooden_shield", 1, false)
	inventory.add_item("shortbow", 1, false)
	inventory.add_item("bronze_arrow", 100, false)
	inventory.add_item("fishing_bait", 50, false)
	inventory.add_item("coins", 25, false)

	equipped_weapon_id = ""
	equipped_shield_id = ""
	equipped_ammo_id = ""
	readiness.set_required_ticks(4, true)
	equipment_changed.emit()


func get_total_carried_weight_kg() -> float:
	var w: float = inventory.get_total_weight_kg()
	if not equipped_weapon_id.is_empty():
		w += item_db.get_weight_kg(equipped_weapon_id, false)
	if not equipped_shield_id.is_empty():
		w += item_db.get_weight_kg(equipped_shield_id, false)
	return w


func get_combat_style_name() -> String:
	return COMBAT_STYLES[combat_style_index % COMBAT_STYLES.size()]


func cycle_combat_style() -> String:
	combat_style_index = (combat_style_index + 1) % COMBAT_STYLES.size()
	var sname: String = get_combat_style_name()
	combat_style_changed.emit(sname)
	status_notification.emit("Combat Style: %s" % sname, false)
	return sname


func equip_from_inventory_slot(slot_index: int) -> bool:
	var slot_data: Dictionary = inventory.get_slot(slot_index)
	if slot_data.is_empty() or bool(slot_data.get("is_noted", false)):
		return false
	var item_id: String = str(slot_data["item_id"])
	var slot_type: String = item_db.get_equip_slot(item_id)
	if slot_type.is_empty():
		status_notification.emit("%s cannot be equipped." % item_db.get_display_name(item_id), true)
		return false

	if slot_type == "shield":
		# Unequip 2H weapon (e.g. Shortbow) if equipping a shield
		if not equipped_weapon_id.is_empty() and item_db.is_two_handed(equipped_weapon_id):
			if not unequip_weapon_to_inventory():
				return false
		inventory.remove_at_slot(slot_index, 1)
		if not equipped_shield_id.is_empty():
			inventory.add_item(equipped_shield_id, 1, false)
		equipped_shield_id = item_id
		equipped_shield_changed.emit(equipped_shield_id)
		equipment_changed.emit()
		status_notification.emit("Equipped %s (Offhand)" % item_db.get_display_name(item_id), false)
		return true

	if slot_type == "ammo":
		equipped_ammo_id = item_id
		equipped_ammo_changed.emit(equipped_ammo_id)
		equipment_changed.emit()
		status_notification.emit("Selected %s as quiver ammo" % item_db.get_display_name(item_id), false)
		return true

	# Main-hand weapon / tool slot
	if item_db.is_two_handed(item_id) and not equipped_shield_id.is_empty():
		if not unequip_shield_to_inventory():
			return false

	inventory.remove_at_slot(slot_index, 1)
	if not equipped_weapon_id.is_empty():
		inventory.add_item(equipped_weapon_id, 1, false)
	equipped_weapon_id = item_id
	readiness.set_required_ticks(item_db.get_action_ticks(item_id), true)
	# Auto-link arrows from inventory when equipping a bow!
	if item_db.get_category(item_id) == "bow" and equipped_ammo_id.is_empty():
		if inventory.count_item("bronze_arrow", false) > 0:
			equipped_ammo_id = "bronze_arrow"
			equipped_ammo_changed.emit(equipped_ammo_id)
	equipped_weapon_changed.emit(equipped_weapon_id)
	equipment_changed.emit()
	status_notification.emit("Equipped %s" % item_db.get_display_name(item_id), false)
	return true


func unequip_weapon_to_inventory() -> bool:
	if equipped_weapon_id.is_empty():
		return false
	if not inventory.can_add_item(equipped_weapon_id, 1, false):
		status_notification.emit("Inventory is full (28/28)!", true)
		return false
	var old_weapon: String = equipped_weapon_id
	equipped_weapon_id = ""
	inventory.add_item(old_weapon, 1, false)
	readiness.cancel_rhythm_assist()
	equipped_weapon_changed.emit("")
	equipment_changed.emit()
	status_notification.emit("Unequipped %s" % item_db.get_display_name(old_weapon), false)
	return true


func unequip_shield_to_inventory() -> bool:
	if equipped_shield_id.is_empty():
		return false
	if not inventory.can_add_item(equipped_shield_id, 1, false):
		status_notification.emit("Inventory is full (28/28)!", true)
		return false
	var old_sh: String = equipped_shield_id
	equipped_shield_id = ""
	is_shield_raised = false
	inventory.add_item(old_sh, 1, false)
	equipped_shield_changed.emit("")
	equipment_changed.emit()
	status_notification.emit("Unequipped %s" % item_db.get_display_name(old_sh), false)
	return true


func equip_world_display_axe(axe_id: String) -> bool:
	if not item_db.is_axe(axe_id):
		return false
	var req: int = item_db.get_wc_level_req(axe_id)
	var wc_lvl: int = skills.get_level("Woodcutting")
	if wc_lvl < req:
		status_notification.emit(
			"%s requires Woodcutting Lv %d (current Lv %d)." % [item_db.get_display_name(axe_id), req, wc_lvl],
			true
		)
		return false
	if equipped_weapon_id == axe_id:
		status_notification.emit("Already wielding %s." % item_db.get_display_name(axe_id), false)
		return true
	if not equipped_weapon_id.is_empty() and inventory.can_add_item(equipped_weapon_id, 1, false):
		inventory.add_item(equipped_weapon_id, 1, false)
	equipped_weapon_id = axe_id
	readiness.set_required_ticks(item_db.get_action_ticks(axe_id), true)
	equipped_weapon_changed.emit(equipped_weapon_id)
	equipment_changed.emit()
	status_notification.emit("Equipped %s from Bob's rack!" % item_db.get_display_name(axe_id), false)
	return true


func drop_inventory_slot_to_ground(slot_index: int, drop_world_pos: Vector3) -> int:
	var removed: Dictionary = inventory.remove_at_slot(slot_index, 999999)
	if removed.is_empty():
		return -1
	var uid: int = _next_ground_uid
	_next_ground_uid += 1
	var item_id: String = str(removed["item_id"])
	var qty: int = int(removed["quantity"])
	var tile: Vector2i = SimConstants.world_to_tile(drop_world_pos)
	var elev: Dictionary = tile_grid.get_floor_elevation_at(drop_world_pos.x, drop_world_pos.z, player_plane)
	var grounded_pos: Vector3 = Vector3(drop_world_pos.x, float(elev["y"]) + 0.02, drop_world_pos.z)
	_ground_items[uid] = {
		"uid": uid,
		"item_id": item_id,
		"quantity": qty,
		"is_noted": bool(removed["is_noted"]),
		"tile": tile,
		"world_pos": grounded_pos,
	}
	ground_item_spawned.emit(uid, item_id, qty, tile, grounded_pos)
	return uid


func pickup_ground_item(uid: int) -> bool:
	if not _ground_items.has(uid):
		return false
	var rec: Dictionary = _ground_items[uid]
	var item_id: String = str(rec["item_id"])
	var qty: int = int(rec["quantity"])
	var is_noted: bool = bool(rec["is_noted"])
	if not inventory.can_add_item(item_id, qty, is_noted):
		status_notification.emit("Your inventory is too full to pick that up.", true)
		return false
	inventory.add_item(item_id, qty, is_noted)
	_ground_items.erase(uid)
	ground_item_picked_up.emit(uid)
	return true


func report_player_world_position(world_pos: Vector3, plane: int) -> void:
	_latest_world_pos = world_pos
	player_plane = plane
	player_logical_tile = SimConstants.world_to_tile(world_pos)
	if not _pos_initialized:
		_tick_start_world_pos = world_pos
		_pos_initialized = true


func trigger_weapon_special() -> bool:
	if equipped_weapon_id.is_empty():
		return false
	var ok: bool = woodcutting.activate_axe_special(equipped_weapon_id)
	if ok:
		status_notification.emit("Chop chop! (+3 Woodcutting boost active)", false)
	else:
		status_notification.emit("This tool has no special attack.", true)
	return ok


func perform_physical_vr_chop(
	tree_id: String,
	swing_arc_deg: float,
	swing_travel_meters: float
) -> Dictionary:
	var active_axe: String = equipped_weapon_id
	if active_axe.is_empty() or not item_db.is_axe(active_axe):
		active_axe = inventory.find_best_axe_id(skills.get_level("Woodcutting"))
	var cfg: Dictionary = vr_config.get("readiness", {})
	var res: Dictionary = woodcutting.apply_physical_chop(
		tree_id,
		active_axe,
		player_logical_tile,
		swing_arc_deg,
		swing_travel_meters,
		cfg
	)
	if not bool(res.get("ok", false)) or bool(res.get("depleted", false)):
		readiness.cancel_rhythm_assist()
	return res


func perform_physical_vr_mine(
	rock_id: String,
	overhead_arc_deg: float,
	vertical_drop_meters: float
) -> Dictionary:
	var pick_id: String = equipped_weapon_id
	if pick_id.is_empty() or not item_db.is_pickaxe(pick_id):
		if inventory.count_item("bronze_pickaxe", false) > 0:
			pick_id = "bronze_pickaxe"
	return mining.apply_overhead_mine(
		rock_id,
		pick_id,
		player_logical_tile,
		overhead_arc_deg,
		vertical_drop_meters
	)


func perform_physical_melee_strike(
	target_id: String,
	downward_drop_m: float,
	lateral_travel_m: float,
	forward_stab_m: float,
	swing_arc_deg: float,
	world_pos: Vector3
) -> Dictionary:
	var wid: String = equipped_weapon_id if not equipped_weapon_id.is_empty() else "bronze_dagger"
	return combat.resolve_melee_strike(
		target_id, wid, downward_drop_m, lateral_travel_m, forward_stab_m, swing_arc_deg, world_pos
	)


func consume_arrow_for_bow_shot() -> String:
	var ammo: String = equipped_ammo_id if not equipped_ammo_id.is_empty() else "bronze_arrow"
	if inventory.count_item(ammo, false) <= 0:
		status_notification.emit("Out of arrows!", true)
		return ""
	inventory.remove_item(ammo, 1, false)
	return ammo


func receive_monster_attack(attacker_name: String, raw_damage: int) -> Dictionary:
	var res: Dictionary = combat.resolve_incoming_monster_attack(
		attacker_name,
		raw_damage,
		is_shield_raised,
		not equipped_shield_id.is_empty(),
		hitpoints_current
	)
	hitpoints_current = int(res["hp_remaining"])
	if hitpoints_current <= 0:
		hitpoints_current = skills.get_level("Hitpoints")
		player_logical_tile = tile_grid.spawn_tile
		player_plane = 0
		status_notification.emit("Oh dear, you are dead! Respawning in Lumbridge Courtyard.", true)
		player_respawned.emit()
	return res


func _on_readiness_strike_discharged(target_id: String, _was_auto: bool) -> void:
	perform_physical_vr_chop(target_id, 55.0, 0.45)


func _on_chop_blocked(_tree_id: String, reason: String) -> void:
	readiness.cancel_rhythm_assist()
	status_notification.emit(reason, true)


func _on_skill_level_up(skill_name: String, new_level: int) -> void:
	if skill_name == "Hitpoints":
		hitpoints_current = maxi(hitpoints_current, new_level)
	status_notification.emit("Congratulations! Your %s level is now %d." % [skill_name, new_level], false)
	save_game_profile()


func _on_tick_advanced(_tick_number: int) -> void:
	var disp_2d: float = Vector2(
		_latest_world_pos.x - _tick_start_world_pos.x,
		_latest_world_pos.z - _tick_start_world_pos.z
	).length()
	_tick_start_world_pos = _latest_world_pos

	var drain_thresh: float = float(
		vr_config.get("locomotion", {}).get("run_drain_threshold_meters", SimConstants.TILE_SIZE_METERS)
	)
	run_energy.process_tick(
		disp_2d,
		get_total_carried_weight_kg(),
		skills.get_level("Agility"),
		drain_thresh
	)

	player_logical_tile = SimConstants.world_to_tile(_latest_world_pos)
	var osrs_t: Vector2i = SimConstants.local_tile_to_osrs(
		player_logical_tile, tile_grid.osrs_origin, tile_grid.grid_size
	)
	player_tile_committed.emit(player_logical_tile, osrs_t, player_plane)

	woodcutting.on_tick_advanced()
	mining.on_tick_advanced()
	readiness.on_tick_advanced()


func save_game_profile(save_path: String = SaveManager.DEFAULT_SAVE_PATH) -> bool:
	var payload: Dictionary = {
		"version": 2,
		"skills": skills.serialize(),
		"hitpoints_current": hitpoints_current,
		"inventory": inventory.serialize(),
		"equipped_weapon_id": equipped_weapon_id,
		"equipped_shield_id": equipped_shield_id,
		"equipped_ammo_id": equipped_ammo_id,
		"combat_style_index": combat_style_index,
		"run_energy": run_energy.energy,
		"run_enabled": run_energy.run_enabled,
		"logical_tile": [player_logical_tile.x, player_logical_tile.y],
		"plane": player_plane,
		"comfort": {
			"rhythm_assist": readiness.mode == ReadinessController.Mode.RHYTHM_ASSIST,
			"show_true_tile_always": show_true_tile_always,
			"snap_turn_degrees": snap_turn_degrees,
			"smooth_turn_enabled": smooth_turn_enabled,
			"eye_height_offset_y": eye_height_offset_y,
		},
	}
	return SaveManager.save_profile(payload, save_path)


func load_game_profile(save_path: String = SaveManager.DEFAULT_SAVE_PATH) -> bool:
	var data: Dictionary = SaveManager.load_profile(save_path)
	if data.is_empty():
		return false
	if data.has("skills") and typeof(data["skills"]) == TYPE_DICTIONARY:
		skills.deserialize(data["skills"])
	hitpoints_current = int(data.get("hitpoints_current", skills.get_level("Hitpoints")))
	if data.has("inventory") and typeof(data["inventory"]) == TYPE_ARRAY:
		inventory.deserialize(data["inventory"])
	equipped_weapon_id = str(data.get("equipped_weapon_id", ""))
	equipped_shield_id = str(data.get("equipped_shield_id", ""))
	equipped_ammo_id = str(data.get("equipped_ammo_id", ""))
	combat_style_index = int(data.get("combat_style_index", 0))
	run_energy.energy = clampf(float(data.get("run_energy", RunEnergySystem.MAX_ENERGY)), 0.0, RunEnergySystem.MAX_ENERGY)
	run_energy.set_run_enabled(bool(data.get("run_enabled", true)))

	var lt: Array = data.get("logical_tile", [tile_grid.spawn_tile.x, tile_grid.spawn_tile.y])
	if lt.size() >= 2:
		var cand: Vector2i = Vector2i(int(lt[0]), int(lt[1]))
		if tile_grid.is_walkable(cand):
			player_logical_tile = cand
	player_plane = int(data.get("plane", 0))

	var comfort: Dictionary = data.get("comfort", {})
	show_true_tile_always = bool(comfort.get("show_true_tile_always", false))
	snap_turn_degrees = float(comfort.get("snap_turn_degrees", 45.0))
	smooth_turn_enabled = bool(comfort.get("smooth_turn_enabled", false))
	eye_height_offset_y = float(comfort.get("eye_height_offset_y", 0.0))
	equipped_weapon_changed.emit(equipped_weapon_id)
	equipped_shield_changed.emit(equipped_shield_id)
	equipped_ammo_changed.emit(equipped_ammo_id)
	equipment_changed.emit()
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_game_profile()
