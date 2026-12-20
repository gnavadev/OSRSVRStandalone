extends Node3D
## Runs SimTestSuite (all simulation & VR mechanics assertions) + captures 3 GPU screenshots:
##  1. shot_avatar_3p.png     - 3rd-person OSRS Base Player Character Model + Wooden Shield
##  2. shot_rocks_goblins.png - Copper/Tin Mining Rocks, Training Goblins, & River Lum Fishing Spots
##  3. shot_wrist_menu.png    - Unified OSRS Wrist Menu (Bag 28 / Equip / Skills / Orbs)

var _phase: int = 0
var _frames_ran: int = 0
var _main_inst: Node3D = null
var _all_ok: bool = true


func _ready() -> void:
	var suite := SimTestSuite.new()
	if not suite.run_all():
		_all_ok = false

	var report_lines: Array[String] = [
		"PASSED: %d" % suite.passed_count,
		"FAILED: %d" % suite.failed_count,
	]
	for f in suite.failures:
		report_lines.append(f)
	var f_out := FileAccess.open("res://.godot/test_report.txt", FileAccess.WRITE)
	if f_out != null:
		f_out.store_string("\n".join(report_lines) + "\n")
		f_out.close()

	var packed: PackedScene = load("res://scenes/main.tscn") as PackedScene
	_main_inst = packed.instantiate() as Node3D
	add_child(_main_inst)
	_phase = 1


func _physics_process(_delta: float) -> void:
	if _phase != 1:
		return
	_frames_ran += 1
	var rig: XrPlayerRig = _main_inst.get_node_or_null("XrPlayerRig") as XrPlayerRig

	if _frames_ran == 14:
		# Shot 1: 3rd-person view showing OSRS base player character model + Wooden Shield + Castle!
		if rig != null:
			var sh_slot: int = GameState.inventory.find_item_slot("wooden_shield", false)
			if sh_slot >= 0:
				GameState.equip_from_inventory_slot(sh_slot)
			rig._toggle_third_person_camera()
			rig.rotation.y = deg_to_rad(100.0)
	elif _frames_ran == 20:
		_save_shot("res://.godot/shot_avatar_3p.png")
		# Shot 2: 1st-person view outside East Gate looking at Copper/Tin Mining Rocks & Training Goblins!
		if rig != null:
			rig._toggle_third_person_camera()
			var c: Vector3 = SimConstants.tile_to_world_center(Vector2i(32, 19), 0.0)
			var elev: Dictionary = GameState.tile_grid.get_floor_elevation_at(c.x, c.z, 0)
			rig.global_position = Vector3(c.x, float(elev["y"]), c.z)
			rig.rotation.y = deg_to_rad(-130.0)
	elif _frames_ran == 26:
		_save_shot("res://.godot/shot_rocks_goblins.png")
		# Shot 3: Unified OSRS Wrist Menu (Bag 28 showing all starter testing items!)
		if rig != null:
			rig.rotation.y = deg_to_rad(-85.0)
			rig._toggle_desktop_wrist_bracer()
			rig.wrist_bracer.switch_tab(WristBracer.Tab.INVENTORY)
	elif _frames_ran == 32:
		_save_shot("res://.godot/shot_wrist_menu.png")
		print("=== ALL SIM TESTS & 7-FEATURE SCREENSHOTS COMPLETE ===")
	elif _frames_ran >= 90:
		get_tree().quit(0 if _all_ok else 1)


func _save_shot(res_path: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(ProjectSettings.globalize_path(res_path))
