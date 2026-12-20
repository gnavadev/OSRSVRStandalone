class_name SimTestSuite
extends RefCounted
## Automated deterministic verification suite for Project Gielinor VR (Modules 0-5).
## Validates scale constants, 0.6s TickClock, all 17 OSRS XP checkpoints,
## 2025 Run Energy rebalance formulas, Lumbridge 50_50 TileGrid, 28-slot Inventory,
## Readiness Bar 150ms early-swing buffer & Rhythm Assist, /256 Woodcutting rates,
## Forestry tree despawn/regen/depletion, and the complete Lv 1 -> Lv 15 MVP loop.

var passed_count: int = 0
var failed_count: int = 0
var failures: Array[String] = []


func _assert_true(cond: bool, label: String) -> void:
	if cond:
		passed_count += 1
	else:
		failed_count += 1
		var msg: String = "FAIL: %s" % label
		failures.append(msg)
		push_error(msg)


func _assert_eq_int(actual: int, expected: int, label: String) -> void:
	_assert_true(
		actual == expected,
		"%s (expected %d, got %d)" % [label, expected, actual]
	)


func _assert_approx(actual: float, expected: float, tol: float, label: String) -> void:
	_assert_true(
		absf(actual - expected) <= tol,
		"%s (expected %.4f +/- %.4f, got %.4f)" % [label, expected, tol, actual]
	)


func run_all() -> bool:
	print("=== Project Gielinor VR: Deterministic Simulation Test Suite ===")
	_test_scale_and_tick_clock()
	_test_osrs_xp_curve_checkpoints()
	_test_2025_run_energy_and_weight()
	_test_lumbridge_50_50_tile_grid()
	_test_28_slot_inventory_and_persistence()
	_test_readiness_bar_buffer_and_rhythm_assist()
	_test_woodcutting_math_and_forestry_timers()
	_test_vr_wide_swing_cutting_power()
	_test_starter_testing_inventory_and_equipment()
	_test_mining_overhead_swing_system()
	_test_fishing_net_and_rod_mechanics()
	_test_melee_styles_shield_block_and_ranged()
	_test_avatar_arm_ik_and_height_scaling()
	_test_end_to_end_mvp_progression_loop()

	print(
		"=== Test Summary: %d PASSED, %d FAILED ==="
		% [passed_count, failed_count]
	)
	return failed_count == 0


func _test_scale_and_tick_clock() -> void:
	_assert_approx(SimConstants.TILE_SIZE_METERS, 1.20, 0.0001, "PRD Lock 1.20 m/tile")
	_assert_approx(SimConstants.OSRS_UNIT_TO_METERS, 0.009375, 0.000001, "1.20 / 128 OSRS unit scale")

	var clock_script: GDScript = load("res://src/sim/tick_clock.gd") as GDScript
	var clock: Node = clock_script.new()
	clock.call("advance_delta", 0.300)
	_assert_eq_int(int(clock.get("current_tick")), 0, "TickClock 300ms -> tick 0")
	_assert_approx(float(clock.call("get_tick_progress")), 0.50, 0.001, "TickClock 300ms -> 50% progress")
	clock.call("advance_delta", 0.300)
	_assert_eq_int(int(clock.get("current_tick")), 1, "TickClock 600ms -> tick 1")
	clock.call("step_ticks", 1000)
	_assert_eq_int(int(clock.get("current_tick")), 1001, "TickClock step_ticks(1000)")
	clock.free()


func _test_osrs_xp_curve_checkpoints() -> void:
	var sm := SkillManager.new()
	var checkpoints: Dictionary = {
		2: 83,
		5: 388,
		10: 1154,
		15: 2411,
		20: 4470,
		30: 13363,
		40: 37224,
		41: 41171,
		50: 101333,
		60: 273742,
		61: 302288,
		70: 737627,
		75: 1210421,
		80: 1986068,
		90: 5346332,
		92: 6517253,
		99: 13034431,
	}
	for lvl_key in checkpoints.keys():
		var lvl: int = int(lvl_key)
		var expected_xp: int = int(checkpoints[lvl_key])
		_assert_eq_int(sm.get_xp_for_level(lvl), expected_xp, "OSRS XP Table Level %d" % lvl)

	_assert_eq_int(sm.get_level("Hitpoints"), 10, "Fresh profile Hitpoints Lv 10")
	_assert_eq_int(sm.get_display_xp("Hitpoints"), 1154, "Fresh profile Hitpoints 1154 XP")
	_assert_eq_int(sm.get_level("Woodcutting"), 1, "Fresh profile Woodcutting Lv 1")

	# Fractional Oak XP (37.5 + 37.5 = 75.0; + 8.0 = 83.0 -> Lv 2!)
	sm.add_xp("Woodcutting", 37.5)
	sm.add_xp("Woodcutting", 37.5)
	_assert_eq_int(sm.get_display_xp("Woodcutting"), 75, "Two Oak logs = exact 75 XP")
	sm.add_xp("Woodcutting", 8.0)
	_assert_eq_int(sm.get_level("Woodcutting"), 2, "83 XP reaches Woodcutting Lv 2")


