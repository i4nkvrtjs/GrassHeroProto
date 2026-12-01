extends Camera3D
## Cámara orbital: el mouse gira alrededor del jugador, la rueda hace zoom.
## Se alterna con la cámara isométrica con la tecla C (ver main.gd).
## Mientras está activa, activa la transparencia circular (cutout.gdshader) en lo que se interponga.
##
## Todos los límites están como variables exportadas. Los valores por defecto reproducen el
## comportamiento anterior: sin límite horizontal ni de altura, solo el rango de inclinación.

@export var target_path: NodePath = ^"../Player"
@export var target_offset := Vector3(0.0, 0.6, 0.0)
@export_group("Distancia (zoom)")
@export var distance := 9.0
@export var min_distance := 3.0
@export var max_distance := 18.0
@export var zoom_step := 1.0
@export_group("Mouse")
## Sensibilidad horizontal (radianes por píxel).
@export var mouse_sensitivity := 0.003
## Multiplica la sensibilidad vertical. 0 = bloquea el movimiento vertical.
@export var vertical_sensitivity_scale := 1.0
@export var invert_vertical := false
## Captura el mouse mientras esta cámara está activa.
@export var capture_mouse := true
@export_group("Límites verticales")
## Inclinación mínima y máxima en grados (negativo = mirando hacia abajo). -80 = casi desde arriba, -8 = casi al ras.
@export_range(-89.0, 0.0) var min_pitch := -80.0
@export_range(-89.0, 89.0) var max_pitch := -8.0
## Además de la inclinación, limita la ALTURA de la cámara sobre el jugador (en metros).
## Va junto con la distancia: con el zoom la inclinación permitida se ajusta sola.
@export var limit_height := false
@export var min_height_above_target := 1.0
@export var max_height_above_target := 12.0
@export_group("Límites horizontales")
## Limita cuánto se puede girar alrededor del jugador (ángulos absolutos del mundo, en grados).
## La cámara arranca en 45°, así que ese valor debe quedar dentro del rango.
@export var limit_yaw := false
@export var min_yaw_degrees := 0.0
@export var max_yaw_degrees := 90.0
@export_group("Seguimiento")
## Suavizado del seguimiento (la rotación con el mouse es directa).
@export var follow_smoothing := 12.0
@export_group("Transparencia")
## Radio del agujero alrededor del jugador, en metros medidos en el jugador. 0 = desactivado.
@export var cutout_radius := 1.3
@export var shake_decay := 0.5

var target: Node3D
var yaw := 0.0
var pitch := 0.0
var shake := 0.0
var _focus := Vector3.ZERO
var _was_active := false


func _ready() -> void:
	target = get_node_or_null(target_path) as Node3D
	yaw = rotation.y
	pitch = rotation.x
	_constrain()
	if target != null:
		_focus = target.global_position + target_offset


func _exit_tree() -> void:
	_set_cutout(0.0)
	if capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# Salta de golpe al jugador (sin suavizado), p. ej. cuando aparece en otro lugar.
func snap() -> void:
	if target != null:
		_focus = target.global_position + target_offset


func add_shake(amount: float) -> void:
	shake = maxf(shake, amount)


# Aplica todos los límites a la inclinación (pitch) y al giro (yaw).
func _constrain() -> void:
	var lo_pitch := deg_to_rad(minf(min_pitch, max_pitch))
	var hi_pitch := deg_to_rad(maxf(min_pitch, max_pitch))
	if limit_height and distance > 0.01:
		# altura = distancia * sin(-pitch)  ->  pitch = -asin(altura / distancia)
		var h_lo := minf(min_height_above_target, max_height_above_target)
		var h_hi := maxf(min_height_above_target, max_height_above_target)
		var p_for_max_h := -asin(clampf(h_hi / distance, -1.0, 1.0))   # cámara lo más alta
		var p_for_min_h := -asin(clampf(h_lo / distance, -1.0, 1.0))   # cámara lo más baja
		lo_pitch = maxf(lo_pitch, p_for_max_h)
		hi_pitch = minf(hi_pitch, p_for_min_h)
		if lo_pitch > hi_pitch:   # rangos incompatibles: gana el límite de altura
			lo_pitch = p_for_max_h
			hi_pitch = p_for_min_h
	pitch = clampf(pitch, lo_pitch, hi_pitch)
	if limit_yaw:
		yaw = clampf(yaw, deg_to_rad(minf(min_yaw_degrees, max_yaw_degrees)), deg_to_rad(maxf(min_yaw_degrees, max_yaw_degrees)))


func _unhandled_input(event: InputEvent) -> void:
	if not is_current():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * mouse_sensitivity
		var dy: float = event.relative.y * mouse_sensitivity * vertical_sensitivity_scale
		pitch += dy if invert_vertical else -dy
		_constrain()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = maxf(distance - zoom_step, min_distance)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = minf(distance + zoom_step, max_distance)


func _process(delta: float) -> void:
	var active := is_current()
	if active != _was_active:
		_was_active = active
		_on_active_changed(active)
	if not active or target == null:
		return

	_constrain()   # el zoom cambia la altura, así que se revisa en cada frame
	_focus = _focus.lerp(target.global_position + target_offset, 1.0 - exp(-follow_smoothing * delta))
	rotation = Vector3(pitch, yaw, 0.0)
	var desired := _focus + global_transform.basis * Vector3(0.0, 0.0, distance)
	# el terreno (capa 3) no deja que la cámara se meta adentro de una loma
	var ray := PhysicsRayQueryParameters3D.create(_focus, desired, 4)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		desired = hp + (_focus - desired).normalized() * 0.3
	global_position = desired

	if shake > 0.001:
		h_offset = randf_range(-1.0, 1.0) * shake
		v_offset = randf_range(-1.0, 1.0) * shake
		shake = move_toward(shake, 0.0, delta * shake_decay)
	else:
		h_offset = 0.0
		v_offset = 0.0

	RenderingServer.global_shader_parameter_set("cutout_camera_pos", global_position)
	RenderingServer.global_shader_parameter_set("cutout_target_pos", target.global_position + Vector3(0.0, 0.5, 0.0))


func _on_active_changed(active: bool) -> void:
	if active:
		if target != null:
			_focus = target.global_position + target_offset
		if capture_mouse:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_set_cutout(cutout_radius)
	else:
		if capture_mouse:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_set_cutout(0.0)


func _set_cutout(radius: float) -> void:
	RenderingServer.global_shader_parameter_set("cutout_radius", radius)
