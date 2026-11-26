extends Node3D
## Reparte instancias de tree.tscn al empezar. Todo se ajusta desde el Inspector.
## Si preferís colocar árboles a mano, poné "count" en 0 y arrastrá tree.tscn a la escena.
##
## Los árboles solo nacen en terreno plano (max_slope_degrees), a la altura del terreno, y no dentro
## de edificios ni del agua (grupo "tree_exclusion"), pero sí pegados a ellos.
## Mientras arma el bosque avisa a Game (begin/end_loading) para que el fundido espere.

@export var tree_scene: PackedScene
@export var count := 3000
@export var half_extent := 26.0          # los árboles se reparten en un cuadrado de ±half_extent
@export var clear_radius := 2.5          # zona libre alrededor del punto de inicio del jugador
@export var min_spacing := 0.6           # distancia mínima entre troncos
@export var random_seed := 1234
@export var scale_range := Vector2(0.8, 1.25)
## Pendiente máxima (grados) donde puede nacer un árbol.
@export var max_slope_degrees := 14.0
## Margen extra sin árboles alrededor de cada edificio.
@export var building_margin := 0.2
## Árboles que se crean por frame (0 = todos de una vez).
@export var spawn_batch := 300
@export var leaf_colors: Array[Color] = [
	Color(0.30, 0.60, 0.25),
	Color(0.36, 0.66, 0.28),
	Color(0.26, 0.54, 0.30),
	Color(0.42, 0.68, 0.26),
]
## Variantes de brillo por color (se comparten entre árboles).
@export_range(1, 5) var shades_per_color := 3

var _loading_registered := false


func _ready() -> void:
	if tree_scene == null or count <= 0:
		return
	Game.begin_loading()
	_loading_registered = true
	await get_tree().process_frame
	await get_tree().process_frame   # espera a que terreno, edificios y agua existan
	await _spawn()
	_finish_loading()


func _exit_tree() -> void:
	_finish_loading()


func _finish_loading() -> void:
	if _loading_registered:
		_loading_registered = false
		Game.end_loading()


func _spawn() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var cell := maxf(min_spacing, 0.1)
	var min_sq := min_spacing * min_spacing
	var grid: Dictionary = {}
	var palette: Dictionary = {}
	var blockers := get_tree().get_nodes_in_group("tree_exclusion")
	var terrain = get_tree().get_first_node_in_group("terrain")
	var clear_center := Vector3.ZERO
	var start := get_tree().get_first_node_in_group("player_start") as Node3D
	if start != null:
		clear_center = start.global_position
	var placed := 0
	var tries := 0
	var max_tries := count * 60

	while placed < count and tries < max_tries:
		tries += 1
		var p := Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var world_p := global_transform * p
		if Vector2(world_p.x - clear_center.x, world_p.z - clear_center.z).length() < clear_radius:
			continue

		var ground_y := world_p.y
		if terrain != null:
			if terrain.get_slope_degrees_at(world_p) > max_slope_degrees:
				continue
			ground_y = terrain.get_height_at(world_p)

		var blocked := false
		for b in blockers:
			if b.blocks_tree_at(world_p, building_margin):
				blocked = true
				break
		if blocked:
			continue

		var key := Vector2i(floori(p.x / cell), floori(p.z / cell))
		if _too_close(grid, key, p, min_sq):
			continue
		if not grid.has(key):
			grid[key] = []
		grid[key].append(p)

		var t := tree_scene.instantiate() as Node3D
		t.position = to_local(Vector3(world_p.x, ground_y, world_p.z))
		add_child(t)

		var leaf_mat: Material = null
		if not leaf_colors.is_empty():
			var ci := rng.randi() % leaf_colors.size()
			var si := rng.randi() % shades_per_color
			var pkey := ci * 16 + si
			if not palette.has(pkey):
				var col := leaf_colors[ci]
				var shade := (float(si) / maxf(float(shades_per_color - 1), 1.0) - 0.5) * 0.16
				if shade > 0.0:
					col = col.lightened(shade)
				else:
					col = col.darkened(-shade)
				palette[pkey] = t.make_leaf_material(col)
			leaf_mat = palette[pkey]
		t.apply_look(rng.randf_range(scale_range.x, scale_range.y), rng.randf_range(0.0, TAU), leaf_mat)

		placed += 1
		if spawn_batch > 0 and placed % spawn_batch == 0:
			await get_tree().process_frame


func _too_close(grid: Dictionary, key: Vector2i, p: Vector3, min_sq: float) -> bool:
	for ox in range(-1, 2):
		for oz in range(-1, 2):
			var arr: Array = grid.get(key + Vector2i(ox, oz), [])
			for q in arr:
				var dx: float = q.x - p.x
				var dz: float = q.z - p.z
				if dx * dx + dz * dz < min_sq:
					return true
	return false