func _test_2025_run_energy_and_weight() -> void:
	# Verified PRD Section 4.5 & Module 2 Gate benchmarks
	_assert_approx(
		RunEnergySystem.calculate_drain_per_tick(0.0, 1),
		59.80,
		0.01,
		"2025 Run Drain at Agi 1 / 0 kg == 59.80/t"
	)
	_assert_approx(
		RunEnergySystem.calculate_drain_per_tick(64.0, 1),
		126.58,
		0.01,
		"2025 Run Drain at Agi 1 / 64 kg == 126.58/t"
	)
	_assert_approx(
		RunEnergySystem.calculate_drain_per_tick(120.0, 1),
		126.58,
		0.01,
		"Weight clamps at 64 kg max"
	)
	_assert_approx(
		RunEnergySystem.calculate_drain_per_tick(-10.0, 1),
		59.80,
		0.01,
		"Negative weight clamps at 0 kg"
	)
	_assert_approx(
		RunEnergySystem.calculate_drain_per_tick(0.0, 70),
		46.00,
		0.01,
		"2025 Run Drain at Agi 70 / 0 kg == 46.00/t"
	)
	_assert_approx(
		RunEnergySystem.calculate_drain_per_tick(0.0, 99),
		40.20,
		0.01,
		"2025 Run Drain at Agi 99 / 0 kg == 40.20/t"
	)
	_assert_approx(
		RunEnergySystem.calculate_regen_per_tick(1, false),
		15.0,
		0.001,
		"2025 Run Regen at Agi 1 == 15/t"
	)
	_assert_approx(
		RunEnergySystem.calculate_regen_per_tick(70, false),
		22.0,
		0.001,
		"2025 Run Regen at Agi 70 == 22/t"
	)
	_assert_approx(
		RunEnergySystem.calculate_regen_per_tick(99, false),
		24.0,
		0.001,
		"2025 Run Regen at Agi 99 == 24/t"
	)

	var re := RunEnergySystem.new()
	re.process_tick(0.8, 0.0, 1, 1.20)
	_assert_approx(re.energy, 10000.0, 0.01, "Displacement <= 1.20m does not drain run energy")
	re.process_tick(2.4, 0.0, 1, 1.20)
	_assert_approx(re.energy, 10000.0 - 59.80, 0.02, "Displacement > 1.20m drains 1 tick of run energy")


func _test_lumbridge_50_50_tile_grid() -> void:
	var tg := TileGrid.new()
	var loaded: bool = tg.load_from_json_file("res://private_assets/osrs/maps/50_50.json")
	_assert_true(loaded, "Lumbridge 50_50.json loads cleanly")
	_assert_eq_int(tg.region_id, 12850, "Lumbridge region ID 12850")
	_assert_true(tg.is_walkable(tg.spawn_tile), "Lumbridge Castle Courtyard spawn tile (3222,3218) is walkable")
	_assert_true(not tg.is_walkable(Vector2i(50, 21)), "Real River Lum water channel tile is blocked")
	_assert_true(tg.is_walkable(Vector2i(44, 25)), "Real Lumbridge Bridge across River Lum is walkable")
	_assert_true(tg.trees_data.size() >= 45, "Lumbridge 50_50 has >= 45 extracted authentic OSRS trees")

	var e_gnd: Dictionary = tg.get_floor_elevation_at(10.5 * 1.20, -20.5 * 1.20, 0)
	var e_top: Dictionary = tg.get_floor_elevation_at(10.5 * 1.20, -20.5 * 1.20, 2)
	_assert_true(float(e_top["y"]) > float(e_gnd["y"]) + 4.0, "Castle 3rd-floor plane 2 sits > 4.0m above ground floor")


