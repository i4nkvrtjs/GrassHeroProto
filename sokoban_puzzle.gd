@tool
extends Node3D
## Puzzle estilo sokoban con cajas que se deslizan. Contenedor de las cajas (sokoban_box.tscn) y las metas
## (sokoban_target.tscn): arrastralas como hijos de este nodo, en cualquier parte del tablero.
##
## REGLAS
##  - El jugador empuja una caja con el ataque normal. La caja se desliza en línea recta, pegada al piso,
##    hasta chocar con un obstáculo (pasto, árbol, roca, edificio, agua, otra caja).
##  - Cuando todas las metas tienen una caja quieta encima, el puzzle queda resuelto y suelta la recompensa.
##
## DISEÑO
##  - Cada celda mide "cell_size". Las cajas y las metas van en los centros de celda (múltiplos de cell_size
##    desde este nodo). Girando el nodo se giran los ejes del puzzle.
##  - El tablero (board_cells) queda sin pasto ni árboles, y el terreno se aplana. Poné los obstáculos a mano:
##    rocas (rock.tscn) para paredes fijas; pasto o árboles (arrastrando sus escenas) para paredes que el
##    jugador puede cortar. El pasto que crece alrededor del tablero lo esconde hasta que se lo corta.
##  - Ojo: si cortás el pasto del borde se abre un hueco por donde puede escaparse una caja. Para un borde
##    permanente, cerralo con rocas.
##  - En el editor se ve una placa celeste con el tamaño del tablero.

signal solved

const DROP_SCENE := preload("res://resource_drop.tscn")

## Identifica al puzzle para recordar que ya dio su recompensa. Vacío = se usa la ruta del nodo.
@export var puzzle_id := ""
@export var cell_size := 1.2:
	set(value):
		cell_size = value
		_update_preview()
## Tamaño del tablero en celdas (x, z).
@export var board_cells := Vector2i(7, 5):
	set(value):
		board_cells = value
		_update_preview()
@export_group("Recompensa")
@export var reward_item: Resource
@export var reward_amount := 1
## true = la recompensa se entrega una sola vez por partida (el puzzle se reinicia en cada run, pero ya no paga).
@export var reward_once := true
## Dónde cae la recompensa, respecto de este nodo.
@export var reward_offset := Vector3(0.0, 0.0, 0.0)
@export_group("Terreno")
@export var flatten_terrain := true

var is_solved := false
## Zona que aplana el terreno (la lee terrain.gd): el tablero más un margen.
var flatten_size: Vector2:
	get:
		return Vector2(board_cells) * cell_size + Vector2(2.0, 2.0)

var _boxes: Array[Node] = []
var _targets: Array[Node] = []
var _preview: MeshInstance3D


func _ready() -> void:
	if Engine.is_editor_hint():
		_update_preview()
		return
	add_to_group("tree_exclusion")
	for b in get_tree().get_nodes_in_group("sokoban_box"):
		if is_ancestor_of(b):
			_boxes.append(b)
			b.started.connect(_on_box_started)
			b.stopped.connect(on_box_stopped)
	for t in get_tree().get_nodes_in_group("sokoban_target"):
		if is_ancestor_of(t):
			_targets.append(t)
	_evaluate.call_deferred()


# Desfase de la grilla (en celdas): con cantidad par de celdas, los centros quedan a media celda del origen.
func grid_offset() -> Vector2:
	return Vector2(0.5 if board_cells.x % 2 == 0 else 0.0, 0.5 if board_cells.y % 2 == 0 else 0.0)


# Los árboles consultan esto al crearse (ver forest_spawner.gd): el tablero queda libre.
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	var half := Vector2(board_cells) * cell_size * 0.5 + Vector2(margin, margin)
	return absf(l.x) < half.x and absf(l.z) < half.y


func _on_box_started(_box) -> void:
	_evaluate()


# Lo llaman las cajas al frenar (y las cajas lo usan para encontrar a su puzzle).
func on_box_stopped(_box) -> void:
	_evaluate()


func _evaluate() -> void:
	if _targets.is_empty():
		return
	var all_ok := true
	for t in _targets:
		var ok := false
		for b in _boxes:
			if not is_instance_valid(b) or not b.is_resting():
				continue
			var flat := Vector2(b.global_position.x - t.global_position.x, b.global_position.z - t.global_position.z)
			if flat.length() <= float(t.radius):
				ok = true
				break
		t.set_lit(ok)
		all_ok = all_ok and ok
	if all_ok and not is_solved:
		_solve()


func _solve() -> void:
	is_solved = true
	solved.emit()
	var id := puzzle_id if puzzle_id != "" else str(get_path())
	var pays := reward_item != null and (not reward_once or not Game.solved_puzzles.has(id))
	Game.solved_puzzles[id] = true
	_announce("¡Puzzle resuelto!")
	if pays:
		_spawn_reward()


# La recompensa cae al suelo como cualquier otro recurso y se recoge acercándose.
func _spawn_reward() -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var d := DROP_SCENE.instantiate() as Node3D
	root.add_child(d)
	d.setup(reward_item, reward_amount, global_position + global_transform.basis * reward_offset)


# Cartel flotante que sube y se desvanece.
func _announce(text: String) -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 64
	l.pixel_size = 0.006
	l.outline_size = 14
	l.modulate = Color(0.65, 1.0, 0.65)
	root.add_child(l)
	l.global_position = global_position + Vector3(0.0, 2.2, 0.0)
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "global_position:y", l.global_position.y + 1.2, 2.0)
	tw.tween_property(l, "modulate:a", 0.0, 1.0).set_delay(1.2)
	tw.chain().tween_callback(l.queue_free)


# Placa celeste que muestra el tablero en el editor (no se guarda en la escena).
func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
	if _preview != null:
		_preview.queue_free()
	var box := BoxMesh.new()
	box.size = Vector3(board_cells.x * cell_size, 0.05, board_cells.y * cell_size)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.4, 0.8, 1.0, 0.25)
	box.material = mat
	_preview = MeshInstance3D.new()
	_preview.mesh = box
	_preview.position.y = 0.03
	add_child(_preview)
