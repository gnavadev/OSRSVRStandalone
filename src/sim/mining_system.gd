class_name MiningSystem
extends RefCounted
## VR Overhead-Swing Mining Engine.
## Unlike Woodcutting's side-to-side swing width, Mining measures overhead pitch arc
## and vertical downward drop distance so full overhead pickaxe swings deal up to 2.0x power.

signal rock_struck(rock_id: String, damage: float, overhead_ratio: float, hp_ratio: float, is_overhead: bool)
signal ore_mined(rock_id: String, ore_item_id: String, xp_awarded: float)
signal mine_blocked(rock_id: String, reason: String)
signal rock_depleted(rock_id: String, respawn_ticks: int)
signal rock_respawned(rock_id: String)

var _rocks_cfg: Dictionary = {}
var _rock_instances: Dictionary = {}

var _item_db: ItemDatabase
var _skills: SkillManager
var _inventory: InventoryManager
var _tile_grid: TileGrid
var max_mine_chebyshev: int = 3


func _init(
	item_db: ItemDatabase,
	skills: SkillManager,
	inventory: InventoryManager,
	tile_grid: TileGrid
) -> void:
	_item_db = item_db
	_skills = skills
	_inventory = inventory
	_tile_grid = tile_grid


func load_from_json_file(res_path: String = "res://data/mining_rates.json") -> bool:
	if not FileAccess.file_exists(res_path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(res_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	_rocks_cfg = (parsed as Dictionary).get("rocks", {})
	return not _rocks_cfg.is_empty()


func register_rock(rock_id: String, tier: String, tile: Vector2i, world_pos: Vector3) -> void:
	if not _rocks_cfg.has(tier):
		return
	var rcfg: Dictionary = _rocks_cfg[tier]
	var tough: float = float(rcfg.get("rock_toughness", 65.0))
	_rock_instances[rock_id] = {
		"id": rock_id,
		"tier": tier,
		"tile": tile,
		"world_pos": world_pos,
		"is_depleted": false,
		"rock_toughness": tough,
		"current_hp": tough,
		"remaining_respawn_ticks": 0,
	}


func get_rock_config(tier: String) -> Dictionary:
	return _rocks_cfg.get(tier, {})


func get_rock_instance(rock_id: String) -> Dictionary:
	return _rock_instances.get(rock_id, {})


func get_all_rock_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _rock_instances.keys():
		out.append(str(k))
	return out


func calculate_overhead_width_ratio(
	overhead_arc_deg: float,
	vertical_drop_meters: float,
	max_overhead_arc_deg: float = 100.0,
	max_vertical_drop_m: float = 0.78
) -> float:
	var arc_n: float = clampf(overhead_arc_deg / maxf(1.0, max_overhead_arc_deg), 0.0, 1.0)
	var drop_n: float = clampf(vertical_drop_meters / maxf(0.05, max_vertical_drop_m), 0.0, 1.0)
	return minf(arc_n, drop_n)


func calculate_mining_power(
	pickaxe_id: String,
	overhead_ratio: float,
	mining_level: int
) -> float:
	var base_power: float = _item_db.get_base_cutting_power(pickaxe_id)
	var curve: float = pow(clampf(overhead_ratio, 0.0, 1.0), 1.25)
	var mult: float = lerpf(0.35, 2.00, curve)
	var lvl_mult: float = 1.0 + float(maxi(0, mining_level - 1)) * 0.012
	return base_power * mult * lvl_mult


func apply_overhead_mine(
	rock_id: String,
	pickaxe_id: String,
	player_tile: Vector2i,
	overhead_arc_deg: float,
	vertical_drop_meters: float
) -> Dictionary:
	if not _rock_instances.has(rock_id):
		return {"ok": false, "reason": "Unknown rock."}
	var inst: Dictionary = _rock_instances[rock_id]
	if bool(inst["is_depleted"]):
		mine_blocked.emit(rock_id, "This rock contains no ore right now.")
		return {"ok": false, "reason": "Rock depleted."}
	if not _tile_grid.is_within_chop_range(player_tile, inst["tile"], max_mine_chebyshev):
		mine_blocked.emit(rock_id, "Move closer to mine this rock.")
		return {"ok": false, "reason": "Too far."}
	if pickaxe_id.is_empty() or not _item_db.is_pickaxe(pickaxe_id):
		mine_blocked.emit(rock_id, "You need a pickaxe to mine this rock.")
		return {"ok": false, "reason": "Need pickaxe."}

	var tier: String = str(inst["tier"])
	var rcfg: Dictionary = _rocks_cfg[tier]
	var req: int = int(rcfg.get("mining_level_req", 1))
	var mining_lvl: int = _skills.get_level("Mining")
	if mining_lvl < req:
		var msg: String = "You need a Mining level of %d to mine this rock." % req
		mine_blocked.emit(rock_id, msg)
		return {"ok": false, "reason": msg}

	var ore_id: String = str(rcfg.get("ore_item_id", "copper_ore"))
	if not _inventory.can_add_item(ore_id, 1, false):
		_inventory.inventory_full_blocked.emit(ore_id)
		mine_blocked.emit(rock_id, "Your inventory is too full to hold any more ore.")
		return {"ok": false, "reason": "Inventory full."}

	var ratio: float = calculate_overhead_width_ratio(overhead_arc_deg, vertical_drop_meters)
	var dmg: float = calculate_mining_power(pickaxe_id, ratio, mining_lvl)
	var is_overhead: bool = ratio >= 0.68

	var tough: float = maxf(1.0, float(inst["rock_toughness"]))
	var new_hp: float = float(inst["current_hp"]) - dmg
	inst["current_hp"] = maxf(0.0, new_hp)
	var hp_ratio: float = clampf(float(inst["current_hp"]) / tough, 0.0, 1.0)
	rock_struck.emit(rock_id, dmg, ratio, hp_ratio, is_overhead)

	var mined: bool = false
	var xp: float = 0.0
	if new_hp <= 0.0:
		mined = true
		xp = float(rcfg.get("xp_per_ore", 17.5))
		_inventory.add_item(ore_id, 1, false)
		_skills.add_xp("Mining", xp)
		ore_mined.emit(rock_id, ore_id, xp)

		var resp: int = maxi(1, int(rcfg.get("respawn_ticks", 8)))
		inst["is_depleted"] = true
		inst["remaining_respawn_ticks"] = resp
		rock_depleted.emit(rock_id, resp)

	return {
		"ok": true,
		"damage": dmg,
		"overhead_ratio": ratio,
		"is_overhead": is_overhead,
		"ore_gained": mined,
		"ore_item_id": ore_id,
		"xp_awarded": xp,
		"depleted": bool(inst["is_depleted"]),
	}


func on_tick_advanced() -> void:
	for rid in _rock_instances.keys():
		var inst: Dictionary = _rock_instances[rid]
		if bool(inst["is_depleted"]):
			var rem: int = int(inst["remaining_respawn_ticks"]) - 1
			inst["remaining_respawn_ticks"] = rem
			if rem <= 0:
				inst["is_depleted"] = false
				inst["current_hp"] = float(inst["rock_toughness"])
				rock_respawned.emit(str(rid))
