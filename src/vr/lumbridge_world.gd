class_name LumbridgeWorld
extends Node3D
## Authentic OSRS Lumbridge (50_50 + 4 Surrounding Horizon Regions) World Loader.
## Scales all OSRS cache .glb map squares uniformly by 1.20 m/tile, implements
## 117HD/RuneLite dynamic indoor roof hiding, spawns all 48 real Lumbridge trees,
## 10 animated OSRS NPCs, Castle spiral staircase triggers, and Bob's Axe Rack.

const LAYER_INTERACTABLE: int = 8

var _tree_nodes: Dictionary = {}
var _rock_nodes: Dictionary = {}
var _fishing_spots: Dictionary = {}
var _ground_item_nodes: Dictionary = {}
var _roof_nodes: Array[Node3D] = []
var _upper_level_nodes: Dictionary = {}

var _maps_root: Node3D
var _trees_root: Node3D
var _npcs_root: Node3D
var _ground_items_root: Node3D
var _props_root: Node3D


func _ready() -> void:
	_maps_root = Node3D.new()
	_maps_root.name = "OsrsMapRegions"
	add_child(_maps_root)

	_trees_root = Node3D.new()
	_trees_root.name = "InteractiveTrees"
	add_child(_trees_root)

	_npcs_root = Node3D.new()
	_npcs_root.name = "LumbridgeNpcs"
	add_child(_npcs_root)

	_ground_items_root = Node3D.new()
	_ground_items_root.name = "GroundItems"
	add_child(_ground_items_root)

	_props_root = Node3D.new()
	_props_root.name = "DiegeticProps"
	add_child(_props_root)

	_load_lumbridge_core_and_neighbors()
	_spawn_interactive_trees()
	_spawn_mining_rocks()
	_spawn_fishing_spots()
	_spawn_lumbridge_npcs()
	_spawn_castle_staircase_triggers()
	_spawn_bobs_axe_rack()

	GameState.woodcutting.tree_depleted.connect(_on_tree_depleted)
	GameState.woodcutting.tree_respawned.connect(_on_tree_respawned)
	GameState.woodcutting.tree_struck.connect(_on_tree_struck)
	GameState.woodcutting.log_chopped.connect(_on_tree_hit_shudder)
	GameState.woodcutting.chop_missed.connect(_on_tree_miss_shudder)
	GameState.mining.rock_struck.connect(_on_rock_struck)
	GameState.mining.rock_depleted.connect(_on_rock_depleted)
	GameState.mining.rock_respawned.connect(_on_rock_respawned)
	GameState.ground_item_spawned.connect(_on_ground_item_spawned)
	GameState.ground_item_picked_up.connect(_on_ground_item_picked_up)
	GameState.player_tile_committed.connect(_on_player_tile_committed)


func _load_lumbridge_core_and_neighbors() -> void:
	var s: float = SimConstants.TILE_SIZE_METERS
	var core_inst: Node3D = OsrsMaterialApplier.instantiate_glb("res://private_assets/osrs/maps/50_50.glb")
	if core_inst != null:
		core_inst.name = "Lumbridge_50_50"
		core_inst.scale = Vector3.ONE * s
		_maps_root.add_child(core_inst)
		_index_roofs_and_colliders_recursive(core_inst, true)
	else:
		var body := StaticBody3D.new()
		var cshape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(80.0, 0.2, 80.0)
		cshape.shape = box
		cshape.position = Vector3(38.4, -0.1, -38.4)
		body.add_child(cshape)
		_maps_root.add_child(body)

	# Load 4 surrounding OSRS horizon map squares (49_50, 51_50, 50_49, 50_51)
	for nb_var in GameState.tile_grid.neighbor_regions:
		var nb: Dictionary = nb_var
		var key: String = str(nb.get("key", ""))
		var off: Array = nb.get("offset_tiles", [0, 0])
		if key.is_empty() or off.size() < 2:
			continue
		var nb_path: String = "res://private_assets/osrs/maps/%s.glb" % key
		var nb_inst: Node3D = OsrsMaterialApplier.instantiate_glb(nb_path)
		if nb_inst != null:
			nb_inst.name = "Horizon_%s" % key
			nb_inst.scale = Vector3.ONE * s
			nb_inst.position = Vector3(float(off[0]) * s, 0.0, -float(off[1]) * s)
			_maps_root.add_child(nb_inst)


