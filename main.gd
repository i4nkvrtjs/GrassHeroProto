extends Node3D

const MapRecorderScript := preload("res://map_recorder.gd")
## Escena de juego. Cámaras, luz, jugador y HUD están en main.tscn; el mundo (terreno, agua,
## edificios, bosque) está en el nivel que se asigna en "level_scene" (ver level_01.tscn).
## Los controles se registran en el autoload Game.
## Tecla C: alterna entre la cámara orbital (mouse) y la isométrica original.

## Escena del nivel a cargar. Para otro nivel: duplicá level_01.tscn, editalo y asignalo acá.
@export var level_scene: PackedScene
## Segundos que hay que mantener R para terminar la run (0 = al instante).
@export var end_run_hold_time := 1.0

@onready var sun: DirectionalLight3D = $Sun
@onready var iso_camera = $Camera
@onready var orbit_camera = $OrbitCamera
@onready var player = $Player
@onready var companion = $Companion
@onready var info: Label = $HUD/Info

var fps_timer := 0.0
var _end_hold := 0.0
var _ending := false


func _ready() -> void:
	if level_scene != null:
		add_child(level_scene.instantiate())
	_place_player()
	add_child(MapRecorderScript.new())   # arma el mapa del nivel y va revelando lo que se recorre
	player.hit_landed.connect(_on_hit_landed)
	Inventory.changed.connect(_on_inventory_changed)
	Game.refill_stamina()   # cada salida al bosque empieza con la stamina llena
	_apply_camera()
	_refresh_info()


# El jugador aparece en el nodo del grupo "player_start" del nivel (a la altura del terreno).
func _place_player() -> void:
	var p := Vector3.ZERO
	var start := get_tree().get_first_node_in_group("player_start") as Node3D
	if start != null:
		p = start.global_position
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain != null:
		p.y = terrain.get_height_at(p)
	player.global_position = p + Vector3(0.0, 0.1, 0.0)
	iso_camera.snap()
	orbit_camera.snap()
	# el compañero aparece al lado del jugador
	var cp: Vector3 = player.global_position + Vector3(-1.2, 0.0, 1.2)
	if terrain != null:
		cp.y = terrain.get_height_at(cp) + 0.1
	companion.teleport_to(cp)


func _apply_camera() -> void:
	if Game.orbit_camera:
		orbit_camera.make_current()
	else:
		iso_camera.make_current()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_camera"):
		Game.orbit_camera = not Game.orbit_camera
		_apply_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F2:
			sun.shadow_enabled = not sun.shadow_enabled
		elif event.physical_keycode == KEY_ESCAPE:
			get_tree().quit()


func _on_hit_landed(_count: int) -> void:
	var cam = orbit_camera if Game.orbit_camera else iso_camera
	cam.add_shake(0.06)


func _on_inventory_changed(_item_id: StringName, _amount: int) -> void:
	_refresh_info()


func _process(delta: float) -> void:
	_update_end_run(delta)
	fps_timer += delta
	if fps_timer >= 0.5:
		fps_timer = 0.0
		_refresh_info()


func _refresh_info() -> void:
	var trees := get_tree().get_nodes_in_group("cuttable").size()
	info.text = "WASD / flechas: mover    Espacio o clic: atacar (mantener = especial)    E: interactuar    C: cámara    R: terminar run (mantener)    F2: sombras    Esc: salir\nFPS: %d    Árboles: %d\nRecursos: %s" % [Engine.get_frames_per_second(), trees, Inventory.summary()]


# R (mantenido un instante) termina la run: va al campamento con lo recolectado hasta ahora.
# Lo que quedó en el suelo se suma solo al inventario al cambiar de escena.
func _update_end_run(delta: float) -> void:
	if _ending:
		return
	var busy: bool = Dialogue.active or not bool(player.controls_enabled)
	if busy or not Input.is_action_pressed("end_run"):
		if _end_hold > 0.0:
			_end_hold = 0.0
			Dialogue.clear_hold("end_run")
		return
	_end_hold += delta
	if end_run_hold_time <= 0.0 or _end_hold >= end_run_hold_time:
		_end_run()
		return
	Dialogue.set_hold("end_run", "Mantené R: terminar la run", clampf(_end_hold / end_run_hold_time, 0.0, 1.0), true)


func _end_run() -> void:
	_ending = true
	Dialogue.clear_hold("end_run")
	player.controls_enabled = false
	Game.go_to_camp()
