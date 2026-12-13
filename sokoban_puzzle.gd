@tool
extends Node3D
## Puzzle estilo sokoban con cajas que se deslizan. Contenedor de las cajas (sokoban_box.tscn) y las metas
## (sokoban_target.tscn): arrastralas como hijos de este nodo, en cualquier parte del tablero.
##
## FASES
##  1. El tablero está lleno de pasto y las cajas no están. Hay que cortar TODO el pasto del tablero. Si la run
##     termina antes, en la siguiente el pasto vuelve a estar completo.
##  2. Al cortar el último, el puzzle se activa: aparecen las cajas. Desde entonces el pasto no vuelve a crecer
##     en esa partida, se resuelva o no. Dentro del tablero la espada siempre tiene alcance "puzzle_reach".
##
## REGLAS
##  - El jugador empuja una caja con el ataque normal. La caja se desliza en línea recta, pegada al piso,
##    hasta chocar con un obstáculo (pasto, árbol, roca, edificio, agua, otra caja).
##  - El ataque cargado rompe las cajas: reaparecen en su posición inicial.
##  - Cuando todas las metas tienen una caja quieta encima, el puzzle queda resuelto y suelta la recompensa.
##
## DISEÑO
##  - Cada celda mide "cell_size". Las cajas y las metas van en los centros de celda (múltiplos de cell_size
##    desde este nodo). Girando el nodo se giran los ejes del puzzle.
##  - En el tablero (board_cells) no nacen árboles del bosque, y el terreno se aplana. El pasto de la fase 1 se
##    planta solo al jugar, salvo donde haya rocas u otros objetos. Lo cortable puesto a mano queda como pared. Poné los obstáculos a mano:
##    rocas (rock.tscn) para paredes fijas; pasto o árboles (arrastrando sus escenas) para paredes que el
##    jugador puede cortar. El pasto que crece alrededor del tablero lo esconde hasta que se lo corta.
##  - Ojo: si cortás el pasto del borde se abre un hueco por donde puede escaparse una caja. Para un borde
##    permanente, cerralo con rocas.
##  - En el editor se ve la grilla del tablero: cada cuadrado es una celda y cada punto, su centro (ahí van las
##    cajas, las metas y las rocas). Se ve a través del terreno y de las piezas. No aparece en el juego.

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
@export_group("Fases")
## Pasto que llena el tablero en la fase 1. Vacío = sin fase 1: el puzzle arranca activado.
@export var grass_scene: PackedScene = preload("res://grass.tscn")
## Plantas por lado de cada celda (2 = 4 plantas por celda).
@export_range(1, 4) var grass_per_side := 2
@export var grass_scale := Vector2(2.0, 3.0)
## Alcance (Attack Reach) de la espada dentro del tablero en la fase 2, sin importar las mejoras. 0 = no lo cambia.
@export var puzzle_reach := 1.0
@export_group("Recompensa")
@export var reward_item: Resource
@export var reward_amount := 1
## true = la recompensa se entrega una sola vez por partida (el puzzle se reinicia en cada run, pero ya no paga).
@export var reward_once := true
## Dónde cae la recompensa, respecto de este nodo.
@export var reward_offset := Vector3(0.0, 0.0, 0.0)
@export_group("Terreno")
@export var flatten_terrain := true
@export_group("Reinicio")
## Segundos que hay que mantener E dentro del tablero para reiniciar el puzzle. 0 = desactivado.
@export var reset_hold_time := 3.0
## Margen alrededor del tablero (m) que cuenta como "estar dentro".
@export var reset_margin := 0.8
@export_group("Vista en el editor")
@export var show_grid := true:
	set(value):
		show_grid = value
		_update_preview()
@export var grid_color := Color(0.0, 0.25, 0.9):
	set(value):
		grid_color = value
		_update_preview()

var is_solved := false
## true = fase 2 (pasto limpio, cajas en juego).
var is_active := false
## Zona que aplana el terreno (la lee terrain.gd): el tablero más un margen.
var flatten_size: Vector2:
	get:
		return Vector2(board_cells) * cell_size + Vector2(2.0, 2.0)

var _boxes: Array[Node] = []
var _targets: Array[Node] = []
var _preview: MeshInstance3D
var _grass: Array[Node] = []   # pasto de la fase 1 que falta cortar
var _planted := false
var _loading_registered := false
var _walls: Array = []     # obstáculos cortables puestos a mano dentro del tablero (para restaurarlos)
var _player: Node3D
var _hold := 0.0
var _showing := false
var _wait_release := false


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
	is_active = grass_scene == null or Game.cleared_puzzles.has(_id())
	if not is_active:
		for b in _boxes:
			b.deactivate()
		_plant_grass()
	_evaluate.call_deferred()
	_record_walls.call_deferred()


