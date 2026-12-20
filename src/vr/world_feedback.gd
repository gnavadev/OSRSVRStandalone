class_name WorldFeedback
extends Node3D
## Spatial OSRS SFX synthesizer, rising world-space +XP drops with authentic
## OSRS Woodcutting skill icon sprites, woodchip burst particles, and fireworks.

const SAMPLE_RATE: int = 22050

var _sfx_ready_chime: AudioStreamWAV
var _sfx_chop_hit: AudioStreamWAV
var _sfx_chop_miss: AudioStreamWAV
var _sfx_tree_fall: AudioStreamWAV
var _sfx_warn_chime: AudioStreamWAV
var _sfx_level_up: AudioStreamWAV
var _sfx_mine_clink: AudioStreamWAV
var _sfx_water_splash: AudioStreamWAV
var _sfx_shield_block: AudioStreamWAV
var _sfx_bow_twang: AudioStreamWAV

var _player_rig_ref: Node3D = null


func _ready() -> void:
	_synthesize_all_sfx()
	GameState.readiness.readiness_ready.connect(_on_readiness_ready)
	GameState.woodcutting.tree_struck.connect(_on_tree_struck)
	GameState.woodcutting.log_chopped.connect(_on_log_chopped)
	GameState.woodcutting.chop_missed.connect(_on_chop_missed)
	GameState.woodcutting.tree_depleted.connect(_on_tree_depleted)
	GameState.mining.rock_struck.connect(_on_rock_struck)
	GameState.mining.ore_mined.connect(_on_ore_mined)
	GameState.fishing.cast_landed.connect(_on_fish_cast_splash)
	GameState.fishing.fish_bite_cue.connect(_on_fish_bite_splash)
	GameState.fishing.fish_caught.connect(_on_fish_caught)
	GameState.combat.melee_hit_landed.connect(_on_melee_hit)
	GameState.combat.ranged_hit_landed.connect(_on_ranged_hit)
	GameState.combat.player_blocked_attack.connect(_on_player_blocked)
	GameState.combat.player_took_damage.connect(_on_player_damaged)
	GameState.skills.level_up.connect(_on_level_up)
	GameState.status_notification.connect(_on_status_notification)


func set_player_reference(rig: Node3D) -> void:
	_player_rig_ref = rig


func _synthesize_all_sfx() -> void:
	_sfx_ready_chime = _make_tone_sequence([
		{"freq": 784.0, "dur": 0.06, "amp": 0.26, "noise": 0.0},
		{"freq": 1174.6, "dur": 0.10, "amp": 0.22, "noise": 0.0},
	])
	_sfx_chop_hit = _make_tone_sequence([
		{"freq": 135.0, "dur": 0.08, "amp": 0.55, "noise": 0.42},
		{"freq": 290.0, "dur": 0.06, "amp": 0.25, "noise": 0.15},
	])
	_sfx_chop_miss = _make_tone_sequence([
		{"freq": 115.0, "dur": 0.07, "amp": 0.36, "noise": 0.35},
	])
	_sfx_tree_fall = _make_tone_sequence([
		{"freq": 160.0, "dur": 0.12, "amp": 0.35, "noise": 0.25},
		{"freq": 118.0, "dur": 0.16, "amp": 0.32, "noise": 0.32},
		{"freq": 82.0, "dur": 0.22, "amp": 0.28, "noise": 0.38},
	])
	_sfx_warn_chime = _make_tone_sequence([
		{"freq": 330.0, "dur": 0.08, "amp": 0.26, "noise": 0.0},
		{"freq": 247.0, "dur": 0.12, "amp": 0.26, "noise": 0.0},
	])
	_sfx_level_up = _make_tone_sequence([
		{"freq": 523.25, "dur": 0.13, "amp": 0.34, "noise": 0.0},
		{"freq": 659.25, "dur": 0.13, "amp": 0.34, "noise": 0.0},
		{"freq": 783.99, "dur": 0.13, "amp": 0.36, "noise": 0.0},
		{"freq": 1046.50, "dur": 0.36, "amp": 0.40, "noise": 0.0},
	])
	_sfx_mine_clink = _make_tone_sequence([
		{"freq": 1480.0, "dur": 0.05, "amp": 0.38, "noise": 0.25},
		{"freq": 980.0, "dur": 0.07, "amp": 0.25, "noise": 0.15},
	])
	_sfx_water_splash = _make_tone_sequence([
		{"freq": 280.0, "dur": 0.09, "amp": 0.32, "noise": 0.65},
		{"freq": 420.0, "dur": 0.14, "amp": 0.36, "noise": 0.55},
	])
	_sfx_shield_block = _make_tone_sequence([
		{"freq": 520.0, "dur": 0.05, "amp": 0.45, "noise": 0.30},
		{"freq": 310.0, "dur": 0.10, "amp": 0.30, "noise": 0.20},
	])
	_sfx_bow_twang = _make_tone_sequence([
		{"freq": 220.0, "dur": 0.05, "amp": 0.35, "noise": 0.12},
		{"freq": 360.0, "dur": 0.08, "amp": 0.22, "noise": 0.08},
	])