func _test_28_slot_inventory_and_persistence() -> void:
	var db := ItemDatabase.new()
	_assert_true(db.load_from_json_file("res://data/items.json"), "items.json loads cleanly")

	var inv := InventoryManager.new(db, 28)
	_assert_eq_int(inv.add_item("coins", 100, false), 100, "Add 100 coins")
	_assert_eq_int(inv.add_item("coins", 250, false), 250, "Stack +250 coins in same slot")
	_assert_eq_int(inv.get_used_slot_count(), 1, "Coins occupy single slot")

	_assert_eq_int(inv.add_item("logs", 27, false), 27, "Fill remaining 27 slots with non-stackable logs")
	_assert_true(inv.is_full(), "Inventory full at 28/28 slots")
	_assert_eq_int(inv.add_item("logs", 1, false), 0, "29th non-stackable log rejected")
	_assert_approx(inv.get_total_weight_kg(), 54.0, 0.01, "27 logs * 2.0 kg == 54.0 kg")

	# Noted items stack and weigh 0 kg
	inv.remove_at_slot(27, 1)
	_assert_eq_int(inv.add_item("oak_logs", 50, true), 50, "Noted Oak logs stack in 1 free slot")
	_assert_approx(inv.get_total_weight_kg(), 52.0, 0.01, "Noted logs add 0.0 kg weight")

	var test_save_path: String = "user://unit_test_profile.json"
	var ok_save: bool = SaveManager.save_profile({"inv": inv.serialize()}, test_save_path)
	_assert_true(ok_save, "SaveManager writes user://unit_test_profile.json")
	var loaded_dict: Dictionary = SaveManager.load_profile(test_save_path)
	_assert_true(loaded_dict.has("inv"), "SaveManager reads back saved JSON")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save_path))


func _test_readiness_bar_buffer_and_rhythm_assist() -> void:
	var rc := ReadinessController.new()
	rc.set_required_ticks(4, false) # Start at 0/4 CHARGING

	var discharged_count: int = 0
	var counter_box: Array[int] = [0]
	rc.strike_discharged.connect(func(_tid: String, _auto: bool) -> void:
		counter_box[0] += 1
	)

	# 1. Jitter rejection when ready
	for _i in range(4):
		rc.on_tick_advanced()
	_assert_true(rc.state == ReadinessController.State.READY, "Gauge reaches READY after 4 ticks")
	var jitter_ok: bool = rc.register_physical_strike("tree_1", 1.1, 15.0, 0.0)
	_assert_true(not jitter_ok, "Low velocity/arc wrist jitter rejected")

	# 2. Valid physical swing discharges and resets to 0
	var swing_ok: bool = rc.register_physical_strike("tree_1", 2.6, 48.0, 0.0)
	_assert_true(swing_ok and counter_box[0] == 1, "Valid physical swing discharges READY gauge")
	_assert_eq_int(rc.elapsed_ticks, 0, "Gauge resets elapsed_ticks to 0")

	# 3. 150 ms Early-Swing Input Buffer: at tick 3/4 with progress 0.80 -> 0.20 * 0.6s = 0.12s (<= 0.15s!)
	for _i in range(3):
		rc.on_tick_advanced()
	var too_early: bool = rc.register_physical_strike("tree_1", 2.5, 45.0, 0.20)
	_assert_true(not too_early, "Swing 480ms early is not buffered")
	var buf_ok: bool = rc.register_physical_strike("tree_1", 2.5, 45.0, 0.80)
	_assert_true(buf_ok and rc.pending_buffered_strike, "Swing 120ms early enters BUFFERED_READY")
	rc.on_tick_advanced()
	discharged_count = counter_box[0]
	_assert_eq_int(discharged_count, 2, "Buffered strike auto-discharges on exact 4th tick boundary")

	# 4. Rhythm Assist toggle & cancellation
	rc.set_mode(ReadinessController.Mode.RHYTHM_ASSIST)
	rc.set_required_ticks(4, true)
	rc.update_rhythm_proximity(true, "tree_1")
	_assert_true(rc.register_physical_strike("tree_1", 2.4, 40.0, 0.0), "Rhythm Assist opening chop")
	for _i in range(4):
		rc.on_tick_advanced()
	_assert_eq_int(counter_box[0], 4, "Rhythm Assist auto-discharges subsequent 4-tick cycle")
	rc.update_rhythm_proximity(false, "")
	for _i in range(4):
		rc.on_tick_advanced()
	_assert_eq_int(counter_box[0], 4, "Pulling axe away cancels Rhythm Assist immediately")


