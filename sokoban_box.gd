extends CharacterBody3D
## Caja de puzzle. La empuja el jugador con el ataque normal: sale deslizándose en línea recta (en una de
## las cuatro direcciones del puzzle), sobre lo que la sostenga, hasta chocar con un obstáculo: pasto, árbol, roca,
## edificio, agua, otra caja... Al frenar se acomoda en la celda anterior al obstáculo.
## APOYO: se desliza sobre el terreno (cualquier pendiente) y sobre cualquier cuerpo sólido: puentes, techos,
## rocas... Sube escalones de hasta "max_step" y, si se queda sin apoyo, cae. Al empezar cae desde la altura
## a la que la pusiste: para apoyarla en un puente o un techo, colocala apenas por encima.
## Solo se detiene con un obstáculo o en el borde del mapa.
## El compañero tampoco la frena (la caja lo atraviesa mientras se desliza).
## ROTURA: el ataque cargado la rompe y reaparece en su posición inicial, cuando ese lugar está libre.
## Colocá cajas arrastrando sokoban_box.tscn dentro de un SokobanPuzzle.

signal started(box)
signal stopped(box)

@export var slide_speed := 7.0
## Altura máxima (m) de un escalón que puede subir, por ejemplo la entrada de un puente.
@export var max_step := 0.35
@export var gravity := 25.0
## Medio lado de la caja (m); tiene que coincidir con el tamaño de su malla y su colisión.
@export var half_size := 0.45
## Radio con el que la espada la alcanza (las cajas son más grandes que un tronco).
@export var hit_radius := 0.5
## Espacio sin árboles ni pasto automáticos alrededor de la caja (m), para que no nazca trabada.
@export var tree_margin := 0.35
## Al frenar, se acomoda en el centro de la celda anterior al obstáculo (nunca avanza hacia él).
@export var snap_to_grid := true
@export var snap_time := 0.12
## Segundos que tarda en reaparecer después de romperse.
@export var respawn_delay := 0.5

const CLEARANCE := 0.02      # separación con la superficie, para no rozarla al deslizarse
const SNAP_DOWN := 0.6       # bajadas menores que esto se siguen pegada al piso; las mayores son una caída
const IDLE_CHECK := 0.1      # cada cuánto revisa, estando quieta, si perdió el apoyo

var moving := false
## false = no está en juego: oculta y sin colisión (el puzzle no empezó, o se rompió y todavía no reapareció).
var active := true

var _dir := Vector3.ZERO
var _puzzle: Node
var _terrain: Node
var _busy := false   # acomodándose al frenar
var _snap_tween: Tween
var _fall_speed := 0.0
var _idle_timer := 0.0
var _ready_to_move := false
var _home := Vector3.ZERO    # donde se la colocó en el nivel
var _respawning := false
var _respawn_time := 0.0

@onready var _shape: CollisionShape3D = $Shape
@onready var _mesh: MeshInstance3D = $Mesh


func _ready() -> void:
	add_to_group("sokoban_box")
	add_to_group("tree_exclusion")
	var n := get_parent()
	while n != null and not n.has_method("on_box_stopped"):
		n = n.get_parent()
	_puzzle = n
	_home = global_position
	_setup()


func _setup() -> void:
	# espera a que puentes, edificios y rocas estén en su lugar también para la física
	await get_tree().physics_frame
	await get_tree().physics_frame
	_terrain = get_tree().get_first_node_in_group("terrain")
	if _terrain != null:
		# sobre el terreno la altura se calcula por código, así que ignora su colisión
		var body = _terrain.find_child("Body", true, false)
		if body is PhysicsBody3D:
			add_collision_exception_with(body)
	_ready_to_move = true
	if not active:
		return
	global_position.y = _rest_height(global_position, global_position.y + half_size)


# Los árboles consultan esto al crearse (ver forest_spawner.gd).
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	var m := half_size + margin + tree_margin
	return absf(l.x) < m and absf(l.z) < m


# ¿Está quieta? (solo las cajas quietas cuentan para las metas)
func is_resting() -> bool:
	return active and not moving and not _busy and _fall_speed <= 0.0


# La saca del juego: oculta, sin colisión y quieta. No vuelve hasta que se llame a respawn().
func deactivate() -> void:
	active = false
	_respawning = false
	visible = false
	_shape.disabled = true
	moving = false
	_ignore_companion(false)
	_busy = false
	if _snap_tween != null:
		_snap_tween.kill()
	_fall_speed = 0.0


# La hace aparecer en su posición inicial, apenas ese lugar esté libre.
func respawn(delay := 0.0) -> void:
	deactivate()
	_respawning = true
	_respawn_time = delay


