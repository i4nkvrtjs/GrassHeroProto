@tool
extends StaticBody3D
## Roca / muro de piedra: obstáculo inorgánico, no se corta. Frena las cajas de los puzzles, bloquea el
## paso y los golpes, y los árboles no nacen dentro. Cambiá "size" para hacer un bloque o un muro largo.

@export var size := Vector3(1.2, 1.0, 1.2):
	set(value):
		size = value
		if is_node_ready():
			_apply()
## Baja la roca hasta el terreno al empezar.
@export var snap_to_terrain := true
## Margen extra sin árboles alrededor.
@export var tree_margin := 0.15


func _ready() -> void:
	add_to_group("tree_exclusion")
	add_to_group("box_obstacle")   # frena las cajas aunque por el desnivel parezca un escalón bajo
	_apply()
	if not Engine.is_editor_hint() and snap_to_terrain:
		var terrain = get_tree().get_first_node_in_group("terrain")
		if terrain != null:
			global_position.y = terrain.get_height_at(global_position)


# Los árboles consultan esto al crearse (ver forest_spawner.gd).
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	var m := margin + tree_margin
	return absf(l.x) < size.x * 0.5 + m and absf(l.z) < size.z * 0.5 + m


# Malla y colisión nuevas para este tamaño (propias de cada roca; los recursos de la escena se comparten).
func _apply() -> void:
	var m := get_node_or_null("Mesh") as MeshInstance3D
	if m != null:
		var bm := BoxMesh.new()
		bm.size = size
		var old := m.mesh as BoxMesh
		if old != null:
			bm.material = old.material
		m.mesh = bm
		m.position.y = size.y * 0.5 - 0.1   # un poco enterrada
	var s := get_node_or_null("Shape") as CollisionShape3D
	if s != null:
		var bs := BoxShape3D.new()
		bs.size = size
		s.shape = bs
		s.position.y = size.y * 0.5 - 0.1
