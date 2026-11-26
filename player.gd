extends CharacterBody3D
## Jugador. Modelo, espada, estela, haz especial y animación de ataque viven en player.tscn.
## Para cambiar el modelo: reemplazá el contenido del nodo Visual/Model (dejá Visual, SwordPivot y SpecialBeam).
##
## Todos los números de combate vienen de Game.stats (base en player_stats.tres):
## stamina, alcance de la espada, velocidad de ataque, movimiento y ataque especial.
##
## ATAQUE NORMAL: tocar el botón. La zona de golpe es lo que barre la hoja (coincide con la estela).
## ATAQUE ESPECIAL: mantener el botón special_hold_time segundos. Corta todo lo que esté dentro
## de un cono hacia adelante (special_range / special_angle) y cuesta special_cost de stamina.

signal hit_landed(count: int)

@export var accel := 45.0
@export var gravity := 25.0
@export var turn_speed := 16.0
@export_group("Ataque")
@export var can_attack := true      # en el campamento se desactiva (no ataca ni gasta stamina)
@export var attack_lunge := 3.0     # impulso hacia adelante al atacar
@export var hit_tolerance := 0.2    # radio del tronco: margen para considerar que se lo toca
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

var _prev_swing := 0.0
var _reach := 0.73
var _blade_base := 0.11             # dónde empieza la hoja (se lee de la escena)
var _blade_mesh_len := 0.0
var _charging := false
var _charge_time := 0.0
var _special_blocked := false
var _query := PhysicsShapeQueryParameters3D.new()
var _query_shape := CylinderShape3D.new()

@onready var visual: Node3D = $Visual
@onready var anim: AnimationPlayer = $AnimationPlayer
@onready var sword_pivot: Node3D = $Visual/SwordPivot
@onready var blade: MeshInstance3D = $Visual/SwordPivot/Blade
@onready var trail_tip: Node3D = $Visual/SwordPivot/TrailTip
@onready var special_beam: MeshInstance3D = $Visual/SpecialBeam


func _ready() -> void:
	add_to_group("player")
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


# Aplica alcance, velocidad de ataque y haz especial. Se vuelve a llamar cuando se compra una mejora.
func _apply_stats() -> void:
	var atk_speed: float = Game.stats.attack_speed
	var stat_reach: float = Game.stats.attack_reach
	anim.speed_scale = atk_speed
	_reach = maxf(stat_reach, _blade_base + 0.1)
	trail_tip.position.z = -_reach
	_apply_blade()
	_build_special_mesh()


# Largo visible de la hoja: chico en reposo, completo (= alcance) durante el ataque.
func _apply_blade() -> void:
	if _blade_mesh_len <= 0.0:
		return
	var full_len := maxf(_reach - _blade_base, 0.05)
	var blade_len := lerpf(full_len * rest_blade_scale, full_len, sword_extension)
	blade.scale.z = blade_len / _blade_mesh_len
	blade.position.z = -(_blade_base + blade_len * 0.5)


# Haz del ataque especial: un abanico del tamaño exacto del cono (largo y apertura de las stats).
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


# ---------------------------------------------------------------- entrada de ataque
# Se lee por polling: tocar = ataque normal; mantener = ataque especial.
func _update_attack_input(delta: float) -> void:
	if not controls_enabled or not can_attack or attacking:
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
		_special_blocked = false
	if not _charging:
		return

	if Input.is_action_pressed("attack"):
		_charge_time += delta
		var hold: float = Game.stats.special_hold_time
		var cost: float = Game.stats.special_cost
		sword_extension = clampf(_charge_time / maxf(hold, 0.01), 0.0, 1.0) * 0.6   # la espada "carga" creciendo
		if _charge_time >= hold and not _special_blocked:
			if Game.has_stamina(cost):
				_charging = false
				_start_special()
			else:
				_special_blocked = true   # sin stamina para el especial: al soltar sale el normal
	else:
		_charging = false
		sword_extension = 0.0
		_start_attack()


func _cancel_charge() -> void:
	if _charging:
		_charging = false
		sword_extension = 0.0


func _start_attack() -> void:
	if not Game.spend_stamina():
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


