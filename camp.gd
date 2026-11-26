extends Node3D
## Escena del campamento. Todo está en camp.tscn; acá solo se conectan los puntos de interacción.
## UpgradePoint abre el panel de mejoras; RestPoint ("Pasar la noche") vuelve al bosque.

@onready var upgrade_point = $UpgradePoint
@onready var rest_point = $RestPoint
@onready var prompt: Label = $HUD/Prompt
@onready var panel = $HUD/UpgradePanel
@onready var player = $Player
@onready var info: Label = $HUD/Info


func _ready() -> void:
	for point in [upgrade_point, rest_point]:
		point.player_entered.connect(_on_point_entered.bind(point))
		point.player_exited.connect(_on_point_exited)
	upgrade_point.interacted.connect(_open_panel)
	rest_point.interacted.connect(_rest)
	panel.closed.connect(_on_panel_closed)
	Inventory.changed.connect(func(_id, _n) -> void: _refresh_info())
	_refresh_info()


func _on_point_entered(point) -> void:
	prompt.text = point.prompt_text
	prompt.visible = not panel.visible


func _on_point_exited() -> void:
	prompt.visible = false


func _open_panel() -> void:
	if panel.visible:
		return
	player.controls_enabled = false
	prompt.visible = false
	panel.open()


func _on_panel_closed() -> void:
	player.controls_enabled = true
	prompt.visible = upgrade_point.player_inside


func _rest() -> void:
	if panel.visible:
		return
	player.controls_enabled = false
	prompt.visible = false
	Game.go_to_forest()


func _refresh_info() -> void:
	info.text = "Campamento    Recursos: %s" % Inventory.summary()
