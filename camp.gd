extends Node3D
## Escena del campamento. Todo está en camp.tscn; acá solo se conectan los puntos de interacción.
## UpgradePoint: mejoras del jugador. CompanionPoint: mejoras del compañero. MapPoint: el mapa del nivel.
## RestPoint ("Pasar la noche"): vuelve al bosque.

@onready var upgrade_point = $UpgradePoint
@onready var companion_point = $CompanionPoint
@onready var map_point = $MapPoint
@onready var rest_point = $RestPoint
@onready var prompt: Label = $HUD/Prompt
@onready var panel = $HUD/UpgradePanel
@onready var companion_panel = $HUD/CompanionPanel
@onready var map_panel = $HUD/MapPanel
@onready var player = $Player
@onready var info: Label = $HUD/Info


func _ready() -> void:
	for point in [upgrade_point, companion_point, map_point, rest_point]:
		point.player_entered.connect(_on_point_entered.bind(point))
		point.player_exited.connect(_on_point_exited)
	upgrade_point.interacted.connect(_open_panel.bind(panel))
	companion_point.interacted.connect(_open_panel.bind(companion_panel))
	map_point.interacted.connect(_open_panel.bind(map_panel))
	rest_point.interacted.connect(_rest)
	panel.closed.connect(_on_panel_closed)
	companion_panel.closed.connect(_on_panel_closed)
	map_panel.closed.connect(_on_panel_closed)
	Inventory.changed.connect(func(_id, _n) -> void: _refresh_info())
	_refresh_info()


func _any_panel_open() -> bool:
	return panel.visible or companion_panel.visible or map_panel.visible


func _on_point_entered(point) -> void:
	prompt.text = point.prompt_text
	prompt.visible = not _any_panel_open()


func _on_point_exited() -> void:
	prompt.visible = false


func _open_panel(which) -> void:
	if _any_panel_open():
		return
	player.controls_enabled = false
	prompt.visible = false
	which.open()


func _on_panel_closed() -> void:
	player.controls_enabled = true
	prompt.visible = upgrade_point.player_inside or companion_point.player_inside or map_point.player_inside or rest_point.player_inside


func _rest() -> void:
	if _any_panel_open():
		return
	player.controls_enabled = false
	prompt.visible = false
	Game.go_to_forest()


func _refresh_info() -> void:
	info.text = "Campamento    Recursos: %s" % Inventory.summary()
