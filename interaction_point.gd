extends Area3D
## Punto de interacción: avisa cuando el jugador entra/sale y cuando aprieta "interact" (E) estando adentro.

signal player_entered
signal player_exited
signal interacted

## Texto que se muestra cuando el jugador está dentro del punto.
@export var prompt_text := "E: Interactuar"

var player_inside := false


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_inside = true
		player_entered.emit()


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_inside = false
		player_exited.emit()


func _unhandled_input(event: InputEvent) -> void:
	if player_inside and event.is_action_pressed("interact"):
		interacted.emit()
		get_viewport().set_input_as_handled()