func _exit_tree() -> void:
	for r in _walls:
		var t = r["template"]
		if is_instance_valid(t):
			t.free()
	_clear_hint()
	_finish_loading()


func _id() -> String:
	return puzzle_id if puzzle_id != "" else str(get_path())


func _finish_loading() -> void:
	if _loading_registered:
		_loading_registered = false
		Game.end_loading()


# ---------------------------------------------------------------- fase 1: pasto
# Llena el tablero de pasto, con la pantalla todavía en negro.
func _plant_grass() -> void:
	Game.begin_loading()
	_loading_registered = true
	await get_tree().process_frame
	await get_tree().process_frame
	while _forests_busy():   # después de los bosques, para no alterar su distribución
		await get_tree().process_frame

	var blockers: Array[Node] = []
	for n in get_tree().get_nodes_in_group("tree_exclusion"):
		if n != self and not n.is_in_group("sokoban_box"):
			blockers.append(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_id())
	var spacing := cell_size / float(grass_per_side)
	var half := Vector2(board_cells) * cell_size * 0.5
	var materials: Array = []
	for i in board_cells.x * grass_per_side:
		for j in board_cells.y * grass_per_side:
			var l := Vector3(-half.x + (float(i) + 0.5) * spacing, 0.0, -half.y + (float(j) + 0.5) * spacing)
			l += Vector3(rng.randf_range(-0.15, 0.15), 0.0, rng.randf_range(-0.15, 0.15)) * spacing
			if _occupied(to_global(l), blockers):
				continue
			var g := grass_scene.instantiate() as Node3D
			g.position = l
			add_child(g)   # baja solo hasta el terreno (snap_to_terrain)
			_grass.append(g)
			if g.has_method("apply_look"):
				if materials.is_empty():
					var tints = g.get("tint_colors")
					if tints is Array:
						for c in tints:
							materials.append(g.make_leaf_material(c))
					if materials.is_empty():
						materials.append(null)
				g.apply_look(rng.randf_range(grass_scale.x, grass_scale.y), rng.randf_range(0.0, TAU), materials[rng.randi() % materials.size()])
	_planted = true
	_finish_loading()


func _forests_busy() -> bool:
	for f in get_tree().get_nodes_in_group("forest"):
		if f.get("_loading_registered"):
			return true
	return false


# ¿Hay una roca, un edificio o algo cortable puesto a mano en ese punto?
func _occupied(p: Vector3, blockers: Array[Node]) -> bool:
	for b in blockers:
		if b.blocks_tree_at(p, 0.0):
			return true
	for r in _walls:
		var w = r["node"]
		if is_instance_valid(w) and Vector2(w.global_position.x - p.x, w.global_position.z - p.z).length() < 0.5:
			return true
	return false


# Cuánto pasto queda. Al llegar a cero se activa el puzzle.
func _update_phase_1() -> void:
	if not _planted:
		return
	_grass = _grass.filter(func(g) -> bool: return is_instance_valid(g) and not bool(g.get("is_cut")))
	if _grass.is_empty():
		_activate()


# ---------------------------------------------------------------- fase 2: puzzle activo
func _activate() -> void:
	is_active = true
	Game.cleared_puzzles[_id()] = true   # el pasto no vuelve a crecer en las próximas runs
	_clear_hint()
	_announce("¡Puzzle activado!")
	for b in _boxes:
		b.respawn(0.4)


# Guarda qué obstáculos cortables puestos a mano hay adentro, para reponerlos al reiniciar.
func _record_walls() -> void:
	# el pasto del bosque no nace dentro del tablero: solo hay lo que se puso a mano
	for n in get_tree().get_nodes_in_group("cuttable"):
		var node := n as Node3D
		if node == null or not blocks_tree_at(node.global_position, 0.1):
			continue
		_walls.append({"node": node, "template": node.duplicate(), "parent": node.get_parent(), "xform": node.transform})


func _player_inside() -> bool:
	var l := global_transform.affine_inverse() * _player.global_position
	var half := Vector2(board_cells) * cell_size * 0.5 + Vector2(reset_margin, reset_margin)
	return absf(l.x) < half.x and absf(l.z) < half.y


