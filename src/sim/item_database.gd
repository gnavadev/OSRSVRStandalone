class_name ItemDatabase
extends RefCounted
## Data-driven OSRS item registry loaded from res://data/items.json.
## Separates wc_level_req from attack_level_req so players can chop with axes
## above their combat Attack level.

var _items: Dictionary = {}


func load_from_json_file(res_path: String = "res://data/items.json") -> bool:
	if not FileAccess.file_exists(res_path):
		push_error("ItemDatabase: missing %s" % res_path)
		return false
	var raw: String = FileAccess.get_file_as_string(res_path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ItemDatabase: invalid JSON in %s" % res_path)
		return false
	var root: Dictionary = parsed as Dictionary
	_items = root.get("items", {})
	return not _items.is_empty()


func load_from_dict(items_dict: Dictionary) -> void:
	_items = items_dict.duplicate(true)


func has_item(item_id: String) -> bool:
	return _items.has(item_id)


func get_item(item_id: String) -> Dictionary:
	return _items.get(item_id, {})


func get_display_name(item_id: String) -> String:
	var item: Dictionary = get_item(item_id)
	return str(item.get("display_name", item_id))


func is_stackable(item_id: String, is_noted: bool = false) -> bool:
	if is_noted:
		return true
	var item: Dictionary = get_item(item_id)
	return bool(item.get("stackable", false))


func get_weight_kg(item_id: String, is_noted: bool = false) -> float:
	if is_noted:
		return 0.0
	var item: Dictionary = get_item(item_id)
	return float(item.get("weight_kg", 0.0))


func get_category(item_id: String) -> String:
	var item: Dictionary = get_item(item_id)
	return str(item.get("category", ""))


func get_equip_slot(item_id: String) -> String:
	var item: Dictionary = get_item(item_id)
	return str(item.get("equip_slot", ""))


func is_two_handed(item_id: String) -> bool:
	var item: Dictionary = get_item(item_id)
	return bool(item.get("two_handed", false))


func is_axe(item_id: String) -> bool:
	return get_category(item_id) == "axe"


func is_pickaxe(item_id: String) -> bool:
	return get_category(item_id) == "pickaxe"


func is_wieldable(item_id: String) -> bool:
	return not get_equip_slot(item_id).is_empty()


func get_wc_level_req(item_id: String) -> int:
	var item: Dictionary = get_item(item_id)
	return int(item.get("wc_level_req", 1))


func get_attack_level_req(item_id: String) -> int:
	var item: Dictionary = get_item(item_id)
	return int(item.get("attack_level_req", 1))


func get_action_ticks(item_id: String) -> int:
	var item: Dictionary = get_item(item_id)
	return maxi(1, int(item.get("action_ticks", 4)))


func get_base_cutting_power(item_id: String) -> float:
	var item: Dictionary = get_item(item_id)
	return float(item.get("base_cutting_power", 12.0))


func get_mesh_path(item_id: String) -> String:
	var item: Dictionary = get_item(item_id)
	return str(item.get("mesh_path", ""))


func get_held_mesh_path(item_id: String) -> String:
	var item: Dictionary = get_item(item_id)
	var held_candidate: String = "res://private_assets/osrs/items/held_%s.glb" % item_id
	if FileAccess.file_exists(held_candidate) or ResourceLoader.exists(held_candidate):
		return held_candidate
	return str(item.get("mesh_path", ""))
