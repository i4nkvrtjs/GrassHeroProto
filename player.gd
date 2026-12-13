extends CharacterBody3D
## Jugador. Modelo, espada, estela, haces y animación de ataque viven en player.tscn.
## Para cambiar el modelo: reemplazá el contenido del nodo Visual/Model (dejá Visual, SwordPivot,
## SpecialBeam y ChargePreview).
##
## Todos los números de combate vienen de Game.stats (base en player_stats.tres):
## stamina, alcance y daño de la espada, velocidad de ataque, movimiento y ataque especial.
##
## ATAQUE NORMAL: tocar el botón. La zona de golpe es lo que barre la hoja (coincide con la estela).
## ATAQUE ESPECIAL: mantener el botón special_hold_time segundos (se muestra el cono que se va
## llenando y la espada crece; cuando está listo parpadea). Se ejecuta AL SOLTAR el botón: corta lo que
## esté dentro del cono (special_range / special_angle) y cuesta special_cost de stamina.
## Si se suelta antes de tiempo (o sin stamina para el especial), sale el ataque normal.
## El especial también rompe las cajas de puzzle (sokoban_box.gd): vuelven a su posición inicial. No gasta stamina.

signal hit_landed(count: int)

const AttackUtil := preload("res://attack_util.gd")

@export var accel := 45.0
@export var gravity := 25.0
@export var turn_speed := 16.0
@export_group("Ataque")
@export var can_attack := true      # en el campamento se desactiva (no ataca ni gasta stamina)
@export var attack_lunge := 3.0     # impulso hacia adelante al atacar
@export var hit_tolerance := 0.2    # radio del tronco: margen para considerar que se lo toca
## Rebote al pegarle a un árbol que todavía no puede cortar: velocidad hacia atrás (m/s) y tiempo aturdido (s).
@export var bounce_speed := 4.5
@export var bounce_stun_time := 0.35
## Fracción de la velocidad de movimiento mientras se mantiene apretado el ataque.
@export_range(0.0, 1.0) var charge_move_factor := 0.5
## Cuánto dura el haz visual del ataque especial.
@export var special_duration := 0.35
@export_group("Espada")
## 0 = espada guardada (chica), 1 = extendida al alcance completo. La animación "attack" la anima.
@export_range(0.0, 1.0) var sword_extension := 0.0:
	set(value):
		sword_extension = value
		if is_node_ready():
			_apply_blade()
## Largo de la hoja en reposo, como fracción del largo completo.
@export_range(0.05, 1.0) var rest_blade_scale := 0.3

var controls_enabled := true
var attacking := false
var slashing := false               # true solo mientras la hoja está en el tajo (lo marca la animación)
var bob_t := 0.0
var _stun_time := 0.0              # aturdido tras un rebote: no se mueve ni ataca
var _rest_sword_rot := Vector3.ZERO

var _prev_swing := 0.0
var _reach := 0.73
var _reach_owner: Object = null     # quién está fijando el alcance (un puzzle), o null
var _forced_reach := 0.0
var _blade_base := 0.11             # dónde empieza la hoja (se lee de la escena)
var _blade_mesh_len := 0.0
var _charging := false
var _charge_time := 0.0
var _swing_paid := false            # el tajo actual ya gastó su stamina (se gasta una sola vez por tajo)
var _hit_ids: Dictionary = {}       # árboles ya golpeados en este tajo (un golpe por árbol por tajo)
var _query := PhysicsShapeQueryParameters3D.new()
var _query_shape := CylinderShape3D.new()

@onready var visual: Node3D = $Visual
@onready var anim: AnimationPlayer = $AnimationPlayer
@onready var sword_pivot: Node3D = $Visual/SwordPivot
@onready var blade: MeshInstance3D = $Visual/SwordPivot/Blade
@onready var trail_tip: Node3D = $Visual/SwordPivot/TrailTip
@onready var special_beam: MeshInstance3D = $Visual/SpecialBeam
@onready var charge_preview: MeshInstance3D = $Visual/ChargePreview