func _test_woodcutting_math_and_forestry_timers() -> void:
	var db := ItemDatabase.new()
	db.load_from_json_file("res://data/items.json")
	var sm := SkillManager.new()
	var inv := InventoryManager.new(db, 28)
	var tg := TileGrid.new()
	tg.load_from_json_file("res://private_assets/osrs/maps/50_50.json")
	var wc := WoodcuttingSystem.new(db, sm, inv, tg)
	wc.load_from_json_file("res://data/woodcutting_rates.json")
	wc.register_trees_from_map([
		{"id": "t_norm", "tier": "normal", "tile": [20, 40], "world_pos": [24.6, 0.0, 48.6]},
		{"id": "t_oak", "tier": "oak", "tile": [21, 40], "world_pos": [25.8, 0.0, 48.6]},
		{"id": "t_willow", "tier": "willow", "tile": [22, 40], "world_pos": [27.0, 0.0, 48.6]},
	])

	# Benchmark checks from PRD Section 4.2
	_assert_true(wc.calculate_chop_chance("oak", "rune_axe", 59) < 1.0, "Oak + Rune < 100% at Lv 59")
	_assert_approx(wc.calculate_chop_chance("oak", "rune_axe", 60), 1.0, 0.0001, "Oak + Rune == 100% at Lv 60")
	var crystal_rate: float = wc.calculate_chop_chance("willow", "crystal_axe", 71)
	var bronze_rate: float = wc.calculate_chop_chance("willow", "bronze_axe", 71)
	_assert_true(crystal_rate / bronze_rate > 4.0, "Crystal axe chops > 4x faster than Bronze")

	# Level gate checks
	var oak_gate: Dictionary = wc.attempt_chop("t_oak", "bronze_axe", Vector2i(21, 41))
	_assert_true(not bool(oak_gate["ok"]), "Lv 1 player blocked from chopping Lv 15 Oak tree")
	var rune_gate: Dictionary = wc.attempt_chop("t_norm", "rune_axe", Vector2i(20, 41))
	_assert_true(not bool(rune_gate["ok"]), "Lv 1 player blocked from chopping with Lv 41 Rune axe")

	# chop with Rune axe at WC Lv 41 even though Attack Lv == 1!
	sm.set_xp_direct("Woodcutting", float(sm.get_xp_for_level(60)))
	_assert_eq_int(sm.get_level("Attack"), 1, "Attack level remains 1")

	# Normal tree single-log instant depletion & respawn
	wc.rng.seed = 42
	# Guarantee hit with Lv 60 + Rune Axe
	var norm_res: Dictionary = wc.attempt_chop("t_norm", "rune_axe", Vector2i(20, 41))
	_assert_true(bool(norm_res["log_gained"]) and bool(norm_res["depleted"]), "Normal tree depletes after 1 log")
	for _t in range(10):
		wc.on_tick_advanced()
	_assert_true(not bool(wc.get_tree_instance("t_norm")["is_depleted"]), "Normal tree respawns after 10 ticks")

	# Forestry Oak 45-tick timer: start on 1st log -> decay -> regen when idle -> stay at 0 until final log!
	var oak_1: Dictionary = wc.attempt_chop("t_oak", "rune_axe", Vector2i(21, 41))
	_assert_true(bool(oak_1["log_gained"]) and not bool(oak_1["depleted"]), "Oak stays standing after 1st log")
	_assert_eq_int(int(wc.get_tree_instance("t_oak")["remaining_despawn_ticks"]), 45, "Oak starts 45-tick Forestry timer")

	wc.set_tree_actively_chopped("t_oak", true)
	for _t in range(10):
		wc.on_tick_advanced()
	_assert_eq_int(int(wc.get_tree_instance("t_oak")["remaining_despawn_ticks"]), 35, "Oak timer decays 10 ticks to 35")

	# Player stops chopping -> regenerates 1 tick / tick!
	wc.set_tree_actively_chopped("t_oak", false)
	for _t in range(5):
		wc.on_tick_advanced()
	_assert_eq_int(int(wc.get_tree_instance("t_oak")["remaining_despawn_ticks"]), 40, "Oak timer regenerates +5 ticks to 40")

	# Resume chopping down to 0
	wc.set_tree_actively_chopped("t_oak", true)
	for _t in range(42):
		wc.on_tick_advanced()
	_assert_eq_int(int(wc.get_tree_instance("t_oak")["remaining_despawn_ticks"]), 0, "Oak timer hits 0")
	_assert_true(not bool(wc.get_tree_instance("t_oak")["is_depleted"]), "Oak stays standing at timer 0 until next log")

	var oak_final: Dictionary = wc.attempt_chop("t_oak", "rune_axe", Vector2i(21, 41))
	_assert_true(bool(oak_final["log_gained"]) and bool(oak_final["depleted"]), "Next successful Oak log roll depletes tree")


