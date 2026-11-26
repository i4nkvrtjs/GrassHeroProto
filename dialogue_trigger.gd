extends "res://interaction_point.gd"
## Punto de interacción que dispara un diálogo. Asignale un DialogueData (.tres) en "dialogue".

@export var dialogue: Resource


func _ready() -> void:
	super()
	prompt_text = prompt_text if prompt_text != "E: Interactuar" else "E: Examinar"
	player_entered.connect(func() -> void: Dialogue.set_prompt(prompt_text))
	player_exited.connect(func() -> void: Dialogue.set_prompt(""))
	interacted.connect(_on_interacted)
	Dialogue.finished.connect(_on_dialogue_finished)


func _on_interacted() -> void:
	Dialogue.set_prompt("")
	Dialogue.start(dialogue)


func _on_dialogue_finished() -> void:
	if player_inside:
		Dialogue.set_prompt(prompt_text)
