class_name OsrsUiAssets
extends RefCounted
## Runtime loader for authentic OSRS UI sprites & skill icons extracted to
## res://private_assets/osrs/ui/sprites/*.png (works without requiring .import files).

static var _tex_cache: Dictionary = {}


static func get_sprite(sprite_slug: String) -> Texture2D:
	if _tex_cache.has(sprite_slug):
		return _tex_cache[sprite_slug] as Texture2D

	var res_path: String = "res://private_assets/osrs/ui/sprites/%s.png" % sprite_slug
	if ResourceLoader.exists(res_path):
		var loaded: Texture2D = load(res_path) as Texture2D
		if loaded != null:
			_tex_cache[sprite_slug] = loaded
			return loaded

	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(res_path) or FileAccess.file_exists(abs_path):
		var img := Image.new()
		var err: Error = img.load(abs_path)
		if err == OK and not img.is_empty():
			var itex: ImageTexture = ImageTexture.create_from_image(img)
			_tex_cache[sprite_slug] = itex
			return itex

	_tex_cache[sprite_slug] = null
	return null


static func get_skill_icon(skill_name: String) -> Texture2D:
	return get_sprite(skill_name.to_lower())