func _test_vr_wide_swing_cutting_power() -> void:
	var db := ItemDatabase.new()
	db.load_from_json_file("res://data/items.json")
	var sm := SkillManager.new()
	var inv := InventoryManager.new(db, 28)
	var tg := TileGrid.new()
	tg.load_from_json_file("res://private_assets/osrs/maps/50_50.json")
	var wc := WoodcuttingSystem.new(db, sm, inv, tg)
	wc.load_from_json_file("res://data/woodcutting_rates.json")
	wc.register_trees_from_map([
		{"id": "vr_norm_1", "tier": "normal", "tile": [22, 18], "world_pos": [27.0, 0.0, -22.2]},
		{"id": "vr_norm_2", "tier": "normal", "tile": [23, 18], "world_pos": [28.2, 0.0, -22.2]},
	])

	# Narrow wrist flick vs wide full-arm swing with Bronze Axe
	var w_flick: float = wc.calculate_swing_width_ratio(22.0, 0.20)
	var w_wide: float = wc.calculate_swing_width_ratio(110.0, 0.90)
	var p_flick: float = wc.calculate_cutting_power("bronze_axe", w_flick, 1)
	var p_wide: float = wc.calculate_cutting_power("bronze_axe", w_wide, 1)
	_assert_true(p_wide > p_flick * 2.5, "Wide VR swing deals >2.5x cutting power of narrow wrist flick")

	# Bronze Axe Lv 1 takes 3 wide swings (24 dmg each -> 60 HP) to fell a Normal tree
	var r1: Dictionary = wc.apply_physical_chop("vr_norm_1", "bronze_axe", Vector2i(22, 19), 110.0, 0.90)
	_assert_true(bool(r1["ok"]) and not bool(r1["log_gained"]), "Bronze wide chop 1 chips Normal tree without felling")
	wc.apply_physical_chop("vr_norm_1", "bronze_axe", Vector2i(22, 19), 110.0, 0.90)
	var r3: Dictionary = wc.apply_physical_chop("vr_norm_1", "bronze_axe", Vector2i(22, 19), 110.0, 0.90)
	_assert_true(bool(r3["log_gained"]) and bool(r3["depleted"]), "Bronze Axe fells Normal tree on 3rd wide swing")

	# Rune Axe at Lv 41 fells a Normal tree in 1 effortless medium swing!
	sm.set_xp_direct("Woodcutting", float(sm.get_xp_for_level(41)))
	var rune_one: Dictionary = wc.apply_physical_chop("vr_norm_2", "rune_axe", Vector2i(23, 19), 55.0, 0.45)
	_assert_true(bool(rune_one["log_gained"]) and bool(rune_one["depleted"]), "Rune Axe fells Normal tree in 1 effortless chop")


func _test_starter_testing_inventory_and_equipment() -> void:
	GameState.initialize_simulation(false)
	var expected_items: Array[String] = [
		"bronze_axe",
		"bronze_pickaxe",
		"fishing_rod",
		"small_fishing_net",
		"bronze_sword",
		"bronze_dagger",
		"bronze_warhammer",
		"wooden_shield",
		"shortbow",
		"bronze_arrow",
		"fishing_bait",
		"coins",
	]
	for item_id in expected_items:
		var has_it: bool = (
			GameState.inventory.count_item(item_id, false) > 0
			or GameState.equipped_weapon_id == item_id
			or GameState.equipped_shield_id == item_id
			or GameState.equipped_ammo_id == item_id
		)
		_assert_true(has_it, "Starter testing kit includes %s" % item_id)

	# Equipping Wooden Shield + Bronze Sword coexists; equipping 2H Shortbow unequips Shield
	var shield_slot: int = GameState.inventory.find_item_slot("wooden_shield", false)
	if shield_slot >= 0:
		_assert_true(GameState.equip_from_inventory_slot(shield_slot), "Equip Wooden Shield")
	_assert_true(GameState.equipped_shield_id == "wooden_shield", "Wooden Shield equipped in offhand")

	var bow_slot: int = GameState.inventory.find_item_slot("shortbow", false)
	_assert_true(bow_slot >= 0 and GameState.equip_from_inventory_slot(bow_slot), "Equip 2H Shortbow")
	_assert_true(GameState.equipped_weapon_id == "shortbow", "Shortbow equipped in main hand")
	_assert_true(GameState.equipped_shield_id.is_empty(), "Equipping 2H Shortbow auto-unequips Wooden Shield")

	# Re-equipping Wooden Shield auto-unequips 2H Shortbow
	var shield_slot2: int = GameState.inventory.find_item_slot("wooden_shield", false)
	_assert_true(shield_slot2 >= 0 and GameState.equip_from_inventory_slot(shield_slot2), "Re-equip Wooden Shield")
	_assert_true(GameState.equipped_weapon_id.is_empty(), "Equipping Shield auto-unequips 2H Shortbow")


