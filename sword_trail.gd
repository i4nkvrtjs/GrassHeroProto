extends MeshInstance3D
## Estela de espada. Dibuja una cinta entre dos marcadores (base y punta de la hoja).
## Se prende/apaga con la propiedad "emitting" (la AnimationPlayer del jugador la anima).
## El material es el de esta escena (sword_trail.tscn): cambiale lo que quieras.

@export var emitting := false
@export var base_marker_path: NodePath = ^"../TrailBase"
@export var tip_marker_path: NodePath = ^"../TrailTip"
@export var color := Color(1.0, 1.0, 1.0, 0.75)
## Opacidad del borde de la base respecto de la punta (0 = se desvanece del todo)
@export_range(0.0, 1.0) var base_alpha := 0.15
## Cuánto dura cada punto de la estela (segundos)
@export var lifetime := 0.2
## Suavizado de la curva entre puntos
@export_range(1, 8) var subdivisions := 3
@export var max_points := 24

var _base: Node3D
var _tip: Node3D
var _tips: Array[Vector3] = []
var _bases: Array[Vector3] = []
var _ages: Array[float] = []


func _ready() -> void:
	top_level = true                      # la cinta vive en coordenadas del mundo
	global_transform = Transform3D.IDENTITY
	process_priority = 100                # después de la animación, así no se atrasa un frame
	custom_aabb = AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))
	if mesh == null:
		mesh = ImmediateMesh.new()
	_base = get_node_or_null(base_marker_path) as Node3D
	_tip = get_node_or_null(tip_marker_path) as Node3D


func _process(delta: float) -> void:
	for i in _ages.size():
		_ages[i] += delta
	while not _ages.is_empty() and _ages[0] > lifetime:
		_pop_oldest()

	if emitting and _base != null and _tip != null:
		var tp := _tip.global_position
		if _tips.is_empty() or _tips[_tips.size() - 1].distance_squared_to(tp) > 0.0001:
			_tips.append(tp)
			_bases.append(_base.global_position)
			_ages.append(0.0)
			while _tips.size() > max_points:
				_pop_oldest()

	_rebuild()


func _pop_oldest() -> void:
	_tips.pop_front()
	_bases.pop_front()
	_ages.pop_front()


func _rebuild() -> void:
	var im := mesh as ImmediateMesh
	if im == null:
		return
	im.clear_surfaces()
	var n := _tips.size()
	if n < 2:
		return

	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n - 1:
		var i0 := maxi(i - 1, 0)
		var i3 := mini(i + 2, n - 1)
		for s in subdivisions:
			var t := float(s) / float(subdivisions)
			var tip_pos := _tips[i].cubic_interpolate(_tips[i + 1], _tips[i0], _tips[i3], t)
			var base_pos := _bases[i].cubic_interpolate(_bases[i + 1], _bases[i0], _bases[i3], t)
			_vertex_pair(im, tip_pos, base_pos, lerpf(_ages[i], _ages[i + 1], t))
	_vertex_pair(im, _tips[n - 1], _bases[n - 1], _ages[n - 1])
	im.surface_end()


func _vertex_pair(im: ImmediateMesh, tip_pos: Vector3, base_pos: Vector3, age: float) -> void:
	var a := clampf(1.0 - age / lifetime, 0.0, 1.0)
	im.surface_set_color(Color(color.r, color.g, color.b, color.a * a))
	im.surface_add_vertex(tip_pos)
	im.surface_set_color(Color(color.r, color.g, color.b, color.a * a * base_alpha))
	im.surface_add_vertex(base_pos)