# ---------------------------------------------------------------- ataque especial
func _start_special() -> void:
	var cost: float = Game.stats.special_cost
	if not Game.spend_stamina(cost):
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


# Corta todo lo que está dentro del cono (mismo tamaño que el haz visual).
func _hit_cone() -> void:
	var range_m: float = Game.stats.special_range
	var half := deg_to_rad(float(Game.stats.special_angle)) * 0.5
	var fwd := -visual.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var origin := visual.global_position

	_query_shape.radius = range_m + hit_tolerance
	_query.transform = Transform3D(Basis.IDENTITY, origin + Vector3(0.0, 0.5, 0.0))
	var count := 0
	for h in get_world_3d().direct_space_state.intersect_shape(_query, 128):
		var t := h["collider"] as Node3D
		if t == null or not t.has_method("cut"):
			continue
		var d := t.global_position - origin
		d.y = 0.0
		var dist := d.length()
		if dist > range_m + hit_tolerance:
			continue
		var dir := fwd
		if dist > 0.001:
			dir = d / dist
		if dist > hit_tolerance:
			var margin := asin(clampf(hit_tolerance / dist, 0.0, 1.0))
			if acos(clampf(fwd.dot(dir), -1.0, 1.0)) > half + margin:
				continue
		t.cut(dir)
		count += 1
	if count > 0:
		hit_landed.emit(count)


# ---------------------------------------------------------------- ataque normal (barrido de la hoja)
# Los llama la animación "attack" (pistas de método): empieza y termina el tajo,
# en los mismos instantes en que se prende y se apaga la estela.
func _begin_slash() -> void:
	slashing = true
	_prev_swing = sword_pivot.rotation.y


func _end_slash() -> void:
	_check_slash()
	slashing = false


# Corta los árboles que la hoja barrió desde el chequeo anterior hasta ahora.
func _check_slash() -> void:
	var cur := sword_pivot.rotation.y
	var lo := minf(_prev_swing, cur)
	var hi := maxf(_prev_swing, cur)
	_prev_swing = cur

	var reach := trail_tip.position.length()
	var to_local := visual.global_transform.affine_inverse()
	var count := 0

	# solo los árboles dentro del cilindro del alcance (la física filtra, aunque haya miles)
	_query_shape.radius = reach + hit_tolerance
	_query.transform = Transform3D(Basis.IDENTITY, sword_pivot.global_position)
	var hits := get_world_3d().direct_space_state.intersect_shape(_query, 48)

	for h in hits:
		var t := h["collider"] as Node3D
		if t == null or not t.has_method("cut"):
			continue
		# posición del árbol respecto del pivote de la espada (en el espacio del modelo)
		var v := to_local * t.global_position - sword_pivot.position
		v.y = 0.0
		var dist := v.length()
		if dist > reach + hit_tolerance:
			continue
		# ángulo del árbol visto desde el pivote; 0 = justo al frente (igual que rotation.y de la espada)
		var ang := atan2(-v.x, -v.z)
		var margin := PI
		if dist > hit_tolerance:
			margin = asin(clampf(hit_tolerance / dist, 0.0, 1.0))
		if ang < lo - margin or ang > hi + margin:
			continue

		var d := t.global_position - global_position
		d.y = 0.0
		var dir: Vector3 = d.normalized() if d.length() > 0.001 else -visual.global_transform.basis.z
		t.cut(dir)
		count += 1

	if count > 0:
		hit_landed.emit(count)


# ---------------------------------------------------------------- movimiento
func _physics_process(delta: float) -> void:
	if slashing:
		_check_slash()
	_update_attack_input(delta)

	var dir := Vector3.ZERO
	if controls_enabled and not attacking:
		var v := Input.get_vector("move_left", "move_right", "move_up", "move_down")
		var cam := get_viewport().get_camera_3d()
		var yaw := cam.global_rotation.y if cam != null else 0.0
		dir = Basis(Vector3.UP, yaw) * Vector3(v.x, 0.0, v.y)

	var move_speed: float = Game.stats.move_speed
	var factor := charge_move_factor if _charging else 1.0
	var target := dir * move_speed * factor
	var acc := accel * (0.2 if attacking else 1.0)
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
