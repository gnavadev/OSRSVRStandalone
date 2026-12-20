class_name CombatSystem
extends RefCounted
## VR Directional Melee (Crush / Slash / Stab + Stab Length), Ranged Bow Draw,
## and Active Raise-Shield Blocking Engine.

signal melee_hit_landed(target_id: String, damage: int, style: String, power_ratio: float, world_pos: Vector3)
signal ranged_hit_landed(target_id: String, damage: int, draw_ratio: float, world_pos: Vector3)
signal player_blocked_attack(attacker_name: String)
signal player_took_damage(attacker_name: String, damage: int, hp_remaining: int)

var _item_db: ItemDatabase
var _skills: SkillManager


func _init(item_db: ItemDatabase, skills: SkillManager) -> void:
	_item_db = item_db
	_skills = skills


static func classify_melee_style(
	downward_drop_m: float,
	lateral_travel_m: float,
	forward_stab_m: float
) -> String:
	# Forward thrust dominates -> Stab
	if forward_stab_m >= 0.16 and forward_stab_m >= lateral_travel_m * 0.95 and forward_stab_m >= downward_drop_m * 0.95:
		return "stab"
	# Overhead downward swing dominates -> Crush
	if downward_drop_m >= 0.18 and downward_drop_m > lateral_travel_m * 1.15:
		return "crush"
	# Sideways or diagonal swing -> Slash
	return "slash"


func calculate_melee_damage(
	weapon_id: String,
	detected_style: String,
	swing_width_or_stab_ratio: float
) -> int:
	var item: Dictionary = _item_db.get_item(weapon_id)
	var base_dmg: float = float(item.get("base_damage", 3.0))
	var pref_arr: Array = item.get("preferred_styles", ["slash"])
	var style_mult: float = 1.45 if pref_arr.has(detected_style) else 0.78

	var power_curve: float = pow(clampf(swing_width_or_stab_ratio, 0.0, 1.0), 1.15)
	var motion_mult: float = lerpf(0.45, 1.85, power_curve)

	var str_lvl: int = _skills.get_level("Strength")
	var atk_lvl: int = _skills.get_level("Attack")
	var lvl_mult: float = 1.0 + float(str_lvl + atk_lvl - 2) * 0.015

	return maxi(1, roundi(base_dmg * style_mult * motion_mult * lvl_mult))


func resolve_melee_strike(
	target_id: String,
	weapon_id: String,
	downward_drop_m: float,
	lateral_travel_m: float,
	forward_stab_m: float,
	swing_arc_deg: float,
	world_pos: Vector3
) -> Dictionary:
	var style: String = classify_melee_style(downward_drop_m, lateral_travel_m, forward_stab_m)
	var ratio: float = 0.0
	if style == "stab":
		# Stab scales directly with how long the forward thrust is (0.15m .. 0.70m)!
		ratio = clampf((forward_stab_m - 0.10) / 0.60, 0.0, 1.0)
	elif style == "crush":
		ratio = minf(clampf(swing_arc_deg / 100.0, 0.0, 1.0), clampf(downward_drop_m / 0.75, 0.0, 1.0))
	else:
		ratio = minf(clampf(swing_arc_deg / 100.0, 0.0, 1.0), clampf(lateral_travel_m / 0.75, 0.0, 1.0))

	var dmg: int = calculate_melee_damage(weapon_id, style, ratio)

	# Award exact OSRS 4x combat XP + 1.33x Hitpoints XP
	if style == "stab":
		_skills.add_xp("Attack", float(dmg) * 4.0)
	else:
		_skills.add_xp("Strength", float(dmg) * 4.0)
	_skills.add_xp("Hitpoints", float(dmg) * 1.33)

	melee_hit_landed.emit(target_id, dmg, style, ratio, world_pos)
	return {
		"damage": dmg,
		"style": style,
		"power_ratio": ratio,
	}


func resolve_ranged_hit(
	target_id: String,
	bow_id: String,
	ammo_id: String,
	draw_ratio: float,
	world_pos: Vector3
) -> Dictionary:
	var bow: Dictionary = _item_db.get_item(bow_id)
	var ammo: Dictionary = _item_db.get_item(ammo_id)
	var base_dmg: float = float(bow.get("ranged_base_damage", 6.0)) + float(ammo.get("ranged_strength", 4)) * 0.25
	var draw_mult: float = lerpf(0.35, 1.80, clampf(draw_ratio, 0.0, 1.0))
	var rng_lvl: int = _skills.get_level("Ranged")
	var lvl_mult: float = 1.0 + float(maxi(0, rng_lvl - 1)) * 0.02
	var dmg: int = maxi(1, roundi(base_dmg * draw_mult * lvl_mult))

	_skills.add_xp("Ranged", float(dmg) * 4.0)
	_skills.add_xp("Hitpoints", float(dmg) * 1.33)
	ranged_hit_landed.emit(target_id, dmg, draw_ratio, world_pos)
	return {"damage": dmg, "draw_ratio": draw_ratio}


func resolve_incoming_monster_attack(
	attacker_name: String,
	raw_damage: int,
	is_shield_raised: bool,
	has_shield_equipped: bool,
	current_hp: int
) -> Dictionary:
	if has_shield_equipped and is_shield_raised:
		_skills.add_xp("Defence", 12.0)
		player_blocked_attack.emit(attacker_name)
		return {"blocked": true, "damage_taken": 0, "hp_remaining": current_hp}

	var next_hp: int = maxi(0, current_hp - raw_damage)
	player_took_damage.emit(attacker_name, raw_damage, next_hp)
	return {"blocked": false, "damage_taken": raw_damage, "hp_remaining": next_hp}
