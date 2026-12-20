class_name WoodcuttingSystem
extends RefCounted
## Post-June 2023 Forestry-era OSRS Woodcutting engine.
## Uses externalized /256 linear interpolation tables from res://data/woodcutting_rates.json
## and deterministic Forestry despawn/regeneration/respawn tick timers.

signal tree_struck(tree_id: String, damage: float, width_ratio: float, hp_ratio: float, is_wide_swing: bool)
signal log_chopped(tree_id: String, log_item_id: String, xp_awarded: float)
signal chop_missed(tree_id: String, hit_chance: float)
signal chop_blocked(tree_id: String, reason: String)
signal tree_depleted(tree_id: String, respawn_ticks: int)
signal tree_respawned(tree_id: String)
signal special_boost_changed(boost_levels: int, ticks_remaining: int)

var _trees_cfg: Dictionary = {}
var _modifiers_cfg: Dictionary = {}
var _tree_instances: Dictionary = {}

var _item_db: ItemDatabase
var _skills: SkillManager
var _inventory: InventoryManager
var _tile_grid: TileGrid

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var max_chop_chebyshev: int = 2
var in_woodcutting_guild: bool = false
var wearing_lumberjack_outfit: bool = false
var special_boost_levels: int = 0
var special_boost_ticks_left: int = 0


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
	rng.randomize()


