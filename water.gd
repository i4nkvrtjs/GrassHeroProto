@tool
extends StaticBody3D
## Agua: un plano celeste con un volumen sólido que impide caminar sobre ella.
## Es un rectángulo: size.x es el LARGO (eje X local) y size.y el ANCHO. Para un río que cruza el mapa:
## largo mayor que el terreno, ancho como el cauce, y rotalo/ubicalo donde quieras.
## La posición Y es el nivel del agua.
## Los puentes (grupo "water_gap") abren un hueco en el volumen sólido para poder cruzar.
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
var _shape_nodes: Array[CollisionShape3D] = []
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


# Tramos del largo (en X local) ocupados por puentes, ordenados. Cada uno es (desde, hasta).
func _collect_gaps() -> Array[Vector2]:
	var result: Array[Vector2] = []
	if not is_inside_tree():
		return result
	var inv := global_transform.affine_inverse()
	for n in get_tree().get_nodes_in_group("water_gap"):
		var node := n as Node3D
		if node == null:
			continue
		var l := inv * node.global_position
		if absf(l.z) > size.y * 0.5 + 1.0:
			continue   # este puente no cruza esta agua
		var w := 3.0
		var gw = node.get("gap_width")
		if gw is float:
			w = gw
		result.append(Vector2(l.x - w * 0.5, l.x + w * 0.5))
	result.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	return result


func _rebuild() -> void:
	_pending = false
	if _mesh_node != null:
		_mesh_node.queue_free()
	for s in _shape_nodes:
		s.queue_free()
	_shape_nodes.clear()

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

	# volumen sólido en tramos, salteando los huecos de los puentes
	var cursor := -size.x * 0.5
	for g in _collect_gaps():
		if g.x > cursor:
			_add_segment(cursor, g.x)
		cursor = maxf(cursor, g.y)
	if cursor < size.x * 0.5:
		_add_segment(cursor, size.x * 0.5)


func _add_segment(from_x: float, to_x: float) -> void:
	if to_x - from_x < 0.05:
		return
	var box := BoxShape3D.new()
	box.size = Vector3(to_x - from_x, depth + wall_height, size.y)
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position = Vector3((from_x + to_x) * 0.5, (wall_height - depth) * 0.5, 0.0)
	add_child(cs)
	_shape_nodes.append(cs)
