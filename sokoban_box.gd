extends CharacterBody3D
## Caja de puzzle. La empuja el jugador con el ataque normal: sale deslizándose en línea recta (en una de
## las cuatro direcciones del puzzle), pegada al piso, hasta chocar con un obstáculo: pasto, árbol, roca,
## edificio, agua, otra caja... Al frenar se acomoda en la celda anterior al obstáculo.
## Colocá cajas arrastrando sokoban_box.tscn dentro de un SokobanPuzzle.

signal started(box)
signal stopped(box)

@export var slide_speed := 7.0
## Medio lado de la caja (m); tiene que coincidir con el tamaño de su malla y su colisión.
@export var half_size := 0.45
## Radio con el que la espada la alcanza (las cajas son más grandes que un tronco).
@export var hit_radius := 0.5
## No sube pendientes más empinadas que esto (grados): las toma como un obstáculo.
@export var max_slope_degrees := 25.0
## Al frenar, se acomoda en el centro de la celda anterior al obstáculo (nunca avanza hacia él).
@export var snap_to_grid := true
@export var snap_time := 0.12

var moving := false

var _dir := Vector3.ZERO
var _puzzle: Node
var _terrain: Node
var _busy := false   # acomodándose al frenar
var _snap_tween: Tween


func _ready() -> void:
	add_to_group("sokoban_box")
	var n := get_parent()
	while n != null and not n.has_method("on_box_stopped"):
		n = n.get_parent()
	_puzzle = n
	_setup_terrain.call_deferred()


func _setup_terrain() -> void:
	_terrain = get_tree().get_first_node_in_group("terrain")
	if _terrain == null:
		return
	# la caja va pegada al piso por código, así que ignora la colisión del terreno
	var body = _terrain.find_child("Body", true, false)
	if body is PhysicsBody3D:
		add_collision_exception_with(body)
	global_position.y = _ground_y(global_position)


# ¿Está quieta? (solo las cajas quietas cuentan para las metas)
func is_resting() -> bool:
	return not moving and not _busy


# Vuelve a una posición (el reinicio del puzzle): corta cualquier movimiento en curso.
func reset_to(pos: Vector3) -> void:
	moving = false
	_dir = Vector3.ZERO
	_busy = false
	if _snap_tween != null:
		_snap_tween.kill()
	global_position = Vector3(pos.x, global_position.y, pos.z)
	global_position.y = _ground_y(global_position)


# Lo llama el jugador al pegarle con el ataque normal. dir_world: de quien pega hacia la caja.
func push(dir_world: Vector3) -> void:
	if moving or _busy:
		return
	var d := _quantize(dir_world)
	if d == Vector3.ZERO:
		return
	if test_move(global_transform, d * 0.06):
		return   # ya está pegada a un obstáculo en esa dirección: no se mueve
	_dir = d
	moving = true
	started.emit(self)


# Elige la dirección de los ejes del puzzle (+X, -X, +Z, -Z) más parecida a la del golpe.
func _quantize(dir_world: Vector3) -> Vector3:
	var basis := Basis.IDENTITY
	if _puzzle != null:
		basis = (_puzzle as Node3D).global_transform.basis
	var l := basis.inverse() * Vector3(dir_world.x, 0.0, dir_world.z)
	var axis := Vector3.ZERO
	if absf(l.x) >= absf(l.z):
		axis.x = signf(l.x)
	else:
		axis.z = signf(l.z)
	return (basis * axis).normalized()


# Altura a la que va la caja para apoyarse en el terreno (el punto más alto de su base).
func _ground_y(pos: Vector3) -> float:
	if _terrain == null:
		return pos.y
	var b := global_transform.basis
	var h := -INF
	for o in [Vector3.ZERO, Vector3(half_size, 0, half_size), Vector3(-half_size, 0, half_size), Vector3(half_size, 0, -half_size), Vector3(-half_size, 0, -half_size)]:
		h = maxf(h, _terrain.get_height_at(pos + b * o))
	return h + half_size + 0.02


func _physics_process(delta: float) -> void:
	if not moving:
		return
	var step := _dir * slide_speed * delta
	if _terrain != null:
		var ahead := global_position + _dir * (half_size + 0.1)
		if _terrain.get_slope_degrees_at(ahead) > max_slope_degrees:
			_stop()
			return
	global_position.y = _ground_y(global_position + step)
	if move_and_collide(step) != null:
		_stop()   # chocó con un obstáculo


func _stop() -> void:
	moving = false
	var d := _dir
	_dir = Vector3.ZERO
	if snap_to_grid and _puzzle != null:
		_snap_back(d)
	else:
		stopped.emit(self)


# Se acomoda en el centro de la celda anterior al obstáculo, sin avanzar hacia él.
func _snap_back(d: Vector3) -> void:
	var pz := _puzzle as Node3D
	var basis := pz.global_transform.basis
	var cs: float = pz.get("cell_size")
	var off: Vector2 = pz.call("grid_offset")
	var local := basis.inverse() * (global_position - pz.global_position)
	var axis := basis.inverse() * d
	var target_local := local
	if absf(axis.x) > 0.5:
		target_local.x = _snap_axis(local.x, cs, off.x, axis.x > 0.0)
		target_local.z = _snap_near(local.z, cs, off.y)
	else:
		target_local.z = _snap_axis(local.z, cs, off.y, axis.z > 0.0)
		target_local.x = _snap_near(local.x, cs, off.x)
	var target := pz.global_position + basis * target_local
	target.y = _ground_y(target)
	_busy = true
	var tw := create_tween()
	_snap_tween = tw
	tw.tween_property(self, "global_position", target, snap_time)
	tw.tween_callback(_finish_snap)


# Centro de celda más cercano "hacia atrás" respecto del sentido del movimiento.
func _snap_axis(v: float, cs: float, off: float, forward: bool) -> float:
	var k := floorf(v / cs - off + 0.001) if forward else ceilf(v / cs - off - 0.001)
	return (k + off) * cs


# Alinea la otra coordenada a la grilla si ya estaba casi alineada.
func _snap_near(v: float, cs: float, off: float) -> float:
	var c := (roundf(v / cs - off) + off) * cs
	return c if absf(v - c) < 0.25 * cs else v


func _finish_snap() -> void:
	_busy = false
	stopped.emit(self)
