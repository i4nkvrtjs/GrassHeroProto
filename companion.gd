extends CharacterBody3D
## Compañero (castor). Corta árboles por su cuenta con su espada, igual que el jugador pero con peores stats
## (Game.companion_stats, base en companion_stats.tres). Modelo, espada, estela y animación de ataque
## viven en companion.tscn; es la misma estructura que el jugador, así que se puede reemplazar el modelo igual.
##
## COMPORTAMIENTO
##  - Solo corta mientras el jugador esté cortando: si el jugador pasa work_timeout segundos (3) sin pegarle
##    a nada, el compañero deja lo que hacía y se coloca cerca del jugador. Al volver a cortar el jugador, retoma.
##  - Si hay árboles cerca, elige el más cercano (hasta search_radius, sin alejarse más de leash_radius
##    del jugador) y camina hacia él.
##  - SOLO ATACA cuando el tajo va a pegarle de verdad: usa exactamente la misma geometría que el golpe
##    (pivote de la espada, alcance y arco del tajo), así nunca "golpea al aire".
##  - Seguro: si dos tajos seguidos no le pegan a nada, descarta ese objetivo un rato y busca otro.
##  - Como no puede esquivar el bosque denso, si algo le tapa el camino lo corta.
##  - Sin trabajo, se queda cerca del jugador (follow_distance) y deambula un poco.
##  - Si queda muy lejos o trabado, reaparece al lado del jugador.
## Sus cortes dan recursos al inventario, igual que los del jugador.

const AttackUtil := preload("res://attack_util.gd")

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
var _swing_min := -1.92            # arco del tajo (se lee de la animación "attack")
var _swing_max := 1.75
var _blade_base := 0.11
var _blade_mesh_len := 0.0
var _target: Node3D
var _player: Node3D
var _time := 0.0
var _last_player_hit := -1.0e9     # cuándo fue la última vez que el jugador le pegó a algo
var _retarget_timer := 0.0
var _cooldown := 0.0
var _stuck_time := 0.0
var _miss_count := 0               # tajos seguidos que no le pegaron a nada
var _swing_hit := false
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

	_read_swing_arc()
	_apply_stats()
	Game.stats_changed.connect(_apply_stats)
	anim.animation_finished.connect(_on_animation_finished)


# Lee de la animación "attack" cuánto gira la hoja (mínimo y máximo de la rotación en Y).
func _read_swing_arc() -> void:
	var a := anim.get_animation("attack")
	if a == null:
		return
	var tr := a.find_track(^"Visual/SwordPivot:rotation", Animation.TYPE_VALUE)
	if tr < 0:
		return
	var lo := INF
	var hi := -INF
	for k in a.track_get_key_count(tr):
		var v: Vector3 = a.track_get_key_value(tr, k)
		lo = minf(lo, v.y)
		hi = maxf(hi, v.y)
	_swing_min = lo
	_swing_max = hi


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


# ¿Puede el compañero cortar este árbol? (los árboles duros piden un nivel de corte)
func _can_cut(t: Node3D) -> bool:
	if not t.has_method("can_be_cut_by"):
		return true
	var level: float = Game.companion_stats.cut_level
	return t.can_be_cut_by(level)


# true si no hay una pared (edificio, arco) entre el compañero y el árbol.
func _line_clear_to(t: Node3D) -> bool:
	var target := t.global_position + Vector3(0.0, 0.5, 0.0)
	if not AttackUtil.line_clear(self, global_position + Vector3(0.0, 0.5, 0.0), target):
		return false
	return AttackUtil.line_clear(self, sword_pivot.global_position, target)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _on_player_hit(_count: int) -> void:
	_last_player_hit = _time


# ---------------------------------------------------------------- geometría del tajo
# ¿Le va a pegar el tajo a este árbol desde donde está parado y hacia donde mira?
# Es la MISMA cuenta que hace _check_slash (pivote de la espada, alcance y arco), con el arco achicado
# unos grados de cada lado para tener margen. Por eso nunca decide atacar algo que el tajo no alcanza.
func _would_hit(t: Node3D) -> bool:
	if not _can_cut(t):
		return false
	var v := visual.global_transform.affine_inverse() * t.global_position - sword_pivot.position
	v.y = 0.0
	var dist := v.length()
	if dist > _reach + hit_tolerance:
		return false
	var margin := PI
	if dist > hit_tolerance:
		margin = asin(clampf(hit_tolerance / dist, 0.0, 1.0))
	var ang := atan2(-v.x, -v.z)
	var in_arc := ang >= _swing_min + 0.17 - margin and ang <= _swing_max - 0.17 + margin
	return in_arc and _line_clear_to(t)


