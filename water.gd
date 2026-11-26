@tool
extends StaticBody3D
## Agua: un plano celeste con un volumen sólido que impide caminar sobre ella.
## Colocalo en el editor: la posición Y es el nivel del agua; "size" es el rectángulo (x, z).
## Los árboles no nacen dentro del rectángulo ni pegados a la orilla.

@export var size := Vector2(14.0, 14.0):
	set(value):
		size = value
		_queue_rebuild()
## Altura del "muro" invisible sobre el nivel del agua (lo que impide entrar caminando).
@export var wall_height := 2.5:
	set(value):
		wall_height = value
		_queue_rebuild()
## Profundidad del volumen sólido bajo el agua.
@export var depth := 12.0:
	set(value):
		depth = value
		_queue_rebuild()
@export var color := Color(0.55, 0.8, 0.95, 1.0):
	set(value):
		color = value
		_queue_rebuild()
## Distancia extra sin árboles alrededor del agua.
@export var shore_margin := 0.4

var _mesh_node: MeshInstance3D
var _shape_node: CollisionShape3D
var _pending := false


func _ready() -> void:
	add_to_group("water")
	add_to_group("tree_exclusion")
	_rebuild()


func _queue_rebuild() -> void:
	if not is_node_ready() or _pending:
		return
	_pending = true
	_rebuild.call_deferred()


# Los árboles consultan esto al crearse (ver forest_spawner.gd).
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	var m := margin + shore_margin
	return absf(l.x) < size.x * 0.5 + m and absf(l.z) < size.y * 0.5 + m


func _rebuild() -> void:
	_pending = false
	if _mesh_node != null:
		_mesh_node.queue_free()
	if _shape_node != null:
		_shape_node.queue_free()

	var plane := PlaneMesh.new()
	plane.size = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	plane.material = mat
	_mesh_node = MeshInstance3D.new()
	_mesh_node.mesh = plane
	_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_node)   # sin "owner": no se guarda en la escena

	var box := BoxShape3D.new()
	box.size = Vector3(size.x, depth + wall_height, size.y)
	_shape_node = CollisionShape3D.new()
	_shape_node.shape = box
	_shape_node.position.y = (wall_height - depth) * 0.5
	add_child(_shape_node)
