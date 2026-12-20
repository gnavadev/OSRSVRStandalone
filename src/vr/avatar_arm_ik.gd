class_name AvatarArmIK
extends Node3D
## Analytical 2-bone VR Arm IK with authentic low-poly OSRS arm/forearm/wristband/hand geometry.
## Connects the OSRS player character's shoulders directly to the human's tracked left/right wrists
## so held tools, shields, and the Flip-Wrist Rune Bracer sit on BOTH the human and avatar wrists.

var is_left: bool = true
var upper_len: float = 0.29
var fore_len: float = 0.27

var _upper_root: Node3D
var _fore_root: Node3D
var _hand_root: Node3D

var _upper_sleeve: MeshInstance3D
var _upper_bicep: MeshInstance3D
var _fore_skin: MeshInstance3D
var _wrist_cuff: MeshInstance3D
var _hand_palm: MeshInstance3D


func setup(p_is_left: bool) -> void:
	is_left = p_is_left
	name = "OsrsLeftArmIK" if is_left else "OsrsRightArmIK"
	top_level = true

	var mat_shirt := _make_osrs_mat(Color(0.45, 0.45, 0.22))
	var mat_skin := _make_osrs_mat(Color(0.84, 0.67, 0.54))
	var mat_cuff := _make_osrs_mat(Color(0.60, 0.72, 0.84))

	_upper_root = Node3D.new()
	_upper_root.name = "UpperArm"
	add_child(_upper_root)

	_upper_sleeve = _make_limb_box(Vector3(0.095, 0.095, 1.0), mat_shirt)
	_upper_root.add_child(_upper_sleeve)
	_upper_bicep = _make_limb_box(Vector3(0.078, 0.078, 1.0), mat_skin)
	_upper_root.add_child(_upper_bicep)

	_fore_root = Node3D.new()
	_fore_root.name = "Forearm"
	add_child(_fore_root)

	_fore_skin = _make_limb_box(Vector3(0.068, 0.068, 1.0), mat_skin)
	_fore_root.add_child(_fore_skin)
	_wrist_cuff = _make_limb_box(Vector3(0.074, 0.074, 1.0), mat_cuff)
	_fore_root.add_child(_wrist_cuff)

	_hand_root = Node3D.new()
	_hand_root.name = "Hand"
	add_child(_hand_root)

	_hand_palm = _make_limb_box(Vector3(0.070, 0.048, 0.092), mat_skin)
	_hand_palm.position = Vector3(0.0, 0.0, -0.028)
	_hand_root.add_child(_hand_palm)


func update_arm(
	shoulder_world: Vector3,
	wrist_transform: Transform3D,
	pole_hint_world: Vector3,
	avatar_scale: float
) -> void:
	if _upper_root == null or _fore_root == null or _hand_root == null:
		return

	# Scale segment lengths proportionally with the human's height
	var s_ratio: float = clampf(avatar_scale / 1.123, 0.72, 1.45)
	upper_len = 0.29 * s_ratio
	fore_len = 0.27 * s_ratio

	# Place the avatar wrist pivot slightly behind the controller grip center so the hand
	# wraps around the controller and the forearm aligns cleanly with the wrist bracer.
	var wrist_world: Vector3 = wrist_transform.origin + wrist_transform.basis.z * 0.035

	var elbow_world: Vector3 = solve_two_bone_elbow(
		shoulder_world,
		wrist_world,
		pole_hint_world,
		upper_len,
		fore_len
	)

	var actual_upper: float = maxf(0.05, shoulder_world.distance_to(elbow_world))
	var actual_fore: float = maxf(0.05, elbow_world.distance_to(wrist_world))

	_orient_segment(_upper_root, shoulder_world, elbow_world, Vector3.UP)
	_orient_segment(_fore_root, elbow_world, wrist_world, wrist_transform.basis.y)

	# Upper arm: top 55% olive-green OSRS short sleeve, bottom 45% skin
	var sleeve_len: float = actual_upper * 0.56
	var bicep_len: float = actual_upper * 0.46
	_upper_sleeve.scale = Vector3(s_ratio, s_ratio, sleeve_len)
	_upper_sleeve.position = Vector3(0.0, 0.0, -sleeve_len * 0.5)
	_upper_bicep.scale = Vector3(s_ratio, s_ratio, bicep_len)
	_upper_bicep.position = Vector3(0.0, 0.0, -(sleeve_len + bicep_len * 0.48))

	# Forearm: 84% skin + 16% OSRS light-blue wristband right at the wrist!
	var skin_len: float = actual_fore * 0.84
	var cuff_len: float = maxf(0.032, actual_fore * 0.17)
	_fore_skin.scale = Vector3(s_ratio, s_ratio, skin_len)
	_fore_skin.position = Vector3(0.0, 0.0, -skin_len * 0.5)
	_wrist_cuff.scale = Vector3(s_ratio, s_ratio, cuff_len)
	_wrist_cuff.position = Vector3(0.0, 0.0, -(actual_fore - cuff_len * 0.5))

	# Hand tracks controller orientation & position directly
	_hand_root.global_transform = wrist_transform
	_hand_palm.scale = Vector3.ONE * s_ratio


static func solve_two_bone_elbow(
	shoulder: Vector3,
	wrist: Vector3,
	pole_hint: Vector3,
	len_a: float,
	len_b: float
) -> Vector3:
	var to_wrist: Vector3 = wrist - shoulder
	var dist: float = to_wrist.length()
	var min_d: float = maxf(0.04, absf(len_a - len_b) + 0.02)
	var max_d: float = (len_a + len_b) - 0.005

	var dir: Vector3 = to_wrist / dist if dist > 0.0001 else Vector3.DOWN
	var clamped_d: float = clampf(dist, min_d, max_d)

	# Law of cosines for shoulder angle
	var cos_a: float = clampf(
		(len_a * len_a + clamped_d * clamped_d - len_b * len_b) / (2.0 * len_a * clamped_d),
		-1.0,
		1.0
	)
	var sin_a: float = sqrt(maxf(0.0, 1.0 - cos_a * cos_a))

	# Orthogonalize bend direction toward pole_hint
	var to_pole: Vector3 = pole_hint - shoulder
	var bend_dir: Vector3 = to_pole - dir * to_pole.dot(dir)
	if bend_dir.length_squared() < 0.0001:
		bend_dir = Vector3.DOWN - dir * Vector3.DOWN.dot(dir)
		if bend_dir.length_squared() < 0.0001:
			bend_dir = Vector3.BACK
	bend_dir = bend_dir.normalized()

	return shoulder + dir * (cos_a * len_a) + bend_dir * (sin_a * len_a)


func _orient_segment(node: Node3D, from_pos: Vector3, to_pos: Vector3, up_hint: Vector3) -> void:
	node.global_position = from_pos
	var dir: Vector3 = to_pos - from_pos
	if dir.length_squared() < 0.00001:
		return
	var safe_up: Vector3 = up_hint.normalized() if up_hint.length_squared() > 0.001 else Vector3.UP
	if absf(dir.normalized().dot(safe_up)) > 0.98:
		safe_up = Vector3.RIGHT
	node.look_at(to_pos, safe_up)


func _make_limb_box(sz: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	return mi


func _make_osrs_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.85
	m.metallic = 0.0
	return m