func _ready() -> void:
	add_to_group("player")
	_rest_sword_rot = sword_pivot.rotation
	floor_snap_length = 0.5                 # para no despegarse del suelo en pendientes
	floor_max_angle = deg_to_rad(50.0)

	var box := blade.mesh as BoxMesh
	if box != null:
		_blade_mesh_len = box.size.z
		_blade_base = -blade.position.z - _blade_mesh_len * 0.5

	# consulta de física para encontrar árboles cerca (capa 2 = árboles); cilindro alto para que cuenten las pendientes
	_query_shape.height = 3.0
	_query.shape = _query_shape
	_query.collision_mask = 2

	_apply_stats()
	Game.stats_changed.connect(_apply_stats)
	anim.animation_finished.connect(_on_animation_finished)


# Aplica alcance, velocidad de ataque y haces. Se vuelve a llamar cuando se compra una mejora.
func _apply_stats() -> void:
	var atk_speed: float = Game.stats.attack_speed
	var stat_reach: float = Game.stats.attack_reach
	if _reach_owner != null:
		stat_reach = _forced_reach
	anim.speed_scale = atk_speed
	_reach = maxf(stat_reach, _blade_base + 0.1)
	trail_tip.position.z = -_reach
	_apply_blade()
	_build_special_mesh()


# Fija el alcance de la espada sin tocar las stats (dentro de un puzzle). owner distingue quién lo pide.
func force_reach(owner_obj: Object, reach: float) -> void:
	if _reach_owner == owner_obj and is_equal_approx(_forced_reach, reach):
		return
	_reach_owner = owner_obj
	_forced_reach = reach
	_apply_stats()


# Vuelve al alcance de las stats (solo si lo había fijado el mismo owner).
func release_reach(owner_obj: Object) -> void:
	if _reach_owner == owner_obj:
		_reach_owner = null
		_apply_stats()


# Largo visible de la hoja: chico en reposo, completo (= alcance) durante el ataque.
func _apply_blade() -> void:
	if _blade_mesh_len <= 0.0:
		return
	var full_len := maxf(_reach - _blade_base, 0.05)
	var blade_len := lerpf(full_len * rest_blade_scale, full_len, sword_extension)
	blade.scale.z = blade_len / _blade_mesh_len
	blade.position.z = -(_blade_base + blade_len * 0.5)


# Abanico del tamaño exacto del cono (largo y apertura de las stats). Lo usan el haz del ataque
# y la vista previa de la carga.
func _build_special_mesh() -> void:
	var range_m: float = Game.stats.special_range
	var angle := deg_to_rad(float(Game.stats.special_angle))
	var segs := 20
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	verts.append(Vector3.ZERO)
	cols.append(Color(1.0, 1.0, 1.0, 0.0))
	for i in segs + 1:
		var a := -angle * 0.5 + angle * float(i) / float(segs)
		verts.append(Vector3(sin(a) * range_m, 0.0, -cos(a) * range_m))   # a = 0 apunta hacia adelante (-Z)
		cols.append(Color(0.75, 0.95, 1.0, 0.9))
	for i in segs:
		idx.append(0)
		idx.append(i + 1)
		idx.append(i + 2)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	special_beam.mesh = m
	charge_preview.mesh = m


# ---------------------------------------------------------------- entrada de ataque
# Se lee por polling: tocar = ataque normal; mantener y soltar = ataque especial.
func _update_attack_input(delta: float) -> void:
	if not controls_enabled or not can_attack or attacking or _stun_time > 0.0:
		_cancel_charge()
		return

	var special_on: bool = Game.stats.special_enabled
	if not special_on:
		if Input.is_action_just_pressed("attack"):
			_start_attack()
		return

	if Input.is_action_just_pressed("attack"):
		_charging = true
		_charge_time = 0.0
	if not _charging:
		return

	var hold: float = maxf(float(Game.stats.special_hold_time), 0.01)
	var cost: float = Game.stats.special_cost
	if Input.is_action_pressed("attack"):
		_charge_time += delta
		_show_charge(clampf(_charge_time / hold, 0.0, 1.0), _charge_time >= hold, Game.has_stamina(cost))
	else:
		# soltó el botón: si estaba cargado y alcanza la stamina, especial; si no, ataque normal
		var charged := _charge_time >= hold
		_cancel_charge()
		if charged and Game.has_stamina(cost):
			_start_special()
		else:
			_start_attack()