func _index_roofs_and_colliders_recursive(node: Node, create_terrain_collision: bool) -> void:
	var lname: String = node.name.to_lower()
	if node is Node3D and lname.begins_with("roofs_"):
		_roof_nodes.append(node as Node3D)
	if node is Node3D and lname.begins_with("level_"):
		var parts: PackedStringArray = lname.split("_")
		if parts.size() >= 2 and parts[1].is_valid_int():
			_upper_level_nodes[parts[1].to_int()] = node as Node3D

	if create_terrain_collision and node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if lname.begins_with("terrain_") and mi.mesh != null:
			mi.create_trimesh_collision()

	for child in node.get_children():
		_index_roofs_and_colliders_recursive(child, create_terrain_collision)


func _on_player_tile_committed(logical_tile: Vector2i, _osrs_tile: Vector2i, plane: int) -> void:
	update_roof_visibility(logical_tile, plane)


func update_roof_visibility(logical_tile: Vector2i, plane: int) -> void:
	# RuneLite / 117HD Roof Removal: hide roofs when stepping indoors or onto upper Castle floors
	var hide_roofs: bool = (plane > 0) or GameState.tile_grid.is_indoor_roofed(logical_tile)
	for rnode in _roof_nodes:
		if is_instance_valid(rnode):
			rnode.visible = not hide_roofs
	# Hide upper castle floors above the player when indoors so ceilings don't occlude VR view
	for lvl_key in _upper_level_nodes.keys():
		var lvl_int: int = int(lvl_key)
		if lvl_int > 0:
			var lnode: Node3D = _upper_level_nodes[lvl_key]
			if is_instance_valid(lnode):
				lnode.visible = (not hide_roofs) or (lvl_int <= plane)


func _spawn_interactive_trees() -> void:
	for entry_var in GameState.tile_grid.trees_data:
		var entry: Dictionary = entry_var
		var tid: String = str(entry.get("id", ""))
		var tier: String = str(entry.get("tier", "normal"))
		var t_arr: Array = entry.get("tile", [0, 0])
		var wp_arr: Array = entry.get("world_pos", [0.0, 0.0, 0.0])
		var tcfg: Dictionary = GameState.woodcutting.get_tree_config(tier)
		var tnode := TreeNode.new()
		tnode.position = Vector3(float(wp_arr[0]), float(wp_arr[1]), float(wp_arr[2]))
		tnode.setup(tid, tier, Vector2i(int(t_arr[0]), int(t_arr[1])), tcfg, entry)
		_trees_root.add_child(tnode)
		_tree_nodes[tid] = tnode


func _spawn_mining_rocks() -> void:
	# Copper & Tin ore veins on the open grassy lawn right outside Lumbridge Castle East Gate
	var rock_defs: Array[Dictionary] = [
		{"id": "lum_copper_01", "tier": "copper", "tile": Vector2i(35, 16)},
		{"id": "lum_copper_02", "tier": "copper", "tile": Vector2i(37, 16)},
		{"id": "lum_copper_03", "tier": "copper", "tile": Vector2i(36, 14)},
		{"id": "lum_tin_01", "tier": "tin", "tile": Vector2i(34, 14)},
		{"id": "lum_tin_02", "tier": "tin", "tile": Vector2i(35, 12)},
		{"id": "lum_tin_03", "tier": "tin", "tile": Vector2i(37, 13)},
	]
	for rd in rock_defs:
		var rid: String = str(rd["id"])
		var tier: String = str(rd["tier"])
		var t: Vector2i = rd["tile"]
		var c: Vector3 = SimConstants.tile_to_world_center(t, 0.0)
		var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, 0)
		var wpos := Vector3(c.x, float(elev["y"]), c.z)
		GameState.mining.register_rock(rid, tier, t, wpos)
		var rcfg: Dictionary = GameState.mining.get_rock_config(tier)
		var rnode := MiningRockNode.new()
		rnode.position = wpos
		rnode.setup(rid, tier, t, rcfg)
		_props_root.add_child(rnode)
		_rock_nodes[rid] = rnode


