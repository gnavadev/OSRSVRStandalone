class_name TileGrid
extends RefCounted
## Parses authentic OSRS Lumbridge 50_50.json tile collision flags, multi-plane
## terrain heights (calibrated to 1.20 m/tile), bridges, roofs, and staircases.

var region_id: int = 12850
var region_key: String = "50_50"
var grid_size: int = 64
var tile_size_meters: float = SimConstants.TILE_SIZE_METERS
var osrs_origin: Vector2i = Vector2i(3200, 3200)
var spawn_tile: Vector2i = Vector2i(22, 18)
var spawn_world_pos: Vector3 = Vector3(27.0, 0.0, -22.2)
var spawn_yaw_deg: float = -90.0

var corner_heights: Array = []
var heights_by_plane: Array = []
var tile_flags: Array = []
var trees_data: Array = []
var npcs_data: Array = []
var neighbor_regions: Array = []
var stair_interactables: Array = []

var _dynamic_blocked_tiles: Dictionary = {}


func load_from_json_file(res_path: String) -> bool:
	if not FileAccess.file_exists(res_path):
		push_warning("TileGrid: map JSON missing at %s" % res_path)
		_init_flat_fallback()
		return false
	var raw: String = FileAccess.get_file_as_string(res_path)
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("TileGrid: invalid JSON in %s" % res_path)
		_init_flat_fallback()
		return false
	load_from_dict(parsed as Dictionary)
	return true


func load_from_dict(data: Dictionary) -> void:
	region_id = int(data.get("region_id", 12850))
	region_key = str(data.get("region_key", "50_50"))
	grid_size = int(data.get("grid_size", 64))
	tile_size_meters = float(data.get("tile_size_meters", SimConstants.TILE_SIZE_METERS))

	var orig_arr: Array = data.get("osrs_world_origin", [3200, 3200])
	if orig_arr.size() >= 2:
		osrs_origin = Vector2i(int(orig_arr[0]), int(orig_arr[1]))

	var st_arr: Array = data.get("spawn_tile", [22, 18])
	if st_arr.size() >= 2:
		spawn_tile = Vector2i(int(st_arr[0]), int(st_arr[1]))

	var sp_arr: Array = data.get("spawn_world_pos", [27.0, 0.0, -22.2])
	if sp_arr.size() >= 3:
		spawn_world_pos = Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))

	spawn_yaw_deg = float(data.get("spawn_yaw_deg", -90.0))
	corner_heights = data.get("corner_heights", [])
	heights_by_plane = data.get("heights_by_plane", [])
	tile_flags = data.get("tile_flags", [])
	trees_data = data.get("trees", [])
	npcs_data = data.get("npcs", [])
	neighbor_regions = data.get("neighbor_regions", [])
	stair_interactables = data.get("stair_interactables", [])


func _init_flat_fallback() -> void:
	corner_heights.clear()
	tile_flags.clear()
	for _gx in range(grid_size + 1):
		var col_h: Array = []
		col_h.resize(grid_size + 1)
		col_h.fill(0.0)
		corner_heights.append(col_h)
	for _tx in range(grid_size):
		var col_f: Array = []
		col_f.resize(grid_size)
		col_f.fill(0)
		tile_flags.append(col_f)


func is_in_bounds(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < grid_size and tile.y < grid_size


func get_tile_flags(tile: Vector2i) -> int:
	if not is_in_bounds(tile):
		return SimConstants.FLAG_BLOCKED_WALL
	if tile.x < tile_flags.size():
		var col: Array = tile_flags[tile.x]
		if tile.y < col.size():
			return int(col[tile.y])
	return 0


func is_indoor_roofed(tile: Vector2i) -> bool:
	return (get_tile_flags(tile) & SimConstants.FLAG_INDOOR) != 0


func set_dynamic_blocked(tile: Vector2i, blocked: bool) -> void:
	if blocked:
		_dynamic_blocked_tiles[tile] = true
	else:
		_dynamic_blocked_tiles.erase(tile)


func is_walkable(tile: Vector2i) -> bool:
	if not is_in_bounds(tile):
		return false
	if _dynamic_blocked_tiles.has(tile):
		return false
	var f: int = get_tile_flags(tile)
	if (f & SimConstants.FLAG_BRIDGE) != 0:
		return true
	var block_mask: int = (
		SimConstants.FLAG_BLOCKED_WATER
		| SimConstants.FLAG_BLOCKED_WALL
		| SimConstants.FLAG_BLOCKED_OBJECT
	)
	return (f & block_mask) == 0


func get_floor_elevation_at(world_x: float, world_z: float, current_plane: int = 0) -> Dictionary:
	var tx_f: float = clampf(world_x / tile_size_meters, 0.0, float(grid_size) - 0.001)
	var ty_f: float = clampf(-world_z / tile_size_meters, 0.0, float(grid_size) - 0.001)
	var tx: int = floori(tx_f)
	var ty: int = floori(ty_f)
	var fx: float = tx_f - float(tx)
	var fy: float = ty_f - float(ty)

	var p: int = clampi(current_plane, 0, 3)
	# Bridge tiles in OSRS store walking deck height on plane 1 shifted down to draw_level 0
	var f: int = get_tile_flags(Vector2i(tx, ty))
	var sample_plane: int = 1 if (p == 0 and (f & SimConstants.FLAG_BRIDGE) != 0 and heights_by_plane.size() > 1) else p

	var h00: float = _plane_corner_h(sample_plane, tx, ty)
	var h10: float = _plane_corner_h(sample_plane, tx + 1, ty)
	var h11: float = _plane_corner_h(sample_plane, tx + 1, ty + 1)
	var h01: float = _plane_corner_h(sample_plane, tx, ty + 1)
	var hx0: float = lerpf(h00, h10, fx)
	var hx1: float = lerpf(h01, h11, fx)
	return {"y": lerpf(hx0, hx1, fy), "plane": p}


func _plane_corner_h(plane: int, gx: int, gy: int) -> float:
	if plane >= 0 and plane < heights_by_plane.size():
		var pgrid: Array = heights_by_plane[plane]
		if gx >= 0 and gx < pgrid.size():
			var col: Array = pgrid[gx]
			if gy >= 0 and gy < col.size():
				return float(col[gy])
	if gx >= 0 and gx < corner_heights.size():
		var col0: Array = corner_heights[gx]
		if gy >= 0 and gy < col0.size():
			return float(col0[gy]) + float(plane) * 2.25
	return float(plane) * 2.25


static func chebyshev_distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func is_within_chop_range(player_tile: Vector2i, tree_tile: Vector2i, max_chebyshev: int = 3) -> bool:
	return chebyshev_distance(player_tile, tree_tile) <= max_chebyshev
