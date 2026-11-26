extends Node3D
## Edificio. La forma está en building.tscn (paredes, techo, piso, ítem).
## Al entrar el jugador: el techo se desvanece y las paredes del lado de la cámara bajan para poder ver adentro.

## Tamaño del edificio en planta (x, z). Los árboles no nacen dentro de esta zona.
@export var footprint := Vector2(6.0, 5.0)
## Zona libre de árboles frente a la puerta (+Z) para que se pueda entrar.
@export var entrance_clearance := 1.5
## Diálogo del ítem interior (lo asigna el marcador).
@export var dialogue: Resource
@export_group("Al entrar")
@export var roof_fade_time := 0.35
@export var low_wall_scale := 0.12
@export var wall_speed := 6.0

var player_inside := false

var _roof_mat: ShaderMaterial
var _roof_tween: Tween
var _walls: Array[Node3D] = []
var _wall_normals: Array[Vector3] = []

@onready var roof: MeshInstance3D = $Roof
@onready var walls: Node3D = $Walls
@onready var interior: Area3D = $Interior
@onready var item: Node = $Item


func _ready() -> void:
	add_to_group("tree_exclusion")
	if dialogue != null:
		item.set("dialogue", dialogue)

	# material propio del techo (si no, los 3 edificios compartirían la transparencia)
	var base := roof.get_active_material(0)
	if base is ShaderMaterial:
		_roof_mat = base.duplicate() as ShaderMaterial
		roof.material_override = _roof_mat

	for w in walls.get_children():
		var wall := w as Node3D
		if wall == null:
			continue
		var pivot := wall.get_node_or_null("Pivot") as Node3D
		if pivot == null:
			continue
		_walls.append(pivot)
		var n := Vector3.ZERO
		if absf(wall.position.x) > absf(wall.position.z):
			n.x = signf(wall.position.x)
		else:
			n.z = signf(wall.position.z)
		_wall_normals.append(n)

	interior.body_entered.connect(_on_body_entered)
	interior.body_exited.connect(_on_body_exited)
	set_process(false)


# Los árboles consultan esto al crearse (ver forest_spawner.gd).
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	var half := footprint * 0.5
	return absf(l.x) < half.x + margin and l.z > -half.y - margin and l.z < half.y + margin + entrance_clearance


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_inside = true
		set_process(true)
		_fade_roof(0.0)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_inside = false
		_fade_roof(1.0)


func _fade_roof(target: float) -> void:
	if _roof_mat == null:
		return
	if _roof_tween != null:
		_roof_tween.kill()
	_roof_tween = create_tween()
	_roof_tween.tween_property(_roof_mat, "shader_parameter/opacity", target, roof_fade_time)


func _process(delta: float) -> void:
	var to_cam := Vector3.ZERO
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		to_cam = global_transform.basis.inverse() * (cam.global_position - global_position)
		to_cam.y = 0.0
		to_cam = to_cam.normalized()

	var settled := true
	for i in _walls.size():
		var target := 1.0
		if player_inside and _wall_normals[i].dot(to_cam) > 0.2:
			target = low_wall_scale
		var pivot := _walls[i]
		pivot.scale.y = move_toward(pivot.scale.y, target, delta * wall_speed)
		if not is_equal_approx(pivot.scale.y, target):
			settled = false
	if settled and not player_inside:
		set_process(false)
