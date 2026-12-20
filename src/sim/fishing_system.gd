class_name FishingSystem
extends RefCounted
## VR Motion Fishing System supporting:
##  - Small Fishing Net: hold BOTH triggers -> throw forward & release -> splash audio bite ->
##    hold 1 or 2 triggers & pull back to catch Raw Shrimps.
##  - Fishing Rod: hold RIGHT trigger -> swing forward & release mid-swing -> splash audio bite ->
##    hold RIGHT trigger & yank upward to catch Raw Sardine / Raw Trout.

enum State {
	IDLE,
	CAST_WAITING,
	BITE_READY,
}

signal cast_landed(spot_id: String, tool_id: String, water_pos: Vector3)
signal fish_bite_cue(spot_id: String, tool_id: String, water_pos: Vector3)
signal fish_caught(spot_id: String, fish_id: String, xp_awarded: float, water_pos: Vector3)
signal fish_escaped(spot_id: String, reason: String)

var state: State = State.IDLE
var active_spot_id: String = ""
var active_tool_id: String = ""
var active_water_pos: Vector3 = Vector3.ZERO

var _wait_timer: float = 0.0
var _bite_window_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _item_db: ItemDatabase
var _skills: SkillManager
var _inventory: InventoryManager


func _init(item_db: ItemDatabase, skills: SkillManager, inventory: InventoryManager) -> void:
	_item_db = item_db
	_skills = skills
	_inventory = inventory
	_rng.randomize()


func start_cast(spot_id: String, tool_id: String, water_pos: Vector3) -> bool:
	var cat: String = _item_db.get_category(tool_id)
	if cat != "fishing_net" and cat != "fishing_rod":
		return false
	if _inventory.is_full():
		fish_escaped.emit(spot_id, "Your inventory is too full to hold any more fish.")
		return false

	state = State.CAST_WAITING
	active_spot_id = spot_id
	active_tool_id = tool_id
	active_water_pos = water_pos
	_wait_timer = _rng.randf_range(2.0, 3.8)
	_bite_window_timer = 0.0
	cast_landed.emit(spot_id, tool_id, water_pos)
	return true


func process_delta(delta: float) -> void:
	if state == State.CAST_WAITING:
		_wait_timer -= delta
		if _wait_timer <= 0.0:
			state = State.BITE_READY
			_bite_window_timer = 4.2
			fish_bite_cue.emit(active_spot_id, active_tool_id, active_water_pos)
	elif state == State.BITE_READY:
		_bite_window_timer -= delta
		if _bite_window_timer <= 0.0:
			var sid: String = active_spot_id
			cancel_cast()
			fish_escaped.emit(sid, "The fish got away! Pull when you hear the splash.")


func attempt_haul(tool_id: String) -> Dictionary:
	if state == State.IDLE:
		return {"ok": false, "caught": false, "reason": "Nothing cast."}
	if state == State.CAST_WAITING:
		var sid_early: String = active_spot_id
		cancel_cast()
		fish_escaped.emit(sid_early, "Pulled too early! Wait for the splash sound cue.")
		return {"ok": false, "caught": false, "reason": "Too early."}

	var cat: String = _item_db.get_category(tool_id)
	var fish_id: String = "raw_shrimps"
	var xp: float = 10.0
	if cat == "fishing_rod":
		if _skills.get_level("Fishing") >= 20:
			fish_id = "raw_trout"
			xp = 50.0
		else:
			fish_id = "raw_sardine"
			xp = 20.0
		if _inventory.count_item("fishing_bait", false) > 0:
			_inventory.remove_item("fishing_bait", 1, false)

	var spot_id: String = active_spot_id
	var wpos: Vector3 = active_water_pos
	cancel_cast()

	if not _inventory.can_add_item(fish_id, 1, false):
		fish_escaped.emit(spot_id, "Your inventory is too full to hold any more fish.")
		return {"ok": false, "caught": false, "reason": "Inventory full."}

	_inventory.add_item(fish_id, 1, false)
	_skills.add_xp("Fishing", xp)
	fish_caught.emit(spot_id, fish_id, xp, wpos)
	return {
		"ok": true,
		"caught": true,
		"fish_id": fish_id,
		"xp_awarded": xp,
	}


func cancel_cast() -> void:
	state = State.IDLE
	active_spot_id = ""
	active_tool_id = ""
	_wait_timer = 0.0
	_bite_window_timer = 0.0
