class_name ArrowProjectile
extends Node3D
## Physical 3D Bronze Arrow fired from a drawn Shortbow.
## Flies along a parabolic arc and damages combat NPCs on impact.

const LAYER_COMBAT_TARGET: int = 256

var velocity: Vector3 = Vector3.ZERO
var bow_id: String = "shortbow"
var ammo_id: String = "bronze_arrow"
var draw_ratio: float = 0.8
var _lifetime: float = 4.5
var _hit_done: bool = false


func setup(
	start_pos: Vector3,
	direction: Vector3,
	p_draw_ratio: float,
	p_bow_id: String,
	p_ammo_id: String
) -> void:
	global_position = start_pos
	draw_ratio = clampf(p_draw_ratio, 0.2, 1.0)
	bow_id = p_bow_id
	ammo_id = p_ammo_id
	var speed: float = lerpf(11.0, 28.0, draw_ratio)
	velocity = direction.normalized() * speed

	var visual: Node3D = OsrsMaterialApplier.instantiate_glb(GameState.item_db.get_mesh_path(ammo_id))
	if visual != null:
		visual.scale = Vector3.ONE * 0.85
		add_child(visual)
	else:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.012
		cyl.bottom_radius = 0.012
		cyl.height = 0.65
		mi.mesh = cyl
		mi.rotation_degrees.x = 90.0
		add_child(mi)

	look_at(global_position + velocity, Vector3.UP)


func _physics_process(delta: float) -> void:
	if _hit_done:
		return
	_lifetime -= delta
	if _lifetime <= 0.0:
		queue_free()
		return

	var prev_pos: Vector3 = global_position
	velocity.y -= 9.8 * delta
	var next_pos: Vector3 = prev_pos + velocity * delta

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(prev_pos, next_pos, LAYER_COMBAT_TARGET)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var area: Area3D = hit["collider"] as Area3D
		if area != null and area.has_meta("combat_npc"):
			var npc: LumbridgeNpc = area.get_meta("combat_npc") as LumbridgeNpc
			if npc != null and is_instance_valid(npc) and not npc.is_dead:
				_hit_done = true
				var res: Dictionary = GameState.combat.resolve_ranged_hit(
					npc.name, bow_id, ammo_id, draw_ratio, hit["position"]
				)
				npc.take_damage(int(res["damage"]), "RANGED")
				queue_free()
				return

	global_position = next_pos
	if velocity.length_squared() > 0.01:
		look_at(global_position + velocity, Vector3.UP)
	if global_position.y < -3.0:
		queue_free()
