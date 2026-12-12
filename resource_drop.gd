extends Node3D
## Recurso que cae al suelo al cortar un árbol o pasto. Se ve con el icono del recurso.
## Cuando el jugador se acerca a menos de su rango de recolección (Game.stats.pickup_range) el recurso
## vuela hacia él; al llegar se suma al inventario y recién ahí aparece el pop-up "+N".
## Si se cambia de escena (por ejemplo al campamento) los recursos que quedaron en el suelo se suman solos.

enum State { TOSS, IDLE, MAGNET }

const POPUP_SCENE := preload("res://resource_popup.tscn")

## Altura del salto al caer (m) y cuánto tarda (s).
@export var toss_height := 0.6
@export var toss_time := 0.45
## A qué distancia del árbol cae (mínimo y máximo, en metros).
@export var toss_distance := Vector2(0.5, 1.1)
## Tiempo (s) en el suelo antes de que se pueda recoger.
@export var pickup_delay := 0.4
## Velocidad inicial (m/s) y aceleración con la que vuela hacia el jugador.
@export var magnet_speed := 6.0
@export var magnet_accel := 20.0
## A qué distancia del jugador se considera recogido.
@export var collect_distance := 0.4

## Qué recurso es y cuánto vale. Los drops de los árboles se asignan por código; si colocás uno a mano
## en el nivel (por ejemplo el cristal, crystal_drop.tscn) se asignan acá y queda quieto en el suelo.
@export var item: Resource
@export var amount := 1
## true = al cambiar de escena se suma solo al inventario (así no se pierde lo que cayó de un árbol).
## Los colocados a mano NO se suman solos: hay que ir a buscarlos.
@export var collect_on_scene_change := true

var _pickup_id := ""

var _state := State.TOSS
var _idle_time := 0.0
var _speed := 0.0
var _time := 0.0
var _done := false
var _player: Node3D

@onready var sprite: Sprite3D = $Sprite
@onready var fallback: MeshInstance3D = $Fallback


func _ready() -> void:
	if item != null:
		_placed_by_hand()


# Colocado a mano en el nivel: queda quieto en el suelo y se puede recoger una sola vez por partida.
func _placed_by_hand() -> void:
	collect_on_scene_change = false
	_pickup_id = str(get_path())
	if Game.collected_pickups.has(_pickup_id):
		queue_free()
		return
	_apply_visual()
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain != null:
		global_position.y = terrain.get_height_at(global_position)
	_state = State.IDLE


# Lo llama quien lo crea, justo después de agregarlo a la escena.
# base_pos: el punto del suelo donde estaba el árbol.
func setup(p_item: Resource, p_amount: int, base_pos: Vector3) -> void:
	item = p_item
	amount = p_amount
	_apply_visual()

	var angle := randf() * TAU
	var dist := randf_range(toss_distance.x, toss_distance.y)
	var end := base_pos + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain != null:
		end.y = terrain.get_height_at(end)
	var start := base_pos + Vector3(0.0, 0.5, 0.0)
	global_position = start

	_state = State.TOSS
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void: global_position = start.lerp(end, t) + Vector3.UP * (toss_height * 4.0 * t * (1.0 - t)), 0.0, 1.0, toss_time)
	tw.tween_callback(_on_landed)


func _apply_visual() -> void:
	var tex = null
	if item != null:
		tex = item.get("icon")
	if tex is Texture2D:
		sprite.texture = tex
		sprite.visible = true
		fallback.visible = false
	else:
		# recurso sin icono: un cubito del color del recurso
		sprite.visible = false
		fallback.visible = true
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var c = item.get("color") if item != null else null
		mat.albedo_color = c if c is Color else Color.WHITE
		fallback.material_override = mat


func _on_landed() -> void:
	_state = State.IDLE
	_idle_time = 0.0


func _physics_process(delta: float) -> void:
	if _done:
		return
	_time += delta
	if _state == State.TOSS:
		return
	if _player == null:
		_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player == null:
			return

	var to_player := (_player.global_position + Vector3(0.0, 0.4, 0.0)) - global_position
	if _state == State.IDLE:
		sprite.position.y = 0.25 + sin(_time * 3.0) * 0.04   # flota suavemente
		_idle_time += delta
		var pickup_range: float = Game.stats.pickup_range
		if _idle_time >= pickup_delay and Vector2(to_player.x, to_player.z).length() <= pickup_range and absf(to_player.y) < 1.6 and _can_pick_up():
			_state = State.MAGNET
			_speed = magnet_speed

	if _state == State.MAGNET:
		_speed += magnet_accel * delta
		var step := _speed * delta
		if to_player.length() <= maxf(collect_distance, step):
			_collect()
		else:
			global_position += to_player.normalized() * step


func _is_consumable() -> bool:
	return item != null and bool(item.get("consumable"))


# Los consumibles de stamina esperan en el suelo mientras la stamina está llena (para no desperdiciarlos).
func _can_pick_up() -> bool:
	if _is_consumable() and Game.stamina >= float(Game.stats.max_stamina) - 0.01:
		return false
	return true


# Recogido por el jugador: suma al inventario (o recupera stamina si es consumible) y muestra el pop-up "+N".
func _collect() -> void:
	if _done:
		return
	_done = true
	var shown := amount
	if _is_consumable():
		var restore := float(item.get("stamina_restore")) * float(amount)
		Game.restore_stamina(restore)   # consumible: no va al inventario
		shown = int(round(restore))
	else:
		Inventory.add(item, amount)
		if _pickup_id != "":
			Game.collected_pickups[_pickup_id] = true
	var root := get_tree().current_scene
	if root != null and _player != null:
		var p := POPUP_SCENE.instantiate() as Node3D
		root.add_child(p)
		p.global_position = _player.global_position + Vector3(randf_range(-0.25, 0.25), 1.3, 0.0)
		p.setup(item, shown)
	queue_free()


# Al cambiar de escena: se suma directo al inventario, sin pop-up, para no perder recursos.
func collect_now() -> void:
	if _done or not collect_on_scene_change:
		return
	_done = true
	if not _is_consumable():
		Inventory.add(item, amount)   # un consumible que quedó en el suelo se pierde: la stamina se llena al volver
	queue_free()
