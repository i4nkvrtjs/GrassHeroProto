extends CharacterBody3D
## Compañero (castor). Corta árboles por su cuenta con su espada, igual que el jugador pero con peores stats
## (Game.companion_stats, base en companion_stats.tres). Modelo, espada, estela y animación de ataque
## viven en companion.tscn; es la misma estructura que el jugador, así que se puede reemplazar el modelo igual.
##
## COMPORTAMIENTO
##  - Si hay árboles cerca, elige el más cercano (hasta search_radius, sin alejarse más de leash_radius
##    del jugador), camina hacia él y ataca cuando tiene algo cortable adelante, al alcance.
##  - Como no puede esquivar el bosque denso, si algo le tapa el camino lo corta.
##  - Sin nada que cortar, se queda cerca del jugador (follow_distance) y deambula un poco.
##  - Si queda muy lejos o trabado, reaparece al lado del jugador.
## Sus cortes dan recursos al inventario, igual que los del jugador.

@export var accel := 35.0
@export var gravity := 25.0
@export var turn_speed := 12.0
@export var hit_tolerance := 0.2
## false = solo sigue al jugador (no corta nada). Se usa en el campamento.
@export var autonomous := true
@export_group("Espada")
## 0 = espada guardada (chica), 1 = extendida al alcance completo. La animación "attack" la anima.
@export_range(0.0, 1.0) var sword_extension := 0.0:
	set(value):
		sword_extension = value
		if is_node_ready():
			_apply_blade()
@export_range(0.05, 1.0) var rest_blade_scale := 0.3

var attacking := false
var slashing := false

var _reach := 0.6
var _prev_swing := 0.0
var _blade_base := 0.11
var _blade_mesh_len := 0.0
var _target: Node3D
var _player: Node3D
var _time := 0.0
var _retarget_timer := 0.0
var _front_timer := 0.0
var _cooldown := 0.0
var _stuck_time := 0.0
var _wander_timer := 0.0
var _wander_goal := Vector3.ZERO
var _face_dir := Vector3(0.0, 0.0, -1.0)
var _ignored: Dictionary = {}       # id de árbol -> momento hasta el que se lo ignora
var _hit_ids: Dictionary = {}       # árboles ya golpeados en este tajo
var _query := PhysicsShapeQueryParameters3D.new()
var _query_shape := CylinderShape3D.new()

@onready var visual: Node3D = $Visual
@onready var anim: AnimationPlayer = $AnimationPlayer
@onready var sword_pivot: Node3D = $Visual/SwordPivot
@onready var blade: MeshInstance3D = $Visual/SwordPivot/Blade
@onready var trail_tip: Node3D = $Visual/SwordPivot/TrailTip


func _ready() -> void:
	add_to_group("companion")
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)

	var box := blade.mesh as BoxMesh
	if box != null:
		_blade_mesh_len = box.size.z
		_blade_base = -blade.position.z - _blade_mesh_len * 0.5

	# consulta de física para encontrar árboles (capa 2)
	_query_shape.height = 3.0
	_query.shape = _query_shape
	_query.collision_mask = 2

	_apply_stats()
	Game.stats_changed.connect(_apply_stats)
	anim.animation_finished.connect(_on_animation_finished)


# Aplica alcance y velocidad de ataque. Se vuelve a llamar cuando se compra una mejora.
func _apply_stats() -> void:
	var atk_speed: float = Game.companion_stats.attack_speed
	var stat_reach: float = Game.companion_stats.attack_reach
	anim.speed_scale = atk_speed
	_reach = maxf(stat_reach, _blade_base + 0.1)
	trail_tip.position.z = -_reach
	_apply_blade()


func _apply_blade() -> void:
	if _blade_mesh_len <= 0.0:
		return
	var full_len := maxf(_reach - _blade_base, 0.05)
	var blade_len := lerpf(full_len * rest_blade_scale, full_len, sword_extension)
	blade.scale.z = blade_len / _blade_mesh_len
	blade.position.z = -(_blade_base + blade_len * 0.5)


