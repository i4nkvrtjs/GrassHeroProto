extends Camera3D
## Cámara orbital: el mouse gira alrededor del jugador, la rueda hace zoom.
## Se alterna con la cámara isométrica con la tecla C (ver main.gd).
## Mientras está activa, activa la transparencia circular (cutout.gdshader) en lo que se interponga.

@export var target_path: NodePath = ^"../Player"
@export var target_offset := Vector3(0.0, 0.6, 0.0)
@export var distance := 9.0
@export var min_distance := 3.0
@export var max_distance := 18.0
@export var zoom_step := 1.0
@export var mouse_sensitivity := 0.003
## Límites de inclinación en grados (negativo = mirando hacia abajo).
@export_range(-89.0, 0.0) var min_pitch := -80.0
@export_range(-89.0, 89.0) var max_pitch := -8.0
## Suavizado del seguimiento (la rotación con el mouse es directa).
@export var follow_smoothing := 12.0
## Captura el mouse mientras esta cámara está activa.
@export var capture_mouse := true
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
	pitch = clampf(rotation.x, deg_to_rad(min_pitch), deg_to_rad(max_pitch))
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


func _unhandled_input(event: InputEvent) -> void:
	if not is_current():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * mouse_sensitivity
		pitch = clampf(pitch - event.relative.y * mouse_sensitivity, deg_to_rad(min_pitch), deg_to_rad(max_pitch))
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