# La rompe el ataque cargado del jugador. dir_world: de quien pega hacia la caja.
func break_box(dir_world: Vector3) -> void:
	if not active or not _ready_to_move:
		return
	_spawn_pieces(dir_world)
	respawn(respawn_delay)
	started.emit(self)   # dejó su lugar: el puzzle vuelve a revisar las metas


# ¿Está libre el lugar inicial? (que no haya un personaje ni otra caja)
func _home_is_free() -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(half_size * 2.0, 2.0, half_size * 2.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(global_transform.basis.orthonormalized(), _home)
	q.exclude = [get_rid()]
	for h in get_world_3d().direct_space_state.intersect_shape(q):
		if h["collider"] is CharacterBody3D:
			return false
	return true


func _appear() -> void:
	_respawning = false
	active = true
	visible = true
	_shape.disabled = false
	reset_to(_home)
	_mesh.scale = Vector3.ONE * 0.05
	create_tween().tween_property(_mesh, "scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	stopped.emit(self)


# Pedazos que saltan al romperse y desaparecen.
func _spawn_pieces(dir_world: Vector3) -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE * half_size * 0.6
	cube.material = _mesh.get_active_material(0)
	for i in 8:
		var corner := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1) * half_size * 0.5
		var piece := MeshInstance3D.new()
		piece.mesh = cube
		root.add_child(piece)
		piece.global_position = global_position + corner
		var fly := corner * 2.2 + Vector3(dir_world.x, 0.0, dir_world.z) * 0.7
		var tw := piece.create_tween().set_parallel(true)
		tw.tween_property(piece, "global_position", piece.global_position + Vector3(fly.x, -half_size * 0.4 - corner.y, fly.z), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(piece, "rotation", Vector3(randf_range(-4.0, 4.0), randf_range(-4.0, 4.0), randf_range(-4.0, 4.0)), 0.45)
		tw.tween_property(piece, "scale", Vector3.ONE * 0.01, 0.3).set_delay(0.3)
		tw.chain().tween_callback(piece.queue_free)


# Vuelve a una posición (el reinicio del puzzle): corta cualquier movimiento en curso.
func reset_to(pos: Vector3) -> void:
	moving = false
	_ignore_companion(false)
	_dir = Vector3.ZERO
	_busy = false
	if _snap_tween != null:
		_snap_tween.kill()
	_fall_speed = 0.0
	global_position = pos
	if _ready_to_move:
		global_position.y = _rest_height(pos, pos.y + half_size)


# Lo llama el jugador al pegarle con el ataque normal. dir_world: de quien pega hacia la caja.
func push(dir_world: Vector3) -> void:
	if not _ready_to_move or not is_resting():
		return
	var d := _quantize(dir_world)
	if d == Vector3.ZERO:
		return
	_ignore_companion(true)
	var before := global_position
	var free := _advance(d * 0.06)
	global_position = before
	if not free:
		_ignore_companion(false)
		return   # ya está pegada a un obstáculo en esa dirección: no se mueve
	_dir = d
	moving = true
	started.emit(self)


# Mientras se desliza, la caja no choca con el compañero (si no, parado adelante la trabaría).
func _ignore_companion(ignore: bool) -> void:
	for n in get_tree().get_nodes_in_group("companion"):
		if n is PhysicsBody3D:
			if ignore:
				add_collision_exception_with(n)
			else:
				remove_collision_exception_with(n)


# ¿Este paso la sacaría del mapa? (la caja ignora la colisión del terreno, incluidas sus paredes del borde)
func _leaves_map(step: Vector3) -> bool:
	if _terrain == null:
		return false
	var limit: Vector2 = _terrain.get("size") * 0.5 - Vector2(half_size, half_size)
	var now: Vector3 = _terrain.to_local(global_position)
	var next: Vector3 = _terrain.to_local(global_position + step)
	return (absf(next.x) > limit.x and absf(next.x) > absf(now.x) + 0.001) or (absf(next.z) > limit.y and absf(next.z) > absf(now.z) + 0.001)


# Elige la dirección de los ejes del puzzle (+X, -X, +Z, -Z) más parecida a la del golpe.
# Una caja suelta usa sus propios ejes: girala para alinearla, por ejemplo, con un puente en diagonal.
func _quantize(dir_world: Vector3) -> Vector3:
	var basis := Basis(Vector3.UP, global_rotation.y)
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
		return pos.y - 50.0
	var b := global_transform.basis
	var h := -INF
	for o in [Vector3.ZERO, Vector3(half_size, 0, half_size), Vector3(-half_size, 0, half_size), Vector3(half_size, 0, -half_size), Vector3(-half_size, 0, -half_size)]:
		h = maxf(h, _terrain.get_height_at(pos + b * o))
	return h + half_size + CLEARANCE


# Cuánto puede bajar desde "pos" hasta apoyarse en algo: un cuerpo sólido o el terreno.
# Si lo que encuentra es un cuerpo, queda en "hit".
func _free_below(pos: Vector3, hit: KinematicCollision3D = null) -> float:
	var gap := pos.y - _ground_y(pos)
	if gap <= 0.0:
		return 0.0
	var col := hit if hit != null else KinematicCollision3D.new()
	if test_move(Transform3D(global_transform.basis, pos), Vector3.DOWN * (gap + CLEARANCE), col):
		return clampf(col.get_travel().length() - CLEARANCE, 0.0, gap)
	return gap


# Altura en la que quedaría apoyada si se la suelta en "pos" desde la altura "from_y".
func _rest_height(pos: Vector3, from_y: float) -> float:
	var start := Vector3(pos.x, maxf(from_y, _ground_y(pos)), pos.z)
	return start.y - _free_below(start)


# ¿Se puede subir a este cuerpo si el escalón es bajo? Las superficies (puentes, techos...) sí;
# los obstáculos (pasto, árboles, rocas, otras cajas, agua, personajes) siempre la frenan.
func _is_climbable(body: Object) -> bool:
	if not (body is StaticBody3D):
		return false
	var n := body as Node
	return not (n.is_in_group("cuttable") or n.is_in_group("box_obstacle") or n.is_in_group("water"))


# Levanta la caja. Devuelve false si hay algo encima; rozar la superficie de la que se despega no cuenta.
func _lift(height: float) -> bool:
	var start := global_position
	var col := move_and_collide(Vector3.UP * height)
	if col != null and col.get_normal().y < -0.01:
		return false
	global_position = start + Vector3.UP * height
	return true


# Avanza un paso horizontal siguiendo las subidas. Devuelve false si hay un obstáculo.
func _advance(step: Vector3) -> bool:
	var rise := _ground_y(global_position + step) - global_position.y
	if rise > 0.0 and not _lift(rise):
		return false   # no hay altura suficiente (por ejemplo, debajo de un puente)
	var start := global_position
	var col := move_and_collide(step)
	if col == null:
		return true
	if not _is_climbable(col.get_collider()):
		return false
	# chocó con una superficie: prueba subirse
	global_position = start
	if not _lift(max_step) or move_and_collide(step) != null:
		global_position = start
		return false
	global_position.y -= _free_below(global_position)
	return true


func _physics_process(delta: float) -> void:
	if not _ready_to_move or _busy:
		return
	if not active:
		_respawn_time -= delta
		if _respawning and _respawn_time <= 0.0 and _home_is_free():
			_appear()
		return
	if moving:
		_slide(delta)
		return
	# quieta: si le sacaron el apoyo (cortaron el pasto, movieron la caja de abajo...), cae
	_idle_timer -= delta
	if _fall_speed > 0.0 or _idle_timer <= 0.0:
		_idle_timer = IDLE_CHECK
		var was_falling := _fall_speed > 0.0
		_drop(delta, 0.0)
		if was_falling and _fall_speed <= 0.0:
			stopped.emit(self)


func _slide(delta: float) -> void:
	var step := _dir * slide_speed * delta
	if _leaves_map(step) or not _advance(step):
		_stop()
		return
	var below := _drop(delta, SNAP_DOWN)
	if below is Node and (below as Node).is_in_group("water"):
		global_position -= step   # el agua no la sostiene: se queda en la orilla
		_stop()
	elif below is Node and (below as Node).is_in_group("cuttable"):
		_stop()   # bajó sobre un pasto o un árbol: es un obstáculo


# Baja hasta el apoyo: de una vez si la bajada es corta, o cayendo si es mayor que "snap".
# Devuelve el cuerpo sobre el que quedó apoyada (null si es el terreno o sigue en el aire).
func _drop(delta: float, snap: float) -> Object:
	var hit := KinematicCollision3D.new()
	var free := _free_below(global_position, hit)
	var fall := free
	if free > maxf(snap, 0.03) or (_fall_speed > 0.0 and free > 0.0):
		_fall_speed += gravity * delta
		fall = minf(_fall_speed * delta, free)
	global_position.y -= fall
	if fall < free:
		return null
	_fall_speed = 0.0
	return hit.get_collider() if hit.get_collision_count() > 0 else null


func _stop() -> void:
	moving = false
	_ignore_companion(false)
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
	target.y = _rest_height(target, global_position.y + max_step)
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