# ¿Hay algún árbol cortable que el tajo alcance desde acá? (para abrirse camino)
func _any_hittable() -> bool:
	_query_shape.radius = _reach + hit_tolerance + sword_pivot.position.length() + 0.3
	_query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0.0, 0.3, 0.0))
	for h in get_world_3d().direct_space_state.intersect_shape(_query, 48):
		var t := h["collider"] as Node3D
		if t != null and t.has_method("hit") and _would_hit(t):
			return true
	return false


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
			if not _line_clear_to(t):
				continue   # detrás de una pared: no es un objetivo
			if not _can_cut(t):
				continue   # árbol duro: no es un objetivo
			var d := _flat_dist(t.global_position, global_position)
			if d < best_d:
				best_d = d
				best = t
		if best != null:
			_target = best
			return


# Devuelve hacia dónde moverse (o cero). Puede arrancar un ataque.
func _think(delta: float) -> Vector3:
	var s: Resource = Game.companion_stats
	var follow: float = s.follow_distance
	var tele: float = s.teleport_distance
	var timeout: float = s.work_timeout
	var move_speed: float = s.move_speed

	# solo trabaja mientras el jugador esté cortando
	var working := autonomous and (_time - _last_player_hit) <= timeout
	if not working:
		_target = null
	if _target != null and not is_instance_valid(_target):
		_target = null
	if _target != null and bool(_target.get("is_cut")):
		_target = null

	if working:
		_retarget_timer -= delta
		if _target == null and _retarget_timer <= 0.0:
			_retarget_timer = 0.5
			_pick_target()

	var dir := Vector3.ZERO
	if _target != null:
		var to := _target.global_position - global_position
		to.y = 0.0
		var dist := to.length()
		if dist > 0.001:
			_face_dir = to / dist
		if _would_hit(_target):
			# al alcance del tajo: se queda parado y ataca apenas puede
			if _cooldown <= 0.0:
				_start_attack()
			return Vector3.ZERO
		dir = _face_dir
		# trabado contra algo que no es el objetivo: lo corta para abrirse camino
		if _stuck_time > 0.5 and _cooldown <= 0.0 and _any_hittable():
			_start_attack()
			return Vector3.ZERO
	elif _player != null:
		var dp := _flat_dist(global_position, _player.global_position)
		if dp > tele:
			_teleport_near_player()
			return Vector3.ZERO
		var goal := Vector3.ZERO
		var has_goal := false
		var stop_dist := 0.3
		if dp > follow + 1.0:
			goal = _player.global_position      # se coloca cerca del jugador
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
		if has_goal:
			var to2 := goal - global_position
			to2.y = 0.0
			var d2 := to2.length()
			if d2 > stop_dist:
				dir = to2 / d2
				_face_dir = dir

	# detección de atasco
	var speed2d := Vector2(velocity.x, velocity.z).length()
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
	_swing_hit = false
	velocity.x = 0.0
	velocity.z = 0.0
	anim.play("attack")


func _on_animation_finished(_anim_name: StringName) -> void:
	attacking = false
	slashing = false
	_cooldown = float(Game.companion_stats.attack_cooldown)
	# seguro: si el tajo no le pegó a nada, cuenta; a los dos seguidos descarta el objetivo
	if _swing_hit:
		_miss_count = 0
	else:
		_miss_count += 1
		if _miss_count >= 2:
			_miss_count = 0
			if _target != null and is_instance_valid(_target):
				_ignored[_target.get_instance_id()] = _time + 8.0
			_target = null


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
		if not _can_cut(t):
			continue
		if not _line_clear_to(t):
			continue
		_hit_ids[t.get_instance_id()] = true
		_swing_hit = true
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
			if _player.has_signal("hit_landed"):
				_player.connect("hit_landed", _on_player_hit)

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
