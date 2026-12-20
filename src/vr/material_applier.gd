class_name OsrsMaterialApplier
extends RefCounted
## 117HD-Style OSRS Material & GLB Processor.
## Preserves multi-surface embedded OSRS textures & leaf alpha cutouts (ALPHA_SCISSOR),
## upgrades River Lum & Fountain water to animated 117HD ripple water, and upgrades
## blended vertex-color terrain with 117HD procedural micro-detail.

static var _terrain_mat: ShaderMaterial = null
static var _vc_object_mat: StandardMaterial3D = null
static var _water_shader: Shader = null
static var _upgraded_mat_cache: Dictionary = {}
static var _scene_cache: Dictionary = {}


static func get_terrain_material() -> ShaderMaterial:
	if _terrain_mat == null:
		_terrain_mat = ShaderMaterial.new()
		_terrain_mat.shader = load("res://shaders/osrs_117hd_terrain.gdshader") as Shader
	return _terrain_mat


static func get_vc_object_material() -> StandardMaterial3D:
	if _vc_object_mat == null:
		_vc_object_mat = StandardMaterial3D.new()
		_vc_object_mat.vertex_color_use_as_albedo = true
		_vc_object_mat.vertex_color_is_srgb = false
		_vc_object_mat.roughness = 0.84
		_vc_object_mat.metallic = 0.0
		_vc_object_mat.metallic_specular = 0.20
	return _vc_object_mat


static func instantiate_glb(res_path: String) -> Node3D:
	if res_path.is_empty():
		return null

	if not _scene_cache.has(res_path):
		var packed: PackedScene = null
		if ResourceLoader.exists(res_path):
			packed = load(res_path) as PackedScene
		if packed == null and FileAccess.file_exists(res_path):
			packed = _load_glb_via_gltf_document(res_path)
		if packed == null:
			return null
		_scene_cache[res_path] = packed

	var inst: Node = (_scene_cache[res_path] as PackedScene).instantiate()
	var root3d: Node3D = inst as Node3D
	if root3d != null:
		apply_osrs_shader_recursive(root3d)
		_auto_play_idle_animation(root3d)
	return root3d


static func _load_glb_via_gltf_document(res_path: String) -> PackedScene:
	var raw_bytes: PackedByteArray = FileAccess.get_file_as_bytes(res_path)
	if raw_bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(raw_bytes, res_path.get_base_dir(), state)
	if err != OK:
		push_warning("OsrsMaterialApplier: GLTFDocument failed on %s (err %d)" % [res_path, err])
		return null
	var gen_root: Node = doc.generate_scene(state)
	if gen_root == null:
		return null
	_set_owner_recursive(gen_root, gen_root)
	var packed := PackedScene.new()
	if packed.pack(gen_root) != OK:
		gen_root.free()
		return null
	gen_root.free()
	return packed


static func _set_owner_recursive(node: Node, root_owner: Node) -> void:
	for ch in node.get_children():
		ch.owner = root_owner
		_set_owner_recursive(ch, root_owner)


static func _auto_play_idle_animation(root: Node) -> void:
	var ap: AnimationPlayer = root.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null:
		if ap.has_animation("idle"):
			var anim: Animation = ap.get_animation("idle")
			if anim != null:
				anim.loop_mode = Animation.LOOP_LINEAR
			ap.play("idle")
		elif ap.get_animation_list().size() > 0:
			var first_name: String = ap.get_animation_list()[0]
			ap.play(first_name)


static func apply_osrs_shader_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			_upgrade_mesh_surfaces(mi)
	for child in node.get_children():
		apply_osrs_shader_recursive(child)


static func _upgrade_mesh_surfaces(mi: MeshInstance3D) -> void:
	var mesh: Mesh = mi.mesh
	var is_terrain: bool = mi.name.to_lower().begins_with("terrain")
	var surf_count: int = mesh.get_surface_count()

	for s_idx in range(surf_count):
		var orig_mat: Material = mesh.surface_get_material(s_idx)
		if orig_mat == null:
			var fallback_mat: Material = get_terrain_material() if is_terrain else get_vc_object_material()
			mi.set_surface_override_material(s_idx, fallback_mat)
			continue

		var rid_key: int = orig_mat.get_instance_id()
		var cache_key: String = "%d_%s" % [rid_key, "t" if is_terrain else "o"]
		if _upgraded_mat_cache.has(cache_key):
			mi.set_surface_override_material(s_idx, _upgraded_mat_cache[cache_key])
			continue

		var replacement: Material = orig_mat
		if orig_mat is BaseMaterial3D:
			var bm: BaseMaterial3D = orig_mat as BaseMaterial3D
			var mname: String = bm.resource_name.to_lower()
			var tex: Texture2D = bm.albedo_texture

			# OSRS texture 1 and 24/31 are water / fountain surfaces!
			var is_water_tex: bool = (
				mname == "floor_tex1"
				or mname == "tex1"
				or mname == "tex24"
				or mname == "tex31"
				or mname.begins_with("tex1_")
				or mname.begins_with("tex24_")
			)

			if is_water_tex:
				if _water_shader == null:
					_water_shader = load("res://shaders/osrs_117hd_water.gdshader") as Shader
				var wmat := ShaderMaterial.new()
				wmat.shader = _water_shader
				if tex != null:
					wmat.set_shader_parameter("water_tex", tex)
					wmat.set_shader_parameter("has_water_tex", true)
				else:
					wmat.set_shader_parameter("has_water_tex", false)
				replacement = wmat
			elif tex == null and is_terrain:
				replacement = get_terrain_material()
			elif tex == null and bm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
				replacement = get_vc_object_material()
			else:
				var up := StandardMaterial3D.new()
				up.albedo_color = bm.albedo_color
				up.albedo_texture = tex
				up.vertex_color_use_as_albedo = true
				up.vertex_color_is_srgb = false
				up.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC
				up.roughness = 0.86
				up.metallic = 0.0
				up.metallic_specular = 0.16
				if bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
					up.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					up.alpha_scissor_threshold = 0.45
					# Double-sided leaf canopies & bridges cast full 117HD shadows!
					up.cull_mode = BaseMaterial3D.CULL_DISABLED
				elif bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					up.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					up.cull_mode = BaseMaterial3D.CULL_DISABLED
				else:
					up.cull_mode = bm.cull_mode
				replacement = up

		_upgraded_mat_cache[cache_key] = replacement
		mi.set_surface_override_material(s_idx, replacement)
