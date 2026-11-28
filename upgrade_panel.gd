extends Control
## Panel de mejoras. Las mejoras disponibles son la lista "upgrades" (Inspector de este nodo).
## Para agregar una: creá un UpgradeData (.tres) y sumalo a la lista.

signal closed

## Título que se muestra arriba.
@export var title := "Mejoras"
@export var row_scene: PackedScene
@export var upgrades: Array[Resource] = []

@onready var title_label: Label = $Panel/Margin/VBox/Title
@onready var rows: VBoxContainer = $Panel/Margin/VBox/Rows
@onready var resources_label: Label = $Panel/Margin/VBox/Resources
@onready var close_button: Button = $Panel/Margin/VBox/Buttons/CloseButton

var _rows: Array = []


func _ready() -> void:
	title_label.text = title
	for u in upgrades:
		var row := row_scene.instantiate()
		rows.add_child(row)
		row.setup(u)
		_rows.append(row)
	close_button.pressed.connect(close)
	Inventory.changed.connect(func(_id, _n) -> void: _refresh())
	Game.upgrade_bought.connect(func(_u) -> void: _refresh())
	visible = false


func open() -> void:
	_refresh()
	visible = true
	close_button.grab_focus()


func close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	resources_label.text = "Recursos: %s" % Inventory.summary()
	for r in _rows:
		r.refresh()
