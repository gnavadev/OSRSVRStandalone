class_name LumbridgeNpc
extends Node3D
## Live Skinned OSRS NPC (Hans, Bob, Goblin, Cow, Chicken, Man, Woman, Banker, Duke Horacio).
## Combat-ready monsters (Goblin, Cow, Chicken) accept directional Melee & Ranged hits,
## telegraph attacks so players can raise their shield to block, drop coins, and respawn!

const LAYER_COMBAT_TARGET: int = 256

var npc_slug: String = ""
var display_name: String = ""
var home_tile: Vector2i = Vector2i.ZERO
var current_tile: Vector2i = Vector2i.ZERO
var plane: int = 0
var patrol_radius: int = 2

var is_combat_npc: bool = false
var max_hp: int = 12
var current_hp: int = 12
var attack_damage: int = 2
var is_dead: bool = false
var is_aggroed: bool = false

var _visual: Node3D = null
var _anim_player: AnimationPlayer = null
var _name_lbl: Label3D = null
var _telegraph_lbl: Label3D = null
var _combat_area: Area3D = null

var _from_pos: Vector3 = Vector3.ZERO
var _to_pos: Vector3 = Vector3.ZERO
var _is_moving: bool = false
var _respawn_ticks: int = 0
var _attack_cooldown_sec: float = 0.0
var _telegraph_timer_sec: float = 0.0
var _rng := RandomNumberGenerator.new()


func setup(cfg: Dictionary) -> void:
	npc_slug = str(cfg.get("slug", "man"))
	display_name = str(cfg.get("name", "Citizen"))
	var t_arr: Array = cfg.get("tile", [22, 18])
	home_tile = Vector2i(int(t_arr[0]), int(t_arr[1]))
	current_tile = home_tile
	plane = int(cfg.get("plane", 0))
	patrol_radius = int(cfg.get("patrol_radius", 2))
	_rng.seed = hash(npc_slug) ^ (home_tile.x * 73856093) ^ (home_tile.y * 19349663)

	is_combat_npc = npc_slug in ["goblin", "cow", "chicken"]
	if npc_slug == "goblin":
		max_hp = 16
		attack_damage = 2
	elif npc_slug == "cow":
		max_hp = 22
		attack_damage = 2
	elif npc_slug == "chicken":
		max_hp = 8
		attack_damage = 1
	current_hp = max_hp

	var glb_path: String = "res://private_assets/osrs/bosses/%s.glb" % npc_slug
	_visual = OsrsMaterialApplier.instantiate_glb(glb_path)
	if _visual != null:
		_visual.scale = Vector3.ONE * SimConstants.TILE_SIZE_METERS
		add_child(_visual)
		_anim_player = _visual.find_child("AnimationPlayer", true, false) as AnimationPlayer
		_configure_loop_clips()
		_play_clip("idle")

	var h_off: float = 0.95 if npc_slug == "chicken" else (1.45 if npc_slug == "cow" else 2.02)

	_name_lbl = Label3D.new()
	_name_lbl.text = _format_nameplate()
	_name_lbl.font_size = 24
	_name_lbl.pixel_size = 0.0026
	_name_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_lbl.modulate = Color(1.0, 0.96, 0.25, 0.92)
	_name_lbl.outline_modulate = Color(0.05, 0.04, 0.02, 0.95)
	_name_lbl.outline_size = 6
	_name_lbl.position = Vector3(0.0, h_off, 0.0)
	add_child(_name_lbl)

	if is_combat_npc:
		_telegraph_lbl = Label3D.new()
		_telegraph_lbl.text = "! ATTACK INCOMING — RAISE SHIELD !"
		_telegraph_lbl.font_size = 28
		_telegraph_lbl.pixel_size = 0.0030
		_telegraph_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_telegraph_lbl.no_depth_test = true
		_telegraph_lbl.modulate = Color(1.0, 0.22, 0.16, 1.0)
		_telegraph_lbl.outline_size = 7
		_telegraph_lbl.position = Vector3(0.0, h_off + 0.34, 0.0)
		_telegraph_lbl.visible = false
		add_child(_telegraph_lbl)

		_combat_area = Area3D.new()
		_combat_area.name = "CombatHitbox"
		_combat_area.collision_layer = LAYER_COMBAT_TARGET
		_combat_area.collision_mask = 0
		_combat_area.monitoring = false
		_combat_area.monitorable = true
		_combat_area.set_meta("combat_npc", self)
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.62 if npc_slug == "cow" else 0.48
		cap.height = 1.65
		cs.shape = cap
		cs.position = Vector3(0.0, 0.85, 0.0)
		_combat_area.add_child(cs)
		add_child(_combat_area)

	_snap_to_tile(current_tile)
	if TickClock != null:
		TickClock.tick_advanced.connect(_on_tick_advanced)


func _format_nameplate() -> String:
	if is_combat_npc:
		return "%s (%d/%d HP)" % [display_name, current_hp, max_hp]
	return display_name


func take_damage(amount: int, _style_label: String) -> void:
	if is_dead or not is_combat_npc:
		return
	is_aggroed = true
	current_hp = maxi(0, current_hp - amount)
	if _name_lbl != null:
		_name_lbl.text = _format_nameplate()

	if _visual != null:
		var tw: Tween = create_tween()
		tw.tween_property(_visual, "scale", Vector3.ONE * (SimConstants.TILE_SIZE_METERS * 1.08), 0.05)
		tw.tween_property(_visual, "scale", Vector3.ONE * SimConstants.TILE_SIZE_METERS, 0.09)

	if current_hp <= 0:
		_die()