# Indicación de carga: el cono previo crece con la carga y la espada se alarga.
# Listo = parpadea dorado; cargado pero sin stamina = rojo.
func _show_charge(progress: float, ready: bool, affordable: bool) -> void:
	charge_preview.visible = true
	var s := lerpf(0.2, 1.0, progress)
	charge_preview.scale = Vector3(s, 1.0, s)
	sword_extension = progress * 0.6
	var mat := charge_preview.material_override as StandardMaterial3D
	if mat == null:
		return
	if not ready:
		mat.albedo_color = Color(1.0, 1.0, 1.0, 0.2 + 0.25 * progress)
	elif affordable:
		mat.albedo_color = Color(1.0, 0.9, 0.4, 0.55 + 0.3 * sin(Time.get_ticks_msec() * 0.02))
	else:
		mat.albedo_color = Color(1.0, 0.3, 0.3, 0.5)


func _cancel_charge() -> void:
	if _charging or charge_preview.visible:
		_charging = false
		charge_preview.visible = false
		sword_extension = 0.0


func _start_attack() -> void:
	if not Game.can_attack():   # sin stamina para otro corte: fin de la run
		_out_of_stamina()
		return
	attacking = true
	var fwd := -visual.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	velocity.x = fwd.x * attack_lunge
	velocity.z = fwd.z * attack_lunge
	anim.play("attack")


func _on_animation_finished(_anim_name: StringName) -> void:
	attacking = false
	slashing = false
	_check_out_of_stamina()


func _check_out_of_stamina() -> void:
	# se terminó la stamina: después del último ataque, al campamento
	if can_attack and not Game.can_attack():
		_out_of_stamina()


func _out_of_stamina() -> void:
	controls_enabled = false
	Game.go_to_camp()


# true si no hay una pared (edificio, arco) entre el jugador y el árbol. Se revisa desde el cuerpo
# y desde el pivote de la espada, así que un golpe no puede pasar por encima ni por el borde de una pared.
func _line_clear_to(t: Node3D) -> bool:
	var target := t.global_position + Vector3(0.0, 0.5, 0.0)
	if not AttackUtil.line_clear(self, global_position + Vector3(0.0, 0.5, 0.0), target):
		return false
	return AttackUtil.line_clear(self, sword_pivot.global_position, target)


# ¿Es un árbol duro que todavía no puede cortar? (necesita un nivel de corte que el jugador no tiene)
func _is_blocked(t: Node3D) -> bool:
	if not t.has_method("can_be_cut_by"):
		return false
	var level: float = Game.stats.cut_level
	return not t.can_be_cut_by(level)


