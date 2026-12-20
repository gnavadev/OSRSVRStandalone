class_name SkillManager
extends RefCounted
## Exact OSRS Skill Progression and Levels 1-99 XP Curve.
## Tracks floating-point XP internally (for 37.5 Oak / 67.5 Willow / 1.33 HP splits)
## and displays floored integers in UI.

const SKILLS: Array[String] = [
	"Woodcutting",
	"Mining",
	"Fishing",
	"Attack",
	"Strength",
	"Defence",
	"Ranged",
	"Hitpoints",
	"Agility",
]
const MAX_LEVEL: int = 99
const MAX_XP: float = 200000000.0

signal xp_gained(skill_name: String, amount: float, total_xp: float)
signal level_up(skill_name: String, new_level: int)

var _xp_table: PackedInt32Array = PackedInt32Array()
var _skill_xp: Dictionary = {}


func _init() -> void:
	_precompute_xp_table()
	reset_fresh_profile()


func _precompute_xp_table() -> void:
	_xp_table.resize(MAX_LEVEL + 1)
	_xp_table[0] = 0
	_xp_table[1] = 0
	var points_accum: int = 0
	for lvl in range(1, MAX_LEVEL):
		var term: int = floori(float(lvl) + 300.0 * pow(2.0, float(lvl) / 7.0))
		points_accum += term
		_xp_table[lvl + 1] = floori(float(points_accum) / 4.0)


func reset_fresh_profile() -> void:
	_skill_xp.clear()
	for s in SKILLS:
		_skill_xp[s] = 0.0
	# Fresh OSRS accounts begin at Hitpoints Level 10 (1,154 XP)
	_skill_xp["Hitpoints"] = float(_xp_table[10])


func get_xp_for_level(level: int) -> int:
	var clamped: int = clampi(level, 1, MAX_LEVEL)
	return _xp_table[clamped]


func get_xp(skill_name: String) -> float:
	return float(_skill_xp.get(skill_name, 0.0))


func get_display_xp(skill_name: String) -> int:
	return floori(get_xp(skill_name))


func get_level(skill_name: String) -> int:
	var xp_int: int = floori(get_xp(skill_name))
	var low: int = 1
	var high: int = MAX_LEVEL
	while low < high:
		var mid: int = (low + high + 1) >> 1
		if _xp_table[mid] <= xp_int:
			low = mid
		else:
			high = mid - 1
	return low


func get_xp_to_next_level(skill_name: String) -> int:
	var lvl: int = get_level(skill_name)
	if lvl >= MAX_LEVEL:
		return 0
	return maxi(0, _xp_table[lvl + 1] - get_display_xp(skill_name))


func get_level_progress_ratio(skill_name: String) -> float:
	var lvl: int = get_level(skill_name)
	if lvl >= MAX_LEVEL:
		return 1.0
	var base_xp: float = float(_xp_table[lvl])
	var next_xp: float = float(_xp_table[lvl + 1])
	var span: float = maxf(1.0, next_xp - base_xp)
	return clampf((get_xp(skill_name) - base_xp) / span, 0.0, 1.0)


func add_xp(skill_name: String, amount: float) -> int:
	if amount <= 0.0 or not _skill_xp.has(skill_name):
		return get_level(skill_name)
	var old_level: int = get_level(skill_name)
	var new_xp: float = minf(MAX_XP, float(_skill_xp[skill_name]) + amount)
	_skill_xp[skill_name] = new_xp
	var new_level: int = get_level(skill_name)
	xp_gained.emit(skill_name, amount, new_xp)
	if new_level > old_level:
		level_up.emit(skill_name, new_level)
	return new_level


func set_xp_direct(skill_name: String, xp_value: float) -> void:
	if _skill_xp.has(skill_name):
		_skill_xp[skill_name] = clampf(xp_value, 0.0, MAX_XP)


func serialize() -> Dictionary:
	return _skill_xp.duplicate()


func deserialize(data: Dictionary) -> void:
	for s in SKILLS:
		if data.has(s):
			_skill_xp[s] = clampf(float(data[s]), 0.0, MAX_XP)
