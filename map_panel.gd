extends Control
## Pantalla del mapa del campamento. Muestra el nivel de la última run (ver map_recorder.gd).

signal closed

@onready var view = $Panel/Margin/VBox/Center/MapView
@onready var empty_label: Label = $Panel/Margin/VBox/Empty
@onready var close_button: Button = $Panel/Margin/VBox/CloseButton


func _ready() -> void:
	close_button.pressed.connect(close)
	visible = false


func open() -> void:
	var d = Game.maps.get(Game.current_map_key)
	var has_map: bool = d != null
	view.visible = has_map
	empty_label.visible = not has_map
	if has_map:
		view.show_map(d)
	visible = true
	close_button.grab_focus()


func close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