func _clear_hint() -> void:
	if _showing:
		_showing = false
		Dialogue.clear_hold(str(get_instance_id()))


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not is_active:
		_update_phase_1()
	if _player == null:
		_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player == null:
			return
	var inside := _player_inside()
	if is_active and puzzle_reach > 0.0:
		if inside:
			_player.force_reach(self, puzzle_reach)
		else:
			_player.release_reach(self)
	if not is_active:
		if inside and _planted and not Dialogue.active:
			Dialogue.set_hold(str(get_instance_id()), "Cortá todo el pasto para activar el puzzle (quedan %d)" % _grass.size(), 0.0, false)
			_showing = true
		else:
			_clear_hint()
		return
	if reset_hold_time > 0.0:
		_update_reset(delta, inside)


# Dentro del tablero: mantener E el tiempo indicado reinicia el puzzle.
func _update_reset(delta: float, inside: bool) -> void:
	if not inside or Dialogue.active or not bool(_player.get("controls_enabled")):
		_hold = 0.0
		_wait_release = false
		_clear_hint()
		return

	var key := str(get_instance_id())
	if not Input.is_action_pressed("interact"):
		_hold = 0.0
		_wait_release = false
		Dialogue.set_hold(key, "Mantené E: reiniciar puzzle", 0.0, false)
		_showing = true
		return
	if _wait_release:
		return
	_hold += delta
	Dialogue.set_hold(key, "Reiniciando puzzle...", clampf(_hold / reset_hold_time, 0.0, 1.0), true)
	_showing = true
	if _hold >= reset_hold_time:
		_hold = 0.0
		_wait_release = true
		reset()


# Deja el puzzle como al empezar: cajas en su lugar y obstáculos cortables repuestos.
# La recompensa no se reinicia (si ya la dio, no vuelve a darla).
func reset() -> void:
	for b in _boxes:
		if is_instance_valid(b):
			b.respawn()
	for r in _walls:
		var cur = r["node"]
		var damaged := false
		if not is_instance_valid(cur) or bool(cur.get("is_cut")):
			damaged = true
		else:
			var hp = cur.get("health")
			var mx = cur.get("max_health")
			damaged = hp != null and mx != null and float(hp) < float(mx) - 0.001
		if not damaged:
			continue
		if is_instance_valid(cur) and not bool(cur.get("is_cut")):
			cur.remove_from_group("cuttable")
			var shape = cur.get_node_or_null("CollisionShape3D")
			if shape != null:
				shape.set_deferred("disabled", true)
			cur.queue_free()
		var parent := r["parent"] as Node
		if not is_instance_valid(parent):
			parent = self
		var copy := (r["template"] as Node).duplicate() as Node3D
		parent.add_child(copy)
		copy.transform = r["xform"]
		r["node"] = copy
	is_solved = false
	_evaluate()
	_announce("Puzzle reiniciado")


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
	if _targets.is_empty() or not is_active:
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
	var id := _id()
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


# ---------------------------------------------------------------- editor
# Grilla del tablero: fondo, líneas entre celdas, borde y centros. No se guarda en la escena.
func _update_preview() -> void:
	if not Engine.is_editor_hint() or not is_node_ready():
		return
	if _preview != null:
		_preview.queue_free()
		_preview = null
	if not show_grid or board_cells.x < 1 or board_cells.y < 1 or cell_size <= 0.0:
		return

	var half := Vector2(board_cells) * cell_size * 0.5
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true   # se ve aunque el terreno o una pieza la tapen

	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	_add_quad(im, Vector2.ZERO, half, Color(0.4, 0.8, 1.0, 0.2))
	for i in board_cells.x + 1:
		var w := 0.05 if i == 0 or i == board_cells.x else 0.02
		_add_quad(im, Vector2(-half.x + float(i) * cell_size, 0.0), Vector2(w, half.y + w), Color(grid_color, 0.9))
	for j in board_cells.y + 1:
		var w := 0.05 if j == 0 or j == board_cells.y else 0.02
		_add_quad(im, Vector2(0.0, -half.y + float(j) * cell_size), Vector2(half.x + w, w), Color(grid_color, 0.9))
	for i in board_cells.x:
		for j in board_cells.y:
			_add_quad(im, Vector2(-half.x, -half.y) + Vector2(i + 0.5, j + 0.5) * cell_size, Vector2(0.06, 0.06), Color(grid_color, 0.9))
	im.surface_end()

	_preview = MeshInstance3D.new()
	_preview.mesh = im
	_preview.position.y = 0.03
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_preview, false, Node.INTERNAL_MODE_BACK)


func _add_quad(im: ImmediateMesh, center: Vector2, half: Vector2, color: Color) -> void:
	for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		im.surface_set_color(color)
		im.surface_add_vertex(Vector3(center.x + c.x * half.x, 0.0, center.y + c.y * half.y))