func _test_mining_overhead_swing_system() -> void:
	var db := ItemDatabase.new()
	db.load_from_json_file("res://data/items.json")
	var sm := SkillManager.new()
	var inv := InventoryManager.new(db, 28)
	var tg := TileGrid.new()
	tg.load_from_json_file("res://private_assets/osrs/maps/50_50.json")
	var mining := MiningSystem.new(db, sm, inv, tg)
	_assert_true(mining.load_from_json_file("res://data/mining_rates.json"), "mining_rates.json loads cleanly")
	mining.register_rock("rock_cu_test", "copper", Vector2i(28, 12), Vector3(34.2, 0.0, -15.0))

	# Overhead wide swing deals >2.5x narrow wrist tap
	var r_small: float = mining.calculate_overhead_width_ratio(18.0, 0.14)
	var r_wide: float = mining.calculate_overhead_width_ratio(95.0, 0.72)
	var p_small: float = mining.calculate_mining_power("bronze_pickaxe", r_small, 1)
	var p_wide: float = mining.calculate_mining_power("bronze_pickaxe", r_wide, 1)
	_assert_true(p_wide > p_small * 2.5, "Wide overhead Mining swing deals >2.5x narrow tap")

	# Non-pickaxe rejected
	var bad_tool: Dictionary = mining.apply_overhead_mine("rock_cu_test", "bronze_axe", Vector2i(28, 13), 95.0, 0.72)
	_assert_true(not bool(bad_tool["ok"]), "Mining with Bronze Axe is rejected")

	# Wide overhead Bronze Pickaxe swings mine Copper ore & award 17.5 Mining XP
	var mined: bool = false
	for _i in range(6):
		var res: Dictionary = mining.apply_overhead_mine("rock_cu_test", "bronze_pickaxe", Vector2i(28, 13), 95.0, 0.72)
		if bool(res.get("ore_gained", false)):
			mined = true
			break
	_assert_true(mined, "Wide overhead Bronze Pickaxe swings mine Copper ore")
	_assert_eq_int(inv.count_item("copper_ore", false), 1, "Copper ore added to inventory")
	_assert_approx(sm.get_xp("Mining"), 17.5, 0.01, "Mining Copper awards 17.5 Mining XP")
	_assert_true(bool(mining.get_rock_instance("rock_cu_test")["is_depleted"]), "Copper rock depletes after mining")

	for _t in range(10):
		mining.on_tick_advanced()
	_assert_true(not bool(mining.get_rock_instance("rock_cu_test")["is_depleted"]), "Copper rock respawns after cooldown")


func _test_fishing_net_and_rod_mechanics() -> void:
	var db := ItemDatabase.new()
	db.load_from_json_file("res://data/items.json")
	var sm := SkillManager.new()
	var inv := InventoryManager.new(db, 28)
	inv.add_item("fishing_bait", 10, false)
	var fish := FishingSystem.new(db, sm, inv)

	# 1. Small Fishing Net: cast -> early haul escapes -> re-cast -> wait for splash -> haul catches shrimps
	_assert_true(fish.start_cast("spot_1", "small_fishing_net", Vector3(52.0, 0.0, -24.0)), "Cast Small Fishing Net")
	var early: Dictionary = fish.attempt_haul("small_fishing_net")
	_assert_true(not bool(early["caught"]), "Hauling Net before splash cue does not catch fish")

	_assert_true(fish.start_cast("spot_1", "small_fishing_net", Vector3(52.0, 0.0, -24.0)), "Re-cast Small Fishing Net")
	fish.process_delta(4.0)
	_assert_true(fish.state == FishingSystem.State.BITE_READY, "Net enters BITE_READY after splash cue")
	var net_catch: Dictionary = fish.attempt_haul("small_fishing_net")
	_assert_true(bool(net_catch["caught"]) and str(net_catch["fish_id"]) == "raw_shrimps", "Net haul catches Raw Shrimps")
	_assert_eq_int(inv.count_item("raw_shrimps", false), 1, "Raw Shrimps added to inventory")
	_assert_approx(sm.get_xp("Fishing"), 10.0, 0.01, "Raw Shrimps awards 10 Fishing XP")

	# 2. Fishing Rod: cast -> wait for splash -> upward haul catches Raw Sardine & consumes 1 bait
	_assert_true(fish.start_cast("spot_2", "fishing_rod", Vector3(52.0, 0.0, -28.0)), "Cast Fishing Rod")
	fish.process_delta(4.0)
	var rod_catch: Dictionary = fish.attempt_haul("fishing_rod")
	_assert_true(bool(rod_catch["caught"]) and str(rod_catch["fish_id"]) == "raw_sardine", "Rod yank catches Raw Sardine")
	_assert_eq_int(inv.count_item("fishing_bait", false), 9, "Fishing Rod consumes 1 Fishing Bait")
	_assert_approx(sm.get_xp("Fishing"), 30.0, 0.01, "Raw Sardine awards +20 Fishing XP (total 30)")