func _make_tone_sequence(segments: Array) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	var phase: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 12850

	for seg_var in segments:
		var seg: Dictionary = seg_var
		var freq: float = float(seg.get("freq", 440.0))
		var dur: float = float(seg.get("dur", 0.1))
		var amp: float = float(seg.get("amp", 0.3))
		var noise_amt: float = float(seg.get("noise", 0.0))
		var count: int = maxi(1, int(round(dur * float(SAMPLE_RATE))))
		for i in range(count):
			var env: float = 1.0 - (float(i) / float(count))
			env = env * env
			phase += (TAU * freq) / float(SAMPLE_RATE)
			var harmonic: float = sin(phase) * 0.75 + sin(phase * 2.0) * 0.25
			var nval: float = rng.randf_range(-1.0, 1.0) * noise_amt
			var sample_f: float = clampf((harmonic * (1.0 - noise_amt * 0.5) + nval) * amp * env, -0.98, 0.98)
			var s16: int = clampi(int(round(sample_f * 32767.0)), -32768, 32767)
			pcm.append(s16 & 0xFF)
			pcm.append((s16 >> 8) & 0xFF)

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = pcm
	return stream


func play_spatial_sfx(stream: AudioStreamWAV, world_pos: Vector3, volume_db: float = -3.0) -> void:
	if stream == null or DisplayServer.get_name() == "headless":
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = volume_db
	p.unit_size = 6.0
	p.max_distance = 28.0
	p.position = world_pos
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func _get_player_head_pos() -> Vector3:
	if _player_rig_ref != null and is_instance_valid(_player_rig_ref):
		return _player_rig_ref.global_position + Vector3(0.0, 1.55, 0.0)
	return GameState.tile_grid.spawn_world_pos + Vector3(0.0, 1.55, 0.0)


func _on_readiness_ready() -> void:
	if not GameState.equipped_weapon_id.is_empty():
		play_spatial_sfx(_sfx_ready_chime, _get_player_head_pos(), -6.0)


func _on_tree_struck(
	tree_id: String,
	damage: float,
	width_ratio: float,
	_hp_ratio: float,
	is_wide: bool
) -> void:
	var inst: Dictionary = GameState.woodcutting.get_tree_instance(tree_id)
	var pos: Vector3 = inst.get("world_pos", _get_player_head_pos()) + Vector3(0.0, 1.15, 0.0)
	play_spatial_sfx(_sfx_chop_hit, pos, -0.5 if is_wide else -3.5)
	spawn_woodchips(pos, roundi(lerpf(7.0, 26.0, width_ratio)))
	spawn_cut_damage_popup(pos + Vector3(0.0, 0.35, 0.0), damage, is_wide)


func spawn_cut_damage_popup(start_pos: Vector3, damage: float, is_wide: bool) -> void:
	var lbl := Label3D.new()
	lbl.text = "-%d WIDE!" % roundi(damage) if is_wide else "-%d" % roundi(damage)
	lbl.font_size = 36 if is_wide else 28
	lbl.pixel_size = 0.0034
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color(1.0, 0.84, 0.22, 1.0) if is_wide else Color(0.86, 0.92, 0.96, 0.95)
	lbl.outline_modulate = Color(0.04, 0.04, 0.04, 1.0)
	lbl.outline_size = 7
	lbl.position = start_pos
	add_child(lbl)

	var tw: Tween = create_tween()
	tw.tween_property(lbl, "position", start_pos + Vector3(0.0, 0.65, 0.0), 0.75)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.75)
	tw.finished.connect(lbl.queue_free)


func _on_log_chopped(tree_id: String, _log_id: String, xp_awarded: float) -> void:
	var inst: Dictionary = GameState.woodcutting.get_tree_instance(tree_id)
	var pos: Vector3 = inst.get("world_pos", _get_player_head_pos()) + Vector3(0.0, 1.15, 0.0)
	spawn_floating_xp_drop(pos + Vector3(0.0, 0.78, 0.0), xp_awarded, "Woodcutting")