func load_from_json_file(res_path: String = "res://data/woodcutting_rates.json") -> bool:
	if not FileAccess.file_exists(res_path):
		push_error("WoodcuttingSystem: missing %s" % res_path)
		return false
	var raw: String = FileAccess.get_file_as_string(res_path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("WoodcuttingSystem: invalid JSON in %s" % res_path)
		return false
	load_from_dict(parsed as Dictionary)
	return true


func load_from_dict(data: Dictionary) -> void:
	_modifiers_cfg = data.get("modifiers", {})
	_trees_cfg = data.get("trees", {})


func register_trees_from_map(trees_arr: Array) -> void:
	_tree_instances.clear()
	for entry_var in trees_arr:
		var entry: Dictionary = entry_var
		var tid: String = str(entry.get("id", ""))
		var tier: String = str(entry.get("tier", "normal"))
		if tid.is_empty() or not _trees_cfg.has(tier):
			continue
		var t_arr: Array = entry.get("tile", [0, 0])
		var wp_arr: Array = entry.get("world_pos", [0.0, 0.0, 0.0])
		var tier_cfg: Dictionary = _trees_cfg[tier]
		var max_despawn: int = int(tier_cfg.get("despawn_ticks", 0))
		var toughness: float = float(tier_cfg.get("log_toughness", 60.0))
		var max_logs: int = maxi(1, int(tier_cfg.get("logs_before_deplete", 1)))
		_tree_instances[tid] = {
			"id": tid,
			"tier": tier,
			"tile": Vector2i(int(t_arr[0]), int(t_arr[1])),
			"world_pos": Vector3(float(wp_arr[0]), float(wp_arr[1]), float(wp_arr[2])),
			"is_depleted": false,
			"timer_active": false,
			"max_despawn_ticks": max_despawn,
			"remaining_despawn_ticks": max_despawn,
			"remaining_respawn_ticks": 0,
			"log_toughness": toughness,
			"current_log_hp": toughness,
			"max_logs": max_logs,
			"logs_remaining": max_logs,
			"ticks_since_attempt": 999,
			"explicit_chopper_override": -1, # -1 = auto via ticks_since_attempt, 0 = idle, 1 = active
			"extra_group_choppers": 0,
		}


func get_tree_config(tier: String) -> Dictionary:
	return _trees_cfg.get(tier, {})


func get_tree_instance(tree_id: String) -> Dictionary:
	return _tree_instances.get(tree_id, {})


func get_all_tree_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _tree_instances.keys():
		out.append(str(k))
	return out


func set_tree_actively_chopped(tree_id: String, active: bool) -> void:
	if _tree_instances.has(tree_id):
		_tree_instances[tree_id]["explicit_chopper_override"] = 1 if active else 0


func set_group_extra_choppers(tree_id: String, extra_players: int) -> void:
	if _tree_instances.has(tree_id):
		var cap: int = int(_modifiers_cfg.get("forestry_max_group_boost", 10))
		_tree_instances[tree_id]["extra_group_choppers"] = clampi(extra_players, 0, cap)


func activate_axe_special(axe_id: String) -> bool:
	if not _item_db.is_axe(axe_id):
		return false
	var item: Dictionary = _item_db.get_item(axe_id)
	var boost: int = int(item.get("special_wc_boost", 0))
	var dur: int = int(item.get("special_duration_ticks", 0))
	if boost <= 0 or dur <= 0:
		return false
	var base_wc: int = _skills.get_level("Woodcutting")
	if base_wc < _item_db.get_wc_level_req(axe_id):
		return false
	special_boost_levels = boost
	special_boost_ticks_left = dur
	special_boost_changed.emit(special_boost_levels, special_boost_ticks_left)
	return true


func get_effective_wc_level(tree_id: String = "") -> int:
	var base_lvl: int = _skills.get_level("Woodcutting")
	var boost: int = 0
	if special_boost_ticks_left > 0:
		boost += special_boost_levels
	if in_woodcutting_guild:
		boost += int(_modifiers_cfg.get("woodcutting_guild_boost", 7))
	if not tree_id.is_empty() and _tree_instances.has(tree_id):
		var cap: int = int(_modifiers_cfg.get("forestry_max_group_boost", 10))
		boost += clampi(int(_tree_instances[tree_id]["extra_group_choppers"]), 0, cap)
	return maxi(1, base_lvl + boost)


func calculate_swing_width_ratio(
	swing_arc_deg: float,
	swing_travel_meters: float,
	max_wide_arc_deg: float = 105.0,
	max_wide_travel_meters: float = 0.85
) -> float:
	var arc_norm: float = clampf(swing_arc_deg / maxf(1.0, max_wide_arc_deg), 0.0, 1.0)
	var travel_norm: float = clampf(swing_travel_meters / maxf(0.05, max_wide_travel_meters), 0.0, 1.0)
	# Min of angular sweep & spatial travel prevents narrow wrist-flick cheesing!
	return minf(arc_norm, travel_norm)


func calculate_cutting_power(
	axe_id: String,
	swing_width_ratio: float,
	effective_wc_level: int,
	min_width_mult: float = 0.40,
	max_width_mult: float = 2.00
) -> float:
	var base_power: float = _item_db.get_base_cutting_power(axe_id)
	var width_curve: float = pow(clampf(swing_width_ratio, 0.0, 1.0), 1.25)
	var width_mult: float = lerpf(min_width_mult, max_width_mult, width_curve)
	var level_mult: float = 1.0 + float(maxi(0, effective_wc_level - 1)) * 0.012
	return base_power * width_mult * level_mult


func apply_physical_chop(
	tree_id: String,
	axe_id: String,
	player_tile: Vector2i,
	swing_arc_deg: float,
	swing_travel_meters: float,
	cfg: Dictionary = {}
) -> Dictionary:
	var check: Dictionary = validate_can_chop(tree_id, axe_id, player_tile)
	if not bool(check["ok"]):
		var reason: String = str(check["reason"])
		chop_blocked.emit(tree_id, reason)
		return {"ok": false, "log_gained": false, "reason": reason}

	var inst: Dictionary = _tree_instances[tree_id]
	inst["ticks_since_attempt"] = 0

	var max_arc: float = float(cfg.get("max_wide_arc_deg", 105.0))
	var max_travel: float = float(cfg.get("max_wide_travel_meters", 0.85))
	var min_mult: float = float(cfg.get("min_width_multiplier", 0.40))
	var max_mult: float = float(cfg.get("max_width_multiplier", 2.00))
	var wide_thresh: float = float(cfg.get("wide_swing_threshold", 0.72))

	var width_ratio: float = calculate_swing_width_ratio(
		swing_arc_deg, swing_travel_meters, max_arc, max_travel
	)
	var eff_lvl: int = get_effective_wc_level(tree_id)
	var damage: float = calculate_cutting_power(axe_id, width_ratio, eff_lvl, min_mult, max_mult)
	var is_wide: bool = width_ratio >= wide_thresh

	var toughness: float = maxf(1.0, float(inst.get("log_toughness", 60.0)))
	var new_hp: float = float(inst.get("current_log_hp", toughness)) - damage
	inst["current_log_hp"] = maxf(0.0, new_hp)

	var hp_ratio: float = clampf(float(inst["current_log_hp"]) / toughness, 0.0, 1.0)
	tree_struck.emit(tree_id, damage, width_ratio, hp_ratio, is_wide)

	var tier: String = str(inst["tier"])
	var tcfg: Dictionary = _trees_cfg[tier]
	var log_gained: bool = false
	var xp_awarded: float = 0.0
	var log_item_id: String = str(tcfg.get("log_item_id", "logs"))

	if new_hp <= 0.0:
		log_gained = true
		var base_xp: float = float(tcfg.get("xp_per_log", 25.0))
		var xp_mult: float = (
			float(_modifiers_cfg.get("lumberjack_xp_multiplier", 1.025))
			if wearing_lumberjack_outfit
			else 1.0
		)
		xp_awarded = base_xp * xp_mult
		_inventory.add_item(log_item_id, 1, false)
		_skills.add_xp("Woodcutting", xp_awarded)
		log_chopped.emit(tree_id, log_item_id, xp_awarded)

		var rem_logs: int = int(inst.get("logs_remaining", 1)) - 1
		inst["logs_remaining"] = rem_logs
		if rem_logs <= 0:
			var respawn_ticks: int = maxi(1, int(tcfg.get("respawn_ticks", 10)))
			_deplete_tree(inst, respawn_ticks)
		else:
			inst["current_log_hp"] = toughness

	return {
		"ok": true,
		"damage": damage,
		"width_ratio": width_ratio,
		"is_wide_swing": is_wide,
		"hp_ratio": hp_ratio,
		"log_gained": log_gained,
		"log_item_id": log_item_id,
		"xp_awarded": xp_awarded,
		"depleted": bool(inst["is_depleted"]),
	}


func calculate_chop_chance(tree_tier: String, axe_id: String, effective_wc_level: int) -> float:
	if not _trees_cfg.has(tree_tier):
		return 0.0
	var tcfg: Dictionary = _trees_cfg[tree_tier]
	var rates: Dictionary = tcfg.get("rates", {})
	if not rates.has(axe_id):
		return 0.0
	var pair: Dictionary = rates[axe_id]
	var low: int = int(pair.get("low", 0))
	var high: int = int(pair.get("high", 0))
	var eff: int = maxi(1, effective_wc_level)
	var numer: float = float(low) * float(99 - eff) + float(high) * float(eff - 1)
	var threshold: int = floori(numer / 98.0) + 1
	return clampf(float(threshold) / 256.0, 0.0, 1.0)


func validate_can_chop(tree_id: String, axe_id: String, player_tile: Vector2i) -> Dictionary:
	if not _tree_instances.has(tree_id):
		return {"ok": false, "reason": "Unknown tree."}
	var inst: Dictionary = _tree_instances[tree_id]
	if bool(inst["is_depleted"]):
		return {"ok": false, "reason": "This tree has already been felled."}

	var tree_tile: Vector2i = inst["tile"]
	if not _tile_grid.is_within_chop_range(player_tile, tree_tile, max_chop_chebyshev):
		return {"ok": false, "reason": "Move closer to chop this tree."}

	if axe_id.is_empty() or not _item_db.is_axe(axe_id):
		return {"ok": false, "reason": "You need an axe to chop down this tree."}

	var base_wc: int = _skills.get_level("Woodcutting")
	var axe_req: int = _item_db.get_wc_level_req(axe_id)
	if base_wc < axe_req:
		return {
			"ok": false,
			"reason": "You need a Woodcutting level of %d to use this axe." % axe_req,
		}

	var tier: String = str(inst["tier"])
	var tcfg: Dictionary = _trees_cfg[tier]
	var tree_req: int = int(tcfg.get("wc_level_req", 1))
	if base_wc < tree_req:
		return {
			"ok": false,
			"reason": "You need a Woodcutting level of %d to chop down this tree." % tree_req,
		}

	var log_id: String = str(tcfg.get("log_item_id", "logs"))
	if not _inventory.can_add_item(log_id, 1, false):
		_inventory.inventory_full_blocked.emit(log_id)
		return {
			"ok": false,
			"reason": "Your inventory is too full to hold any more logs.",
		}

	return {"ok": true, "reason": ""}


func attempt_chop(tree_id: String, axe_id: String, player_tile: Vector2i) -> Dictionary:
	var check: Dictionary = validate_can_chop(tree_id, axe_id, player_tile)
	if not bool(check["ok"]):
		var reason: String = str(check["reason"])
		chop_blocked.emit(tree_id, reason)
		return {"ok": false, "log_gained": false, "reason": reason}

	var inst: Dictionary = _tree_instances[tree_id]
	inst["ticks_since_attempt"] = 0

	var tier: String = str(inst["tier"])
	var tcfg: Dictionary = _trees_cfg[tier]
	var eff_lvl: int = get_effective_wc_level(tree_id)
	var chance: float = calculate_chop_chance(tier, axe_id, eff_lvl)

	var roll: float = rng.randf()
	if roll >= chance:
		chop_missed.emit(tree_id, chance)
		return {
			"ok": true,
			"log_gained": false,
			"chance": chance,
			"roll": roll,
		}

	# Successful log cut!
	var log_item_id: String = str(tcfg.get("log_item_id", "logs"))
	var base_xp: float = float(tcfg.get("xp_per_log", 25.0))
	var xp_mult: float = float(_modifiers_cfg.get("lumberjack_xp_multiplier", 1.025)) if wearing_lumberjack_outfit else 1.0
	var xp_awarded: float = base_xp * xp_mult

	_inventory.add_item(log_item_id, 1, false)
	_skills.add_xp("Woodcutting", xp_awarded)
	log_chopped.emit(tree_id, log_item_id, xp_awarded)

	var single_deplete: bool = bool(tcfg.get("single_log_deplete", false))
	var respawn_ticks: int = maxi(1, int(tcfg.get("respawn_ticks", 10)))

	if single_deplete:
		_deplete_tree(inst, respawn_ticks)
	else:
		# Forestry despawn timer model:
		# Starts counting down on FIRST log; once timer == 0, tree stays standing
		# until the NEXT successful log roll, which depletes it.
		if not bool(inst["timer_active"]):
			inst["timer_active"] = true
			inst["remaining_despawn_ticks"] = int(inst["max_despawn_ticks"])
		elif int(inst["remaining_despawn_ticks"]) <= 0:
			_deplete_tree(inst, respawn_ticks)

	return {
		"ok": true,
		"log_gained": true,
		"log_item_id": log_item_id,
		"xp_awarded": xp_awarded,
		"chance": chance,
		"depleted": bool(inst["is_depleted"]),
	}


func _deplete_tree(inst: Dictionary, respawn_ticks: int) -> void:
	inst["is_depleted"] = true
	inst["timer_active"] = false
	inst["remaining_respawn_ticks"] = respawn_ticks
	_tile_grid.set_dynamic_blocked(inst["tile"], false)
	tree_depleted.emit(str(inst["id"]), respawn_ticks)


func on_tick_advanced() -> void:
	if special_boost_ticks_left > 0:
		special_boost_ticks_left -= 1
		if special_boost_ticks_left <= 0:
			special_boost_levels = 0
		special_boost_changed.emit(special_boost_levels, special_boost_ticks_left)

	for tid in _tree_instances.keys():
		var inst: Dictionary = _tree_instances[tid]
		if bool(inst["is_depleted"]):
			var rem_resp: int = int(inst["remaining_respawn_ticks"]) - 1
			inst["remaining_respawn_ticks"] = rem_resp
			if rem_resp <= 0:
				inst["is_depleted"] = false
				inst["timer_active"] = false
				inst["remaining_despawn_ticks"] = int(inst["max_despawn_ticks"])
				inst["current_log_hp"] = float(inst.get("log_toughness", 60.0))
				inst["logs_remaining"] = int(inst.get("max_logs", 1))
				inst["ticks_since_attempt"] = 999
				tree_respawned.emit(str(tid))
			continue

		var since: int = int(inst["ticks_since_attempt"]) + 1
		inst["ticks_since_attempt"] = since

		if bool(inst["timer_active"]):
			var override_mode: int = int(inst["explicit_chopper_override"])
			var is_being_chopped: bool = (since <= 5) if override_mode == -1 else (override_mode == 1)
			var cur_t: int = int(inst["remaining_despawn_ticks"])
			var max_t: int = int(inst["max_despawn_ticks"])
			if is_being_chopped:
				inst["remaining_despawn_ticks"] = maxi(0, cur_t - 1)
			else:
				var next_t: int = mini(max_t, cur_t + 1)
				inst["remaining_despawn_ticks"] = next_t
				if next_t >= max_t:
					inst["timer_active"] = false
