extends CanvasLayer
## Autoload "Dialogue": aviso de interacción ("E: ...") y caja de diálogo con texto que va apareciendo.
## Uso:  Dialogue.set_prompt("E: Examinar")   /   Dialogue.start(un_DialogueData)

signal started
signal finished

@export var chars_per_second := 45.0

var active := false

var _pages: Array = []
var _index := 0
var _tween: Tween

@onready var prompt: Label = $Prompt
@onready var box: Control = $Box
@onready var speaker_label: Label = $Box/Margin/VBox/Speaker
@onready var text_label: Label = $Box/Margin/VBox/Text
@onready var hold: Control = $Hold
@onready var hold_text: Label = $Hold/Text
@onready var hold_bar: ProgressBar = $Hold/Bar

var _hold_owner := ""


func set_prompt(text: String) -> void:
	prompt.text = text
	prompt.visible = text != "" and not active


# Barra de "mantené un botón" (reiniciar puzzle, terminar la run). owner_key distingue quién la muestra,
# así uno no borra el cartel del otro. progress va de 0 a 1.
func set_hold(owner_key: String, text: String, progress: float, show_bar := true) -> void:
	_hold_owner = owner_key
	hold.visible = not active
	hold_text.text = text
	hold_bar.value = progress
	hold_bar.visible = show_bar


func clear_hold(owner_key: String) -> void:
	if _hold_owner == owner_key:
		_hold_owner = ""
		hold.visible = false


func start(data: Resource) -> void:
	if active or data == null:
		return
	_pages = data.get_pages()
	if _pages.is_empty():
		return
	active = true
	_index = 0
	prompt.visible = false
	hold.visible = false
	box.visible = true
	_set_player_controls(false)
	started.emit()
	_show_page()


func _show_page() -> void:
	var page: Dictionary = _pages[_index]
	var who: String = page["speaker"]
	var line: String = page["text"]
	speaker_label.text = who
	speaker_label.visible = who != ""
	text_label.text = line
	text_label.visible_ratio = 0.0
	if _tween != null:
		_tween.kill()
	var duration := maxf(float(line.length()) / chars_per_second, 0.05)
	_tween = create_tween()
	_tween.tween_property(text_label, "visible_ratio", 1.0, duration)


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		if text_label.visible_ratio < 1.0:
			if _tween != null:
				_tween.kill()
			text_label.visible_ratio = 1.0
		else:
			_index += 1
			if _index >= _pages.size():
				_finish()
			else:
				_show_page()


func _finish() -> void:
	active = false
	box.visible = false
	_set_player_controls(true)
	finished.emit()


func _set_player_controls(enabled: bool) -> void:
	for p in get_tree().get_nodes_in_group("player"):
		p.controls_enabled = enabled