func _spawn_fishing_spots() -> void:
	# River Lum shoreline fishing spots just east of Lumbridge Castle
	var spots: Array[Dictionary] = [
		{"id": "river_lum_01", "tile": Vector2i(44, 21)},
		{"id": "river_lum_02", "tile": Vector2i(40, 29)},
		{"id": "river_lum_03", "tile": Vector2i(38, 35)},
		{"id": "river_lum_04", "tile": Vector2i(49, 17)},
	]
	for sp in spots:
		var sid: String = str(sp["id"])
		var t: Vector2i = sp["tile"]
		var c: Vector3 = SimConstants.tile_to_world_center(t, 0.0)
		var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, 0)
		var wpos := Vector3(c.x, float(elev["y"]), c.z)
		var fnode := FishingSpotNode.new()
		fnode.setup(sid, wpos)
		_props_root.add_child(fnode)
		_fishing_spots[sid] = fnode


func _on_rock_struck(rock_id: String, _dmg: float, _ratio: float, hp_ratio: float, _is_ov: bool) -> void:
	var rn: MiningRockNode = _rock_nodes.get(rock_id, null) as MiningRockNode
	if rn != null:
		rn.play_impact_shudder()
		rn.show_mine_progress(hp_ratio)


func _on_rock_depleted(rock_id: String, _resp: int) -> void:
	var rn: MiningRockNode = _rock_nodes.get(rock_id, null) as MiningRockNode
	if rn != null:
		rn.set_depleted(true)


func _on_rock_respawned(rock_id: String) -> void:
	var rn: MiningRockNode = _rock_nodes.get(rock_id, null) as MiningRockNode
	if rn != null:
		rn.set_depleted(false)


func _spawn_lumbridge_npcs() -> void:
	for npc_cfg_var in GameState.tile_grid.npcs_data:
		var npc_cfg: Dictionary = npc_cfg_var
		var npc := LumbridgeNpc.new()
		_npcs_root.add_child(npc)
		npc.setup(npc_cfg)
	# Extra training Goblins right outside Castle East Gate for instant Melee/Shield/Bow testing!
	for extra_gob in [
		{"slug": "goblin", "name": "Goblin", "tile": [33, 18], "plane": 0, "patrol_radius": 2},
		{"slug": "goblin", "name": "Goblin", "tile": [34, 21], "plane": 0, "patrol_radius": 2},
	]:
		var g_npc := LumbridgeNpc.new()
		_npcs_root.add_child(g_npc)
		g_npc.setup(extra_gob)


func _spawn_castle_staircase_triggers() -> void:
	# Real Lumbridge Castle South (4, 7) and North (4, 29) spiral staircases across planes 0, 1, 2
	for st_var in GameState.tile_grid.stair_interactables:
		var st: Dictionary = st_var
		var t_arr: Array = st.get("tile", [4, 7])
		var stile := Vector2i(int(t_arr[0]), int(t_arr[1]))
		for plane_idx in range(3):
			var c: Vector3 = SimConstants.tile_to_world_center(stile, 0.0)
			var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, plane_idx)
			var marker := Node3D.new()
			marker.position = Vector3(c.x, float(elev["y"]), c.z)

			var area := Area3D.new()
			area.collision_layer = LAYER_INTERACTABLE
			area.collision_mask = 0
			area.monitoring = false
			area.monitorable = true
			area.set_meta("interact_type", "castle_stairs")
			area.set_meta("stair_plane", plane_idx)
			area.set_meta("stair_tile", stile)
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 1.15
			cyl.height = 2.40
			cs.shape = cyl
			cs.position = Vector3(0.0, 1.20, 0.0)
			area.add_child(cs)
			marker.add_child(area)
			_props_root.add_child(marker)


func _spawn_bobs_axe_rack() -> void:
	# Placed right outside Bob's Brilliant Axes doorway in south Lumbridge (tiles x=34, y=3..6)
	var rack_axes: Array[String] = [
		"bronze_axe",
		"steel_axe",
		"mithril_axe",
		"adamant_axe",
		"rune_axe",
	]
	var base_tile := Vector2i(34, 6)
	for i in range(rack_axes.size()):
		var axe_id: String = rack_axes[i]
		var wx: float = (float(base_tile.x) + 0.5) * SimConstants.TILE_SIZE_METERS
		var wz: float = -(float(base_tile.y) - float(i) * 0.65 + 0.5) * SimConstants.TILE_SIZE_METERS
		var wy: float = float(GameState.tile_grid.get_floor_elevation_at(wx, wz, 0)["y"])
		_create_axe_pedestal(axe_id, Vector3(wx, wy, wz))