func _on_rock_struck(rock_id: String, dmg: float, ratio: float, _hp: float, is_overhead: bool) -> void:
	var inst: Dictionary = GameState.mining.get_rock_instance(rock_id)
	var pos: Vector3 = inst.get("world_pos", _get_player_head_pos()) + Vector3(0.0, 0.65, 0.0)
	play_spatial_sfx(_sfx_mine_clink, pos, -0.5 if is_overhead else -3.5)
	spawn_woodchips(pos, roundi(lerpf(6.0, 20.0, ratio)))
	spawn_cut_damage_popup(pos + Vector3(0.0, 0.45, 0.0), dmg, is_overhead)


func _on_ore_mined(rock_id: String, _ore_id: String, xp_awarded: float) -> void:
	var inst: Dictionary = GameState.mining.get_rock_instance(rock_id)
	var pos: Vector3 = inst.get("world_pos", _get_player_head_pos()) + Vector3(0.0, 1.10, 0.0)
	spawn_floating_xp_drop(pos, xp_awarded, "Mining")


func _on_fish_cast_splash(_spot: String, _tool: String, wpos: Vector3) -> void:
	play_spatial_sfx(_sfx_water_splash, wpos, -3.5)


func _on_fish_bite_splash(_spot: String, _tool: String, wpos: Vector3) -> void:
	# Loud distinct splash + chime cue so player knows to pull net or yank rod!
	play_spatial_sfx(_sfx_water_splash, wpos, 1.0)
	play_spatial_sfx(_sfx_ready_chime, _get_player_head_pos(), -2.0)


func _on_fish_caught(_spot: String, fish_id: String, xp_awarded: float, wpos: Vector3) -> void:
	play_spatial_sfx(_sfx_water_splash, wpos, -1.0)
	spawn_floating_xp_drop(wpos + Vector3(0.0, 1.0, 0.0), xp_awarded, "Fishing")
	GameState.status_notification.emit("Caught %s!" % GameState.item_db.get_display_name(fish_id), false)


func _on_melee_hit(_tid: String, damage: int, style: String, _ratio: float, wpos: Vector3) -> void:
	play_spatial_sfx(_sfx_chop_hit, wpos, -1.0)
	spawn_hitsplat(wpos + Vector3(0.0, 0.4, 0.0), damage, style.to_upper())


func _on_ranged_hit(_tid: String, damage: int, _ratio: float, wpos: Vector3) -> void:
	play_spatial_sfx(_sfx_bow_twang, wpos, -1.0)
	spawn_hitsplat(wpos + Vector3(0.0, 0.4, 0.0), damage, "RANGED")


func _on_player_blocked(attacker_name: String) -> void:
	var pos: Vector3 = _get_player_head_pos() + Vector3(0.0, -0.1, -0.5)
	play_spatial_sfx(_sfx_shield_block, pos, 0.5)
	spawn_banner_toast(pos, "BLOCKED %s!" % attacker_name, Color(0.35, 0.88, 1.0))


func _on_player_damaged(attacker_name: String, damage: int, hp_left: int) -> void:
	var pos: Vector3 = _get_player_head_pos()
	play_spatial_sfx(_sfx_chop_miss, pos, 0.0)
	GameState.status_notification.emit("%s hit you for %d! (%d HP)" % [attacker_name, damage, hp_left], true)


func spawn_hitsplat(start_pos: Vector3, damage: int, style_tag: String) -> void:
	var lbl := Label3D.new()
	lbl.text = "%d  [%s]" % [damage, style_tag]
	lbl.font_size = 42
	lbl.pixel_size = 0.0038
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color(1.0, 0.22, 0.16, 1.0) if damage > 0 else Color(0.25, 0.62, 1.0, 1.0)
	lbl.outline_modulate = Color.BLACK
	lbl.outline_size = 9
	lbl.position = start_pos
	add_child(lbl)
	var tw: Tween = create_tween()
	tw.tween_property(lbl, "position", start_pos + Vector3(0.0, 0.75, 0.0), 0.95)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.95)
	tw.finished.connect(lbl.queue_free)


func spawn_banner_toast(start_pos: Vector3, text_msg: String, col: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = text_msg
	lbl.font_size = 38
	lbl.pixel_size = 0.0034
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = col
	lbl.outline_size = 8
	lbl.position = start_pos
	add_child(lbl)
	var tw: Tween = create_tween()
	tw.tween_property(lbl, "position", start_pos + Vector3(0.0, 0.55, 0.0), 1.0)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 1.0)
	tw.finished.connect(lbl.queue_free)


func _on_chop_missed(tree_id: String, _chance: float) -> void:
	var inst: Dictionary = GameState.woodcutting.get_tree_instance(tree_id)
	var pos: Vector3 = inst.get("world_pos", _get_player_head_pos()) + Vector3(0.0, 1.10, 0.0)
	play_spatial_sfx(_sfx_chop_miss, pos, -5.0)
	spawn_woodchips(pos, 6)