# Lo usa main.gd para ubicarlo al empezar.
func teleport_to(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_target = null
	_stuck_time = 0.0


func _teleport_near_player() -> void:
	if _player == null:
		return
	var off := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized() * 1.5
	var p := _player.global_position + off
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain != null:
		p.y = terrain.get_height_at(p) + 0.1
	teleport_to(p)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# ---------------------------------------------------------------- decisiones
func _pick_target() -> void:
	var search: float = Game.companion_stats.search_radius
	var leash: float = Game.companion_stats.leash_radius
	var origin := global_position + Vector3(0.0, 0.3, 0.0)
	# busca en radios crecientes para quedarse con el árbol más cercano
	for r in [2.5, 5.0, search]:
		_query_shape.radius = minf(float(r), search)
		_query.transform = Transform3D(Basis.IDENTITY, origin)
		var best: Node3D = null
		var best_d := INF
		for h in get_world_3d().direct_space_state.intersect_shape(_query, 128):
			var t := h["collider"] as Node3D
			if t == null or not t.has_method("hit"):
				continue
			var id := t.get_instance_id()
			if _ignored.has(id) and float(_ignored[id]) > _time:
				continue
			if _player != null and _flat_dist(t.global_position, _player.global_position) > leash:
				continue
			var d := _flat_dist(t.global_position, global_position)
			if d < best_d:
				best_d = d
				best = t
		if best != null:
			_target = best
			return


# ¿Hay algo cortable al frente y al alcance de la espada?
func _tree_in_front(reach: float) -> bool:
	var fwd := -visual.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	_query_shape.radius = reach + 0.35
	_query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, 0.3, 0.0))
	for h in get_world_3d().direct_space_state.intersect_shape(_query, 32):
		var t := h["collider"] as Node3D
		if t == null or not t.has_method("hit"):
			continue
		var d := t.global_position - global_position
		d.y = 0.0
		var dist := d.length()
		if dist < 0.01 or fwd.dot(d / dist) > 0.5:   # dentro de unos 60 grados al frente
			return true
	return false


# Devuelve hacia dónde moverse (o cero). Puede arrancar un ataque.
func _think(delta: float) -> Vector3:
	var s: Resource = Game.companion_stats
	var reach: float = s.attack_reach
	var follow: float = s.follow_distance
	var tele: float = s.teleport_distance

	if _target != null and not is_instance_valid(_target):
		_target = null
	if _target != null and bool(_target.get("is_cut")):
		_target = null

	if autonomous:
		_retarget_timer -= delta
		if _target == null and _retarget_timer <= 0.0:
			_retarget_timer = 0.5
			_pick_target()

	var goal := Vector3.ZERO
	var has_goal := false
	var stop_dist := 0.2
	if _target != null:
		goal = _target.global_position
		has_goal = true
		stop_dist = reach + 0.2
	elif _player != null:
		var dp := _flat_dist(global_position, _player.global_position)
		if dp > tele:
			_teleport_near_player()
			return Vector3.ZERO
		if dp > follow + 1.5:
			goal = _player.global_position
			has_goal = true
			stop_dist = follow
		else:
			_wander_timer -= delta
			if _wander_timer <= 0.0:
				_wander_timer = randf_range(3.0, 6.0)
				var off := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized() * randf_range(1.2, follow)
				_wander_goal = _player.global_position + off
			goal = _wander_goal
			has_goal = true
			stop_dist = 0.3

	var dir := Vector3.ZERO
	if has_goal:
		var to := goal - global_position
		to.y = 0.0
		var dist := to.length()
		if dist > stop_dist:
			dir = to / dist
			_face_dir = dir
		elif _target != null and dist > 0.001:
			_face_dir = to / dist   # llegó: mira al árbol

	# atacar: con un objetivo, o si está trabado contra algo cortable
	if autonomous and _cooldown <= 0.0 and (_target != null or _stuck_time > 0.5):
		_front_timer -= delta
		if _front_timer <= 0.0:
			_front_timer = 0.1
			if _tree_in_front(reach):
				_start_attack()
				return Vector3.ZERO

	# detección de atasco
	var speed2d := Vector2(velocity.x, velocity.z).length()
	var move_speed: float = s.move_speed
	if dir != Vector3.ZERO and speed2d < move_speed * 0.25:
		_stuck_time += delta
	else:
		_stuck_time = maxf(_stuck_time - delta * 2.0, 0.0)
	if _stuck_time > 1.6:
		_stuck_time = 0.0
		if _target != null:
			_ignored[_target.get_instance_id()] = _time + 6.0
			_target = null
		elif _player != null and _flat_dist(global_position, _player.global_position) > follow:
			_teleport_near_player()
			return Vector3.ZERO
	return dir