func _test_melee_styles_shield_block_and_ranged() -> void:
	var db := ItemDatabase.new()
	db.load_from_json_file("res://data/items.json")
	var sm := SkillManager.new()
	var combat := CombatSystem.new(db, sm)

	# 1. Directional melee style classification
	_assert_true(CombatSystem.classify_melee_style(0.55, 0.12, 0.05) == "crush", "Overhead swing classifies as Crush")
	_assert_true(CombatSystem.classify_melee_style(0.10, 0.58, 0.06) == "slash", "Sideways swing classifies as Slash")
	_assert_true(CombatSystem.classify_melee_style(0.05, 0.08, 0.48) == "stab", "Forward thrust classifies as Stab")

	# 2. Stab length scales damage & weapon preferred style bonuses
	var short_stab: Dictionary = combat.resolve_melee_strike("goblin_1", "bronze_dagger", 0.04, 0.05, 0.18, 12.0, Vector3.ZERO)
	var long_stab: Dictionary = combat.resolve_melee_strike("goblin_1", "bronze_dagger", 0.04, 0.05, 0.65, 12.0, Vector3.ZERO)
	_assert_true(int(long_stab["damage"]) > int(short_stab["damage"]), "Longer forward stab deals more damage than short poke")

	var wh_crush: int = combat.calculate_melee_damage("bronze_warhammer", "crush", 0.85)
	var wh_stab: int = combat.calculate_melee_damage("bronze_warhammer", "stab", 0.85)
	_assert_true(wh_crush > wh_stab, "Warhammer deals higher damage with Crush than Stab")

	# 3. Active Raise-Shield blocking negates 100% damage and grants 12 Defence XP
	var blocked: Dictionary = combat.resolve_incoming_monster_attack("Goblin", 3, true, true, 10)
	_assert_true(bool(blocked["blocked"]) and int(blocked["damage_taken"]) == 0, "Raised Wooden Shield blocks 100% of Goblin attack")
	_assert_approx(sm.get_xp("Defence"), 12.0, 0.01, "Successful Shield block awards 12 Defence XP")
	var unblocked: Dictionary = combat.resolve_incoming_monster_attack("Goblin", 3, false, true, 10)
	_assert_true(not bool(unblocked["blocked"]) and int(unblocked["hp_remaining"]) == 7, "Lowered Shield takes Goblin damage")

	# 4. Ranged Bow & Arrow hit scales with draw & awards Ranged + Hitpoints XP
	var r_low: Dictionary = combat.resolve_ranged_hit("goblin_1", "shortbow", "bronze_arrow", 0.15, Vector3.ZERO)
	var r_full: Dictionary = combat.resolve_ranged_hit("goblin_1", "shortbow", "bronze_arrow", 1.0, Vector3.ZERO)
	_assert_true(int(r_full["damage"]) > int(r_low["damage"]), "Full bow draw deals more damage than partial draw")
	_assert_true(sm.get_xp("Ranged") > 0.0, "Ranged arrow hit awards Ranged XP")


func _test_avatar_arm_ik_and_height_scaling() -> void:
	var shoulder := Vector3(-0.20, 1.34, 0.0)
	var wrist := Vector3(-0.32, 1.08, -0.40)
	var pole := Vector3(-0.55, 0.80, 0.30)
	var elbow: Vector3 = AvatarArmIK.solve_two_bone_elbow(shoulder, wrist, pole, 0.29, 0.27)
	_assert_approx(shoulder.distance_to(elbow), 0.29, 0.005, "2-bone IK preserves exact upper-arm length")
	_assert_approx(elbow.distance_to(wrist), 0.27, 0.005, "2-bone IK reaches exact wrist target")
	_assert_true(elbow.y < shoulder.y, "Elbow bends naturally downward toward pole hint")