func _create_axe_pedestal(axe_id: String, pos: Vector3) -> void:
	var ped := Node3D.new()
	ped.name = "Pedestal_%s" % axe_id
	ped.position = pos

	var stump: Node3D = OsrsMaterialApplier.instantiate_glb("res://private_assets/osrs/objects/loc_1351.glb")
	if stump != null:
		stump.scale = Vector3(0.72, 1.05, 0.72)
		ped.add_child(stump)

	var axe_mesh: Node3D = OsrsMaterialApplier.instantiate_glb(GameState.item_db.get_held_mesh_path(axe_id))
	if axe_mesh != null:
		axe_mesh.position = Vector3(0.0, 0.62, 0.0)
		axe_mesh.rotation_degrees = Vector3(18.0, 45.0, 0.0)
		ped.add_child(axe_mesh)

	var req: int = GameState.item_db.get_wc_level_req(axe_id)
	var lbl := Label3D.new()
	lbl.text = "%s (Lv %d)" % [GameState.item_db.get_display_name(axe_id), req]
	lbl.pixel_size = 0.0022
	lbl.font_size = 22
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0.0, 1.26, 0.0)
	lbl.modulate = Color(1.0, 0.90, 0.45)
	lbl.outline_size = 6
	ped.add_child(lbl)

	var area := Area3D.new()
	area.collision_layer = LAYER_INTERACTABLE
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta("interact_type", "axe_pedestal")
	area.set_meta("axe_id", axe_id)
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.36
	cs.shape = sph
	cs.position = Vector3(0.0, 0.75, 0.0)
	area.add_child(cs)
	ped.add_child(area)

	_props_root.add_child(ped)


func get_tree_node(tree_id: String) -> TreeNode:
	return _tree_nodes.get(tree_id, null) as TreeNode


func _on_tree_depleted(tree_id: String, _respawn_ticks: int) -> void:
	var tn: TreeNode = get_tree_node(tree_id)
	if tn != null:
		tn.set_depleted(true)


func _on_tree_respawned(tree_id: String) -> void:
	var tn: TreeNode = get_tree_node(tree_id)
	if tn != null:
		tn.set_depleted(false)


func _on_tree_struck(
	tree_id: String,
	_damage: float,
	_width_ratio: float,
	hp_ratio: float,
	_is_wide: bool
) -> void:
	var tn: TreeNode = get_tree_node(tree_id)
	if tn != null:
		tn.play_impact_shudder()
		var inst: Dictionary = GameState.woodcutting.get_tree_instance(tree_id)
		tn.show_cut_progress(
			hp_ratio,
			int(inst.get("logs_remaining", 1)),
			int(inst.get("max_logs", 1))
		)


func _on_tree_hit_shudder(tree_id: String, _log_id: String, _xp: float) -> void:
	var tn: TreeNode = get_tree_node(tree_id)
	if tn != null:
		tn.play_impact_shudder()


func _on_tree_miss_shudder(tree_id: String, _chance: float) -> void:
	var tn: TreeNode = get_tree_node(tree_id)
	if tn != null:
		tn.play_impact_shudder()


func _on_ground_item_spawned(uid: int, item_id: String, quantity: int, _tile: Vector2i, world_pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.name = "GroundItem_%d" % uid
	holder.position = world_pos

	var mesh_inst: Node3D = OsrsMaterialApplier.instantiate_glb(GameState.item_db.get_mesh_path(item_id))
	if mesh_inst != null:
		holder.add_child(mesh_inst)

	var disp: String = GameState.item_db.get_display_name(item_id)
	if quantity > 1:
		disp += " (%d)" % quantity
	var lbl := Label3D.new()
	lbl.text = "Take %s" % disp
	lbl.pixel_size = 0.0024
	lbl.font_size = 22
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0.0, 0.36, 0.0)
	lbl.modulate = Color(1.0, 0.56, 0.25)
	lbl.outline_size = 5
	holder.add_child(lbl)

	var area := Area3D.new()
	area.collision_layer = LAYER_INTERACTABLE
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta("interact_type", "ground_item")
	area.set_meta("ground_uid", uid)
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.32
	cs.shape = sph
	cs.position = Vector3(0.0, 0.16, 0.0)
	area.add_child(cs)
	holder.add_child(area)

	_ground_items_root.add_child(holder)
	_ground_item_nodes[uid] = holder


func _on_ground_item_picked_up(uid: int) -> void:
	if _ground_item_nodes.has(uid):
		var n: Node3D = _ground_item_nodes[uid]
		_ground_item_nodes.erase(uid)
		if is_instance_valid(n):
			n.queue_free()
