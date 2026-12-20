class_name SimConstants
extends RefCounted
## Core calibration constants and coordinate helpers for Project Gielinor VR.
## Matches authentic OSRS world space scaled to 1.20 m/tile:
##   East = +X (tile.x in [0..63] -> X in [tile.x*1.20, (tile.x+1)*1.20])
##   North = -Z (tile.y in [0..63] -> Z in [-(tile.y+1)*1.20, -tile.y*1.20])

const TILE_SIZE_METERS: float = 1.20
const OSRS_UNIT_TO_METERS: float = 1.20 / 128.0  # 0.009375 m / OSRS unit
const TICK_DURATION: float = 0.600
const WALK_SPEED_MPS: float = 2.00  # 1 tile / 0.6 s
const RUN_SPEED_MPS: float = 4.00   # 2 tiles / 0.6 s
const DEFAULT_EYE_HEIGHT_METERS: float = 1.60

const FLAG_WALKABLE: int = 0
const FLAG_BLOCKED_WATER: int = 1 << 0
const FLAG_BLOCKED_WALL: int = 1 << 1
const FLAG_BLOCKED_OBJECT: int = 1 << 2
const FLAG_BRIDGE: int = 1 << 3
const FLAG_INDOOR: int = 1 << 4


static func world_to_tile(world_pos: Vector3) -> Vector2i:
	return Vector2i(
		floori(world_pos.x / TILE_SIZE_METERS),
		floori(-world_pos.z / TILE_SIZE_METERS)
	)


static func tile_to_world_center(tile: Vector2i, y: float = 0.0) -> Vector3:
	return Vector3(
		(float(tile.x) + 0.5) * TILE_SIZE_METERS,
		y,
		-(float(tile.y) + 0.5) * TILE_SIZE_METERS
	)


static func local_tile_to_osrs(
	local_tile: Vector2i,
	region_origin: Vector2i = Vector2i(3200, 3200),
	_grid_size: int = 64
) -> Vector2i:
	return Vector2i(
		region_origin.x + local_tile.x,
		region_origin.y + local_tile.y
	)