func _test_end_to_end_mvp_progression_loop() -> void:
	# Simulates full Module 5 MVP Viability Gate:
	# Spawn in Lumbridge -> draw Bronze Axe from Satchel -> chop Normal trees to Lv 15 ->
	# manage 28-slot Satchel by dropping logs -> move to Lumbridge Oak tree -> chop Oak logs!
	GameState.initialize_simulation(false)
	GameState.woodcutting.rng.seed = 2026

	var axe_slot: int = GameState.inventory.find_item_slot("bronze_axe", false)
	_assert_true(axe_slot >= 0, "Fresh player has Bronze Axe in Satchel")
	_assert_true(GameState.equip_from_inventory_slot(axe_slot), "Player draws Bronze Axe from Satchel")
	_assert_true(GameState.equipped_weapon_id == "bronze_axe", "Bronze Axe equipped")

	# Find first Normal tree and first Oak tree in real Lumbridge 50_50
	var first_norm_id: String = ""
	var first_oak_id: String = ""
	for tid in GameState.woodcutting.get_all_tree_ids():
		var inst_chk: Dictionary = GameState.woodcutting.get_tree_instance(tid)
		if first_norm_id.is_empty() and str(inst_chk["tier"]) == "normal":
			first_norm_id = tid
		elif first_oak_id.is_empty() and str(inst_chk["tier"]) == "oak":
			first_oak_id = tid

	var norm_inst: Dictionary = GameState.woodcutting.get_tree_instance(first_norm_id)
	var norm_tile: Vector2i = norm_inst["tile"]
	GameState.report_player_world_position(
		SimConstants.tile_to_world_center(norm_tile + Vector2i(-1, 0), 0.0),
		0
	)

	var safety_ticks: int = 0
	var dropped_bundles: int = 0
	while GameState.skills.get_level("Woodcutting") < 15 and safety_ticks < 6000:
		if GameState.inventory.is_full():
			for s_idx in range(GameState.inventory.max_slots):
				var sd: Dictionary = GameState.inventory.get_slot(s_idx)
				if not sd.is_empty() and str(sd["item_id"]) == "logs":
					GameState.drop_inventory_slot_to_ground(s_idx, Vector3(30.0, 0.0, -22.0))
					dropped_bundles += 1
		if not bool(GameState.woodcutting.get_tree_instance(first_norm_id)["is_depleted"]):
			if GameState.readiness.state == ReadinessController.State.READY:
				GameState.readiness.register_physical_strike(first_norm_id, 3.0, 55.0, 0.0)
		TickClock.step_ticks(1)
		safety_ticks += 1

	_assert_true(
		GameState.skills.get_level("Woodcutting") >= 15,
		"Player reaches Woodcutting Level 15 chopping Lumbridge Normal trees"
	)
	_assert_true(dropped_bundles > 0, "Player managed 28-slot Satchel capacity by dropping logs")

	var oak_inst: Dictionary = GameState.woodcutting.get_tree_instance(first_oak_id)
	var oak_tile: Vector2i = oak_inst["tile"]
	GameState.report_player_world_position(
		SimConstants.tile_to_world_center(oak_tile + Vector2i(-1, 0), 0.0),
		0
	)
	for s_idx in range(GameState.inventory.max_slots):
		var sd: Dictionary = GameState.inventory.get_slot(s_idx)
		if not sd.is_empty() and str(sd["item_id"]) == "logs":
			GameState.drop_inventory_slot_to_ground(s_idx, Vector3(30.0, 0.0, -24.0))
			break

	var oak_chopped: bool = false
	var oak_ticks: int = 0
	while not oak_chopped and oak_ticks < 400:
		if GameState.readiness.state == ReadinessController.State.READY:
			GameState.readiness.register_physical_strike(first_oak_id, 3.2, 60.0, 0.0)
		if GameState.inventory.count_item("oak_logs", false) > 0:
			oak_chopped = true
			break
		TickClock.step_ticks(1)
		oak_ticks += 1

	_assert_true(oak_chopped, "Lv 15+ player successfully chops Oak logs in Lumbridge")

	# Reset clean starter profile so subsequent interactive launch starts fresh
	GameState.initialize_simulation(false)
	TickClock.reset_clock()
