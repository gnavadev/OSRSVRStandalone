class_name SaveManager
extends RefCounted
## Persists player XP, 28-slot inventory, wielded axe, logical tile, run state,
## and VR comfort settings to user://save_profile.json.

const DEFAULT_SAVE_PATH: String = "user://save_profile.json"


static func save_profile(data: Dictionary, save_path: String = DEFAULT_SAVE_PATH) -> bool:
	var f: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("SaveManager: failed to open %s for writing" % save_path)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


static func load_profile(save_path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(save_path):
		return {}
	var raw: String = FileAccess.get_file_as_string(save_path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


static func has_save(save_path: String = DEFAULT_SAVE_PATH) -> bool:
	return FileAccess.file_exists(save_path)