# ---------------------------------------------------------------- ataque (igual que el del jugador)
func _start_attack() -> void:
	attacking = true
	velocity.x = 0.0
	velocity.z = 0.0
	anim.play("attack")


func _on_animation_finished(_anim_name: StringName) -> void:
	attacking = false
	slashing = false
	_cooldown = float(Game.companion_stats.attack_cooldown)


# Los llama la animación "attack" (pistas de método), en los mismos instantes que la estela.
func _begin_slash() -> void:
	slashing = true
	_prev_swing = sword_pivot.rotation.y
	_hit_ids.clear()


func _end_slash() -> void:
	_check_slash()
	slashing = false


# Golpea los árboles que la hoja barrió desde el chequeo anterior hasta ahora (una vez por árbol y tajo).
func _check_slash() -> void:
	var cur := sword_pivot.rotation.y
	var lo := minf(_prev_swing, cur)
	var hi := maxf(_prev_swing, cur)
	_prev_swing = cur

	var reach := trail_tip.position.length()
	var to_local := visual.global_transform.affine_inverse()
	var damage: float = Game.companion_stats.attack_damage

	_query_shape.radius = reach + hit_tolerance
	_query.transform = Transform3D(Basis.IDENTITY, sword_pivot.global_position)
	var hits := get_world_3d().direct_space_state.intersect_shape(_query, 48)

	for h in hits:
		var t := h["collider"] as Node3D
		if t == null or not t.has_method("hit"):
			continue
		if _hit_ids.has(t.get_instance_id()):
			continue
		var v := to_local * t.global_position - sword_pivot.position
		v.y = 0.0
		var dist := v.length()
		if dist > reach + hit_tolerance:
			continue
		var ang := atan2(-v.x, -v.z)
		var margin := PI
		if dist > hit_tolerance:
			margin = asin(clampf(hit_tolerance / dist, 0.0, 1.0))
		if ang < lo - margin or ang > hi + margin:
			continue

		var d := t.global_position - global_position
		d.y = 0.0
		var dir: Vector3 = d.normalized() if d.length() > 0.001 else -visual.global_transform.basis.z
		_hit_ids[t.get_instance_id()] = true
		t.hit(dir, damage)


# ---------------------------------------------------------------- movimiento
func _physics_process(delta: float) -> void:
	_time += delta
	if slashing:
		_check_slash()
	if _player == null:
		_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player != null:
			add_collision_exception_with(_player)

	var dir := Vector3.ZERO
	if not attacking:
		_cooldown = maxf(_cooldown - delta, 0.0)
		dir = _think(delta)

	var move_speed: float = Game.companion_stats.move_speed
	var target := dir * move_speed
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(target.x, target.z), accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y

	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta

	move_and_slide()

	if not attacking and _face_dir.length() > 0.1:
		var ang := atan2(-_face_dir.x, -_face_dir.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, ang, 1.0 - exp(-turn_speed * delta))