func _on_tree_depleted(tree_id: String, _respawn_ticks: int) -> void:
	var inst: Dictionary = GameState.woodcutting.get_tree_instance(tree_id)
	var pos: Vector3 = inst.get("world_pos", _get_player_head_pos()) + Vector3(0.0, 0.8, 0.0)
	play_spatial_sfx(_sfx_tree_fall, pos, -1.0)


func _on_status_notification(_msg: String, is_warning: bool) -> void:
	if is_warning:
		play_spatial_sfx(_sfx_warn_chime, _get_player_head_pos(), -6.0)


func _on_level_up(skill_name: String, new_level: int) -> void:
	var overhead: Vector3 = _get_player_head_pos() + Vector3(0.0, 0.75, 0.0)
	play_spatial_sfx(_sfx_level_up, overhead, 0.0)
	spawn_level_up_fireworks(overhead, skill_name, new_level)


func spawn_floating_xp_drop(start_pos: Vector3, xp_amount: float, skill_name: String = "Woodcutting") -> void:
	var drop_root := Node3D.new()
	drop_root.position = start_pos
	add_child(drop_root)

	var skill_tex: Texture2D = OsrsUiAssets.get_skill_icon(skill_name)
	if skill_tex != null:
		var sp := Sprite3D.new()
		sp.texture = skill_tex
		sp.pixel_size = 0.0085
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.no_depth_test = true
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.position = Vector3(-0.22, 0.0, 0.0)
		drop_root.add_child(sp)

	var lbl := Label3D.new()
	lbl.text = (
		"+%d" % roundi(xp_amount)
		if is_equal_approx(xp_amount, roundf(xp_amount))
		else "+%.1f" % xp_amount
	)
	lbl.font_size = 42
	lbl.pixel_size = 0.0038
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.modulate = Color(1.0, 0.96, 0.90, 1.0)
	lbl.outline_modulate = Color(0.04, 0.04, 0.04, 1.0)
	lbl.outline_size = 9
	lbl.position = Vector3(0.06, 0.0, 0.0)
	drop_root.add_child(lbl)

	var tw: Tween = create_tween()
	tw.tween_property(drop_root, "position", start_pos + Vector3(0.0, 1.25, 0.0), 1.55)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 1.55)
	tw.finished.connect(drop_root.queue_free)


func spawn_woodchips(impact_pos: Vector3, count: int = 14) -> void:
	var particles := CPUParticles3D.new()
	particles.position = impact_pos
	particles.emitting = false
	particles.one_shot = true
	particles.amount = count
	particles.lifetime = 0.55
	particles.explosiveness = 0.92
	var chip_mesh := BoxMesh.new()
	chip_mesh.size = Vector3(0.045, 0.025, 0.065)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.54, 0.37, 0.19)
	mat.roughness = 0.95
	chip_mesh.material = mat
	particles.mesh = chip_mesh
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 115.0
	particles.initial_velocity_min = 1.6
	particles.initial_velocity_max = 3.4
	particles.gravity = Vector3(0.0, -8.5, 0.0)
	add_child(particles)
	particles.emitting = true
	get_tree().create_timer(0.85).timeout.connect(particles.queue_free)


func spawn_level_up_fireworks(overhead_pos: Vector3, skill_name: String, new_level: int) -> void:
	var particles := CPUParticles3D.new()
	particles.position = overhead_pos
	particles.emitting = false
	particles.one_shot = true
	particles.amount = 36
	particles.lifetime = 1.25
	particles.explosiveness = 0.88
	var spark := BoxMesh.new()
	spark.size = Vector3(0.06, 0.06, 0.06)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.84, 0.24)
	spark.material = mat
	particles.mesh = spark
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 140.0
	particles.initial_velocity_min = 2.4
	particles.initial_velocity_max = 4.8
	particles.gravity = Vector3(0.0, -4.2, 0.0)
	add_child(particles)
	particles.emitting = true

	var banner := Label3D.new()
	banner.text = "Congratulations! %s level %d!" % [skill_name, new_level]
	banner.font_size = 42
	banner.pixel_size = 0.0040
	banner.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	banner.no_depth_test = true
	banner.modulate = Color(1.0, 0.88, 0.22, 1.0)
	banner.outline_size = 10
	banner.position = overhead_pos + Vector3(0.0, 0.2, 0.0)
	add_child(banner)

	var tw: Tween = create_tween()
	tw.tween_property(banner, "position", overhead_pos + Vector3(0.0, 1.35, 0.0), 2.4)
	tw.parallel().tween_property(banner, "modulate:a", 0.0, 2.4)
	tw.finished.connect(func() -> void:
		banner.queue_free()
		if is_instance_valid(particles):
			particles.queue_free()
	)
