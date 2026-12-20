class_name InventoryManager
extends RefCounted
## Classic OSRS 28-slot Inventory supporting non-stackable items, stackable items,
## noted items, weight summation, and physical satchel slot manipulation.

const DEFAULT_MAX_SLOTS: int = 28

signal inventory_changed()
signal item_added(item_id: String, quantity: int, slot_index: int)
signal item_removed(item_id: String, quantity: int, slot_index: int)
signal inventory_full_blocked(item_id: String)

var max_slots: int = DEFAULT_MAX_SLOTS
var _slots: Array[Dictionary] = []
var _item_db: ItemDatabase


func _init(item_db: ItemDatabase, slot_count: int = DEFAULT_MAX_SLOTS) -> void:
	_item_db = item_db
	max_slots = maxi(1, slot_count)
	clear()


func clear() -> void:
	_slots.clear()
	for _i in range(max_slots):
		_slots.append({})
	inventory_changed.emit()


func get_slot(slot_index: int) -> Dictionary:
	if slot_index < 0 or slot_index >= max_slots:
		return {}
	return _slots[slot_index]


func is_slot_empty(slot_index: int) -> bool:
	return get_slot(slot_index).is_empty()


func get_used_slot_count() -> int:
	var count: int = 0
	for s in _slots:
		if not s.is_empty():
			count += 1
	return count


func get_free_slot_count() -> int:
	return max_slots - get_used_slot_count()


func is_full() -> bool:
	return get_free_slot_count() <= 0


func find_item_slot(item_id: String, is_noted: bool = false) -> int:
	for i in range(max_slots):
		var s: Dictionary = _slots[i]
		if not s.is_empty() and str(s["item_id"]) == item_id and bool(s["is_noted"]) == is_noted:
			return i
	return -1


func find_best_axe_id(wc_level: int) -> String:
	var best_id: String = ""
	var best_req: int = -1
	for s in _slots:
		if s.is_empty() or bool(s.get("is_noted", false)):
			continue
		var iid: String = str(s["item_id"])
		if _item_db.is_axe(iid):
			var req: int = _item_db.get_wc_level_req(iid)
			if req <= wc_level and req >= best_req:
				best_req = req
				best_id = iid
	return best_id


func can_add_item(item_id: String, quantity: int = 1, is_noted: bool = false) -> bool:
	if quantity <= 0 or not _item_db.has_item(item_id):
		return false
	if _item_db.is_stackable(item_id, is_noted):
		if find_item_slot(item_id, is_noted) != -1:
			return true
		return get_free_slot_count() >= 1
	return get_free_slot_count() >= quantity


func add_item(item_id: String, quantity: int = 1, is_noted: bool = false) -> int:
	if quantity <= 0 or not _item_db.has_item(item_id):
		return 0

	if _item_db.is_stackable(item_id, is_noted):
		var existing_idx: int = find_item_slot(item_id, is_noted)
		if existing_idx != -1:
			_slots[existing_idx]["quantity"] = int(_slots[existing_idx]["quantity"]) + quantity
			item_added.emit(item_id, quantity, existing_idx)
			inventory_changed.emit()
			return quantity
		var free_idx: int = _first_empty_slot()
		if free_idx == -1:
			inventory_full_blocked.emit(item_id)
			return 0
		_slots[free_idx] = {
			"item_id": item_id,
			"quantity": quantity,
			"is_noted": is_noted,
		}
		item_added.emit(item_id, quantity, free_idx)
		inventory_changed.emit()
		return quantity

	# Non-stackable: 1 slot per unit
	var added: int = 0
	for _q in range(quantity):
		var free_idx: int = _first_empty_slot()
		if free_idx == -1:
			if added == 0:
				inventory_full_blocked.emit(item_id)
			break
		_slots[free_idx] = {
			"item_id": item_id,
			"quantity": 1,
			"is_noted": false,
		}
		added += 1
		item_added.emit(item_id, 1, free_idx)

	if added > 0:
		inventory_changed.emit()
	return added


func remove_at_slot(slot_index: int, quantity: int = 1) -> Dictionary:
	if slot_index < 0 or slot_index >= max_slots or quantity <= 0:
		return {}
	var s: Dictionary = _slots[slot_index]
	if s.is_empty():
		return {}
	var item_id: String = str(s["item_id"])
	var is_noted: bool = bool(s["is_noted"])
	var cur_qty: int = int(s["quantity"])
	var removed_qty: int = mini(cur_qty, quantity)
	if removed_qty >= cur_qty:
		_slots[slot_index] = {}
	else:
		_slots[slot_index]["quantity"] = cur_qty - removed_qty
	item_removed.emit(item_id, removed_qty, slot_index)
	inventory_changed.emit()
	return {
		"item_id": item_id,
		"quantity": removed_qty,
		"is_noted": is_noted,
	}


func remove_item(item_id: String, quantity: int = 1, is_noted: bool = false) -> int:
	var remaining: int = quantity
	var removed_total: int = 0
	for i in range(max_slots):
		if remaining <= 0:
			break
		var s: Dictionary = _slots[i]
		if not s.is_empty() and str(s["item_id"]) == item_id and bool(s["is_noted"]) == is_noted:
			var res: Dictionary = remove_at_slot(i, remaining)
			var rq: int = int(res.get("quantity", 0))
			removed_total += rq
			remaining -= rq
	return removed_total


func swap_slots(slot_a: int, slot_b: int) -> void:
	if slot_a < 0 or slot_a >= max_slots or slot_b < 0 or slot_b >= max_slots or slot_a == slot_b:
		return
	var tmp: Dictionary = _slots[slot_a]
	_slots[slot_a] = _slots[slot_b]
	_slots[slot_b] = tmp
	inventory_changed.emit()


func count_item(item_id: String, is_noted: bool = false) -> int:
	var total: int = 0
	for s in _slots:
		if not s.is_empty() and str(s["item_id"]) == item_id and bool(s["is_noted"]) == is_noted:
			total += int(s["quantity"])
	return total


func get_total_weight_kg() -> float:
	var weight: float = 0.0
	for s in _slots:
		if s.is_empty():
			continue
		var unit_w: float = _item_db.get_weight_kg(str(s["item_id"]), bool(s["is_noted"]))
		weight += unit_w * float(int(s["quantity"]))
	return weight


func _first_empty_slot() -> int:
	for i in range(max_slots):
		if _slots[i].is_empty():
			return i
	return -1


func serialize() -> Array:
	var out: Array = []
	for s in _slots:
		out.append(s.duplicate())
	return out


func deserialize(slots_arr: Array) -> void:
	_slots.clear()
	for i in range(max_slots):
		if i < slots_arr.size() and typeof(slots_arr[i]) == TYPE_DICTIONARY and not (slots_arr[i] as Dictionary).is_empty():
			var d: Dictionary = slots_arr[i]
			_slots.append({
				"item_id": str(d.get("item_id", "")),
				"quantity": maxi(1, int(d.get("quantity", 1))),
				"is_noted": bool(d.get("is_noted", false)),
			})
		else:
			_slots.append({})
	inventory_changed.emit()