func _die() -> void:
	is_dead = true
	is_aggroed = false
	_telegraph_timer_sec = 0.0
	if _telegraph_lbl != null:
		_telegraph_lbl.visible = false
	if _visual != null:
		_visual.visible = false
	if _name_lbl != null:
		_name_lbl.visible = false
	if _combat_area != null:
		_combat_area.set_deferred("monitorable", false)
	_respawn_ticks = 14
	GameState.status_notification.emit("Defeated %s!" % display_name, false)


func _respawn() -> void:
	is_dead = false
	is_aggroed = false
	current_hp = max_hp
	current_tile = home_tile
	_snap_to_tile(home_tile)
	if _visual != null:
		_visual.visible = true
	if _name_lbl != null:
		_name_lbl.text = _format_nameplate()
		_name_lbl.visible = true
	if _combat_area != null:
		_combat_area.set_deferred("monitorable", true)


func _configure_loop_clips() -> void:
	if _anim_player == null:
		return
	for cname in ["idle", "walk", "run"]:
		if _anim_player.has_animation(cname):
			var a: Animation = _anim_player.get_animation(cname)
			if a != null:
				a.loop_mode = Animation.LOOP_LINEAR


func _play_clip(clip_name: String) -> void:
	if _anim_player == null:
		return
	if _anim_player.has_animation(clip_name):
		if _anim_player.current_animation != clip_name:
			_anim_player.play(clip_name)


func _tile_world_pos(t: Vector2i) -> Vector3:
	var c: Vector3 = SimConstants.tile_to_world_center(t, 0.0)
	var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, plane)
	return Vector3(c.x, float(elev["y"]), c.z)


func _snap_to_tile(t: Vector2i) -> void:
	var p: Vector3 = _tile_world_pos(t)
	global_position = p
	_from_pos = p
	_to_pos = p
	_is_moving = false


func _on_tick_advanced(_tick_num: int) -> void:
	if is_dead:
		_respawn_ticks -= 1
		if _respawn_ticks <= 0:
			_respawn()
		return

	_from_pos = _to_pos
	global_position = _from_pos

	# If aggroed, walk toward player until within melee range!
	if is_combat_npc and is_aggroed:
		var ptile: Vector2i = GameState.player_logical_tile
		var dist_tiles: int = TileGrid.chebyshev_distance(current_tile, ptile)
		if dist_tiles > 9:
			is_aggroed = false
		elif dist_tiles > 1:
			var dx: int = signi(ptile.x - current_tile.x)
			var dy: int = signi(ptile.y - current_tile.y)
			var step_cand := Vector2i(current_tile.x + dx, current_tile.y + dy)
			if GameState.tile_grid.is_walkable(step_cand):
				current_tile = step_cand
				_to_pos = _tile_world_pos(step_cand)
				_is_moving = true
				_play_clip("walk")
				var mv: Vector3 = _to_pos - _from_pos
				if Vector2(mv.x, mv.z).length_squared() > 0.001:
					rotation.y = atan2(mv.x, mv.z)
				return
		_is_moving = false
		_play_clip("idle")
		return

	if patrol_radius <= 0 or _rng.randf() > 0.28:
		if _is_moving:
			_is_moving = false
			_play_clip("idle")
		return

	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	]
	var step_dir: Vector2i = dirs[_rng.randi_range(0, dirs.size() - 1)]
	var cand: Vector2i = current_tile + step_dir
	if TileGrid.chebyshev_distance(cand, home_tile) <= patrol_radius:
		if plane > 0 or GameState.tile_grid.is_walkable(cand):
			current_tile = cand
			_to_pos = _tile_world_pos(cand)
			_is_moving = true
			_play_clip("walk")
			var move_vec: Vector3 = _to_pos - _from_pos
			if Vector2(move_vec.x, move_vec.z).length_squared() > 0.001:
				rotation.y = atan2(move_vec.x, move_vec.z)
			return

	_is_moving = false
	_play_clip("idle")


func _process(delta: float) -> void:
	if is_dead:
		return
	if _is_moving:
		var prog: float = TickClock.get_tick_progress()
		global_position = _from_pos.lerp(_to_pos, prog)

	# Monster Attack Telegraph & Strike (gives player 0.95s to raise shield to block!)
	if is_combat_npc and is_aggroed:
		var player_world: Vector3 = SimConstants.tile_to_world_center(GameState.player_logical_tile, global_position.y)
		var d_player: float = global_position.distance_to(player_world)
		if d_player <= 2.6:
			var to_p: Vector3 = player_world - global_position
			if Vector2(to_p.x, to_p.z).length_squared() > 0.01:
				rotation.y = atan2(to_p.x, to_p.z)

			if _telegraph_timer_sec > 0.0:
				_telegraph_timer_sec -= delta
				if _telegraph_timer_sec <= 0.0:
					if _telegraph_lbl != null:
						_telegraph_lbl.visible = false
					GameState.receive_monster_attack(display_name, attack_damage)
					_attack_cooldown_sec = 2.6
			else:
				_attack_cooldown_sec -= delta
				if _attack_cooldown_sec <= 0.0:
					_telegraph_timer_sec = 0.95
					if _telegraph_lbl != null:
						_telegraph_lbl.visible = true
					if _anim_player != null and _anim_player.has_animation("attack"):
						_anim_player.play("attack")
		else:
			if _telegraph_timer_sec > 0.0:
				_telegraph_timer_sec = 0.0
				if _telegraph_lbl != null:
					_telegraph_lbl.visible = false