# La espada rebota contra el árbol: se corta el tajo, la espada retrocede y el jugador sale lanzado
# un poco hacia atrás, aturdido un instante.
func _bounce_off(dir_to_tree: Vector3) -> void:
	if _stun_time > 0.0:
		return
	var contact_rot := sword_pivot.rotation
	anim.stop()   # la espada y la estela vuelven al estado de reposo
	slashing = false
	attacking = false
	_charging = false
	_stun_time = bounce_stun_time

	var back := -dir_to_tree
	back.y = 0.0
	back = back.normalized()
	velocity.x = back.x * bounce_speed
	velocity.z = back.z * bounce_speed

	# la espada queda donde chocó, retrocede de golpe y vuelve a la posición de reposo
	sword_pivot.rotation = contact_rot
	sword_extension = 1.0
	var tw := create_tween()
	tw.tween_property(sword_pivot, "rotation:y", contact_rot.y - 0.7, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(sword_pivot, "rotation", _rest_sword_rot, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var tw2 := create_tween()
	tw2.tween_property(self, "sword_extension", 0.0, 0.4)


# Aplica un golpe a un árbol. Los árboles de varios golpes usan hit(); los demás, cut().
func _hit_target(t: Node3D, dir: Vector3, damage: float) -> void:
	if t.has_method("hit"):
		t.hit(dir, damage)
	else:
		t.cut(dir)


# ---------------------------------------------------------------- ataque especial
func _start_special() -> void:
	var cost: float = Game.stats.special_cost
	if not Game.has_stamina(cost):
		return
	attacking = true
	var fwd := -visual.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	velocity.x = fwd.x * attack_lunge * 0.5
	velocity.z = fwd.z * attack_lunge * 0.5

	special_beam.transparency = 0.0
	special_beam.visible = true
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "sword_extension", 1.0, 0.08)
	tw.tween_callback(_hit_cone).set_delay(0.08)
	tw.tween_property(special_beam, "transparency", 1.0, special_duration).set_delay(0.05)
	tw.chain().tween_callback(_end_special)


func _end_special() -> void:
	special_beam.visible = false
	sword_extension = 0.0
	attacking = false
	_check_out_of_stamina()


# Pega a todo lo que está dentro del cono (mismo tamaño que el haz visual).
func _hit_cone() -> void:
	var range_m: float = Game.stats.special_range
	var half := deg_to_rad(float(Game.stats.special_angle)) * 0.5
	var damage := float(Game.stats.attack_damage) * float(Game.stats.special_damage_multiplier)
	var fwd := -visual.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var origin := visual.global_position

	_query_shape.radius = range_m + maxf(hit_tolerance, 0.55)
	_query.transform = Transform3D(Basis.IDENTITY, origin + Vector3(0.0, 0.5, 0.0))
	var count := 0
	for h in get_world_3d().direct_space_state.intersect_shape(_query, 128):
		var t := h["collider"] as Node3D
		if t == null or not (t.has_method("hit") or t.has_method("cut") or t.has_method("break_box")):
			continue
		var tol := hit_tolerance
		var big = t.get("hit_radius")   # los objetos grandes (cajas) se alcanzan desde más lejos
		if big != null:
			tol = maxf(tol, float(big))
		var d := t.global_position - origin
		d.y = 0.0
		var dist := d.length()
		if dist > range_m + tol:
			continue
		var dir := fwd
		if dist > 0.001:
			dir = d / dist
		if dist > tol:
			var margin := asin(clampf(tol / dist, 0.0, 1.0))
			if acos(clampf(fwd.dot(dir), -1.0, 1.0)) > half + margin:
				continue
		if not _line_clear_to(t):
			continue
		if t.has_method("break_box"):
			t.break_box(dir)   # caja de puzzle: se rompe y vuelve a su posición inicial
			continue
		if _is_blocked(t):
			t.on_blocked_hit(dir)   # el haz no lo corta: solo sacudón y chispas, sin rebote
			continue
		_hit_target(t, dir, damage)
		count += 1
	if count > 0:
		Game.spend_stamina(float(Game.stats.special_cost))   # el especial gasta stamina solo si cortó algo
		hit_landed.emit(count)


# ---------------------------------------------------------------- ataque normal (barrido de la hoja)
# Los llama la animación "attack" (pistas de método): empieza y termina el tajo,
# en los mismos instantes en que se prende y se apaga la estela.
func _begin_slash() -> void:
	slashing = true
	_prev_swing = sword_pivot.rotation.y
	_hit_ids.clear()
	_swing_paid = false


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
	var damage: float = Game.stats.attack_damage
	var count := 0
	var blocked := false
	var blocked_dir := Vector3.ZERO

	# solo los árboles dentro del cilindro del alcance (la física filtra, aunque haya miles)
	_query_shape.radius = reach + maxf(hit_tolerance, 0.55)
	_query.transform = Transform3D(Basis.IDENTITY, sword_pivot.global_position)
	var hits := get_world_3d().direct_space_state.intersect_shape(_query, 48)

	for h in hits:
		var t := h["collider"] as Node3D
		if t == null or not (t.has_method("hit") or t.has_method("cut") or t.has_method("push")):
			continue
		if _hit_ids.has(t.get_instance_id()):
			continue
		var tol := hit_tolerance
		var big = t.get("hit_radius")   # los objetos grandes (cajas) se alcanzan desde más lejos
		if big != null:
			tol = maxf(tol, float(big))
		# posición del árbol respecto del pivote de la espada (en el espacio del modelo)
		var v := to_local * t.global_position - sword_pivot.position
		v.y = 0.0
		var dist := v.length()
		if dist > reach + tol:
			continue
		# ángulo del árbol visto desde el pivote; 0 = justo al frente (igual que rotation.y de la espada)
		var ang := atan2(-v.x, -v.z)
		var margin := PI
		if dist > tol:
			margin = asin(clampf(tol / dist, 0.0, 1.0))
		if ang < lo - margin or ang > hi + margin:
			continue

		var d := t.global_position - global_position
		d.y = 0.0
		var dir: Vector3 = d.normalized() if d.length() > 0.001 else -visual.global_transform.basis.z
		if not _line_clear_to(t):
			continue
		_hit_ids[t.get_instance_id()] = true
		if t.has_method("push"):
			t.push(dir)   # caja de puzzle: sale deslizándose
			continue
		if _is_blocked(t):
			t.on_blocked_hit(dir)   # sacudón y chispas en el árbol
			blocked = true
			blocked_dir = dir
			continue
		if not _swing_paid:
			if not Game.has_stamina(float(Game.stats.attack_cost)):
				continue   # sin stamina la espada no corta
			Game.spend_stamina()   # un tajo que corta algo gasta attack_cost UNA vez, sin importar cuántos objetos corte
			_swing_paid = true
		_hit_target(t, dir, damage)
		count += 1

	if count > 0:
		hit_landed.emit(count)
	if blocked:
		_bounce_off(blocked_dir)


# ---------------------------------------------------------------- movimiento
func _physics_process(delta: float) -> void:
	if slashing:
		_check_slash()
	if _stun_time > 0.0:
		_stun_time -= delta
		if _stun_time <= 0.0:
			_check_out_of_stamina()
	_update_attack_input(delta)

	var dir := Vector3.ZERO
	if controls_enabled and not attacking and _stun_time <= 0.0:
		var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		var cam := get_viewport().get_camera_3d()
		var yaw := cam.global_rotation.y if cam != null else 0.0
		dir = Basis(Vector3.UP, yaw) * Vector3(v.x, 0.0, v.y)

	var move_speed: float = Game.stats.move_speed
	var factor := charge_move_factor if _charging else 1.0
	var target := dir * move_speed * factor
	var acc := accel * (0.2 if attacking else (0.25 if _stun_time > 0.0 else 1.0))
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(target.x, target.z), acc * delta)
	velocity.x = hv.x
	velocity.z = hv.y

	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= gravity * delta

	move_and_slide()

	# orientar el modelo hacia donde camina
	if dir.length() > 0.1 and not attacking:
		var ang := atan2(-dir.x, -dir.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, ang, 1.0 - exp(-turn_speed * delta))

	# saltito al caminar
	var spd := Vector2(velocity.x, velocity.z).length()
	if spd > 0.3 and not attacking:
		bob_t += delta * 11.0
		visual.position.y = absf(sin(bob_t)) * 0.04
	else:
		visual.position.y = move_toward(visual.position.y, 0.0, delta * 0.4)
