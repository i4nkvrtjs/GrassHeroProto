extends Node3D
## Fuego de campamento. La forma está en campfire.tscn; acá solo el parpadeo de la luz y la llama.

@export var flicker_speed := 9.0
@export var flicker_amount := 0.25

@onready var light: OmniLight3D = $Light
@onready var flame: Node3D = $Flame

var _base_energy := 1.0
var _t := 0.0


func _ready() -> void:
	_base_energy = light.light_energy
	_t = randf() * 10.0


func _process(delta: float) -> void:
	_t += delta * flicker_speed
	var n := sin(_t) * 0.5 + sin(_t * 2.3 + 1.7) * 0.3 + sin(_t * 5.1) * 0.2
	light.light_energy = _base_energy * (1.0 + n * flicker_amount)
	flame.scale = Vector3(1.0 + n * 0.08, 1.0 + n * flicker_amount, 1.0 + n * 0.08)
