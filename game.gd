extends Node
## Autoload "Game": estadísticas actuales, stamina, mejoras compradas y cambio de escena con fundido.
## Acceso rápido desde cualquier script:  Game.stats.attack_reach   /   Game.stamina

signal stamina_changed(current: float, maximum: float)
signal stats_changed
signal upgrade_bought(upgrade: Resource)

@export_file("*.tscn") var forest_scene := "res://main.tscn"
@export_file("*.tscn") var camp_scene := "res://camp.tscn"
@export var fade_time := 0.6
## Estadísticas iniciales (player_stats.tres). Se trabaja sobre una copia en memoria.
@export var base_stats: Resource
## Estadísticas iniciales del compañero (companion_stats.tres).
@export var base_companion_stats: Resource

var stats: Resource
var companion_stats: Resource
var stamina := 0.0
var orbit_camera := true      # true = cámara orbital con mouse, false = cámara isométrica (tecla C)
var levels: Dictionary = {}   # id de mejora -> nivel comprado
var maps: Dictionary = {}              # mapa de cada nivel explorado: clave de layout -> datos (ver map_recorder.gd)
var current_map_key := ""
var solved_puzzles: Dictionary = {}    # puzzles ya resueltos (cada uno paga su recompensa una sola vez por partida)
var cleared_puzzles: Dictionary = {}   # puzzles cuyo pasto ya se limpió: en las próximas runs arrancan activados (fase 2)
var collected_pickups: Dictionary = {}   # recursos colocados a mano en el nivel que ya se recogieron
var _changing := false
var _loading := 0   # cuántos sistemas siguen armando la escena (ver begin_loading)

@onready var fade_rect: ColorRect = $Fade/Rect


func _ready() -> void:
	_setup_input()
	if base_stats == null:
		base_stats = load("res://player_stats.tres")
	stats = base_stats.duplicate()
	if base_companion_stats == null:
		base_companion_stats = load("res://companion_stats.tres")
	companion_stats = base_companion_stats.duplicate()
	# arranca en negro: el primer fundido destapa la escena ya armada
	fade_rect.color.a = 1.0
	_fade_in_when_ready()


# ---------------------------------------------------------------- stamina
func refill_stamina() -> void:
	var maximum: float = stats.max_stamina
	stamina = maximum
	stamina_changed.emit(stamina, maximum)


func can_attack() -> bool:
	var cost: float = stats.attack_cost
	return stamina >= cost - 0.001


# Recupera stamina (consumibles). No pasa del máximo.
func restore_stamina(amount: float) -> void:
	var maximum: float = stats.max_stamina
	stamina = minf(stamina + amount, maximum)
	stamina_changed.emit(stamina, maximum)


func has_stamina(amount: float) -> bool:
	return stamina >= amount - 0.001


# Gasta stamina (por defecto, lo que cuesta un ataque normal). Devuelve false si no alcanza.
func spend_stamina(amount: float = -1.0) -> bool:
	var cost: float = amount if amount >= 0.0 else float(stats.attack_cost)
	if not has_stamina(cost):
		return false
	var maximum: float = stats.max_stamina
	stamina = maxf(stamina - cost, 0.0)
	stamina_changed.emit(stamina, maximum)
	return true


# ---------------------------------------------------------------- mejoras
# Las estadísticas que modifica una mejora (jugador o compañero).
func stats_for(upgrade: Resource) -> Resource:
	if str(upgrade.target) == "companion":
		return companion_stats
	return stats


func get_level(upgrade: Resource) -> int:
	return int(levels.get(upgrade.id, 0))


func is_maxed(upgrade: Resource) -> bool:
	var max_level: int = upgrade.max_level
	return max_level > 0 and get_level(upgrade) >= max_level


func get_cost(upgrade: Resource) -> int:
	var base: float = upgrade.base_cost
	var growth: float = upgrade.cost_growth
	return int(ceil(base * pow(growth, get_level(upgrade))))


func can_afford(upgrade: Resource) -> bool:
	var item_id: StringName = upgrade.cost_item.id
	return Inventory.get_amount(item_id) >= get_cost(upgrade)


func buy_upgrade(upgrade: Resource) -> bool:
	if is_maxed(upgrade) or not can_afford(upgrade):
		return false
	var item_id: StringName = upgrade.cost_item.id
	if not Inventory.spend(item_id, get_cost(upgrade)):
		return false
	levels[upgrade.id] = get_level(upgrade) + 1
	var stat: StringName = upgrade.stat
	var amount: float = upgrade.amount_per_level
	var target_stats := stats_for(upgrade)
	var current: float = target_stats.get(stat)
	target_stats.set(stat, current + amount)
	var maximum: float = stats.max_stamina
	stats_changed.emit()
	stamina_changed.emit(stamina, maximum)
	upgrade_bought.emit(upgrade)
	return true


# ---------------------------------------------------------------- escenas
func go_to_camp() -> void:
	change_scene(camp_scene)


func go_to_forest() -> void:
	change_scene(forest_scene)


func change_scene(path: String) -> void:
	if _changing:
		return
	_changing = true
	get_tree().call_group("resource_drop", "collect_now")   # no perder los recursos que quedaron en el suelo
	get_tree().call_group("map_recorder", "snapshot_pois")   # el mapa guarda cómo quedó el nivel
	var out := create_tween()
	out.tween_property(fade_rect, "color:a", 1.0, fade_time)
	await out.finished
	_loading = 0
	get_tree().change_scene_to_file(path)
	await _fade_in_when_ready()
	_changing = false


# Una escena que tarda en armarse (árboles, terreno) llama begin_loading() al empezar y
# end_loading() al terminar; el fundido de negro a imagen espera a que todos terminen.
func begin_loading() -> void:
	_loading += 1


func end_loading() -> void:
	_loading = maxi(_loading - 1, 0)


func _fade_in_when_ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	while _loading > 0:
		await get_tree().process_frame
	var back := create_tween()
	back.tween_property(fade_rect, "color:a", 0.0, fade_time)
	await back.finished


# ---------------------------------------------------------------- controles
func _setup_input() -> void:
	_add_action("move_left", [KEY_A, KEY_LEFT], [], [[JOY_AXIS_LEFT_X, -1.0]])
	_add_action("move_right", [KEY_D, KEY_RIGHT], [], [[JOY_AXIS_LEFT_X, 1.0]])
	_add_action("move_up", [KEY_W, KEY_UP], [], [[JOY_AXIS_LEFT_Y, -1.0]])
	_add_action("move_down", [KEY_S, KEY_DOWN], [], [[JOY_AXIS_LEFT_Y, 1.0]])
	_add_action("attack", [KEY_SPACE, KEY_J], [JOY_BUTTON_X, JOY_BUTTON_A], [])
	_add_action("interact", [KEY_E], [JOY_BUTTON_Y], [])
	_add_action("toggle_camera", [KEY_C], [], [])
	_add_action("end_run", [KEY_R], [JOY_BUTTON_BACK], [])
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	InputMap.action_add_event("attack", m)


func _add_action(action: String, keys: Array, buttons: Array, axes: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.3)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)
	for b in buttons:
		var e2 := InputEventJoypadButton.new()
		e2.button_index = b
		InputMap.action_add_event(action, e2)
	for a in axes:
		var e3 := InputEventJoypadMotion.new()
		e3.axis = a[0]
		e3.axis_value = a[1]
		InputMap.action_add_event(action, e3)
