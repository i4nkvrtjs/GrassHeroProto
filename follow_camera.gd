extends Camera3D
## Cámara diagonal que sigue al objetivo con suavizado. El ángulo y el FOV se editan en el nodo Camera.

@export var target_path: NodePath = ^"../Player"
@export var distance := 15.0
@export var smoothing := 9.0
@export var shake_decay := 0.5

var target: Node3D
var shake := 0.0


func _ready() -> void:
	target = get_node_or_null(target_path) as Node3D
	if target != null:
		global_position = target.global_position + _offset()


func _offset() -> Vector3:
	return global_transform.basis * Vector3(0.0, 0.0, distance)


# Salta de golpe a la posición final (sin suavizado), p. ej. cuando el jugador aparece en otro lugar.
func snap() -> void:
	if target != null:
		global_position = target.global_position + _offset()


func add_shake(amount: float) -> void:
	shake = maxf(shake, amount)


func _process(delta: float) -> void:
	if target != null:
		var goal := target.global_position + _offset()
		global_position = global_position.lerp(goal, 1.0 - exp(-smoothing * delta))

	if shake > 0.001:
		h_offset = randf_range(-1.0, 1.0) * shake
		v_offset = randf_range(-1.0, 1.0) * shake
		shake = move_toward(shake, 0.0, delta * shake_decay)
	else:
		h_offset = 0.0
		v_offset = 0.0
