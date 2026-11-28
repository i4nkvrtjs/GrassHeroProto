extends Node3D
## Reparte árboles al empezar. Todo se ajusta desde el Inspector.
##
## TIPOS DE ÁRBOL
##  - tree_scene + count: el árbol "base" (el más común).
##  - extra_trees: lista de TreeRule (tipo, cantidad, separación...). Se reparten primero, así los
##    árboles grandes encuentran lugar antes de que el bosque se llene.
##  - A mano: arrastrá cualquier escena de árbol al nivel. Se ajusta al terreno solo y el spawner
##    no pone árboles encima.
##
## Solo nacen en terreno plano (max_slope_degrees), a la altura del terreno, y no dentro de edificios
## ni del agua (grupo "tree_exclusion"), pero sí pegados a ellos.
## Mientras arma el bosque avisa a Game (begin/end_loading) para que el fundido espere.

@export var tree_scene: PackedScene
@export var count := 3000
@export var half_extent := 26.0          # los árboles se reparten en un cuadrado de ±half_extent
@export var clear_radius := 2.5          # zona libre alrededor del punto de inicio del jugador
@export var min_spacing := 0.6           # distancia mínima entre troncos
@export var random_seed := 1234
@export var scale_range := Vector2(0.8, 1.25)
## Otros tipos de árbol (cada uno es un TreeRule .tres).
@export var extra_trees: Array[Resource] = []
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
	if tree_scene == null and extra_trees.is_empty():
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
	# trabajos: primero los tipos extra (suelen ser grandes y pocos), al final el árbol base
	var jobs: Array[Dictionary] = []
	for r in extra_trees:
		if r == null or r.scene == null or int(r.count) <= 0:
			continue
		var spacing: float = r.spacing if float(r.spacing) > 0.0 else min_spacing
		var slope: float = r.max_slope if float(r.max_slope) >= 0.0 else max_slope_degrees
		jobs.append({"scene": r.scene, "count": int(r.count), "spacing": spacing, "scale": r.scale_range, "slope": slope})
	if tree_scene != null and count > 0:
		jobs.append({"scene": tree_scene, "count": count, "spacing": min_spacing, "scale": scale_range, "slope": max_slope_degrees})
	if jobs.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var cell := min_spacing
	for j in jobs:
		cell = maxf(cell, float(j["spacing"]))
	cell = maxf(cell, 0.1)

	var grid: Dictionary = {}
	var palette: Dictionary = {}
	var blockers := get_tree().get_nodes_in_group("tree_exclusion")
	var terrain = get_tree().get_first_node_in_group("terrain")
	var clear_center := Vector3.ZERO
	var start := get_tree().get_first_node_in_group("player_start") as Node3D
	if start != null:
		clear_center = start.global_position

	# los árboles puestos a mano en el nivel cuentan como ocupados
	for node in get_tree().get_nodes_in_group("cuttable"):
		var manual := node as Node3D
		if manual != null:
			_add_to_grid(grid, cell, to_local(manual.global_position))

	var total := 0
	for job_idx in jobs.size():
		var job: Dictionary = jobs[job_idx]
		var scene: PackedScene = job["scene"]
		var target: int = job["count"]
		var spacing: float = job["spacing"]
		var min_sq := spacing * spacing
		var slope_limit: float = job["slope"]
		var scale_r: Vector2 = job["scale"]
		var placed := 0
		var tries := 0
		var max_tries := target * 60

		while placed < target and tries < max_tries:
			tries += 1
			var p := Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
			var world_p := global_transform * p
			if Vector2(world_p.x - clear_center.x, world_p.z - clear_center.z).length() < clear_radius:
				continue

			var ground_y := world_p.y
			if terrain != null:
				if terrain.get_slope_degrees_at(world_p) > slope_limit:
					continue
				ground_y = terrain.get_height_at(world_p)

			var blocked := false
			for b in blockers:
				if b.blocks_tree_at(world_p, building_margin):
					blocked = true
					break
			if blocked:
				continue
			if _too_close(grid, cell, p, min_sq):
				continue
			_add_to_grid(grid, cell, p)

			var t := scene.instantiate() as Node3D
			t.position = to_local(Vector3(world_p.x, ground_y, world_p.z))
			t.set("snap_to_terrain", false)   # ya está a la altura del terreno
			add_child(t)

			var leaf_mat: Material = null
			var colors: Array = leaf_colors
			var own = t.get("tint_colors")   # colores propios del tipo (opcional)
			if own is Array and not own.is_empty():
				colors = own
			if not colors.is_empty():
				var ci := rng.randi() % colors.size()
				var si := rng.randi() % shades_per_color
				var pkey := (job_idx * 16 + ci) * 8 + si
				if not palette.has(pkey):
					var col: Color = colors[ci]
					var shade := (float(si) / maxf(float(shades_per_color - 1), 1.0) - 0.5) * 0.16
					if shade > 0.0:
						col = col.lightened(shade)
					else:
						col = col.darkened(-shade)
					palette[pkey] = t.make_leaf_material(col)
				leaf_mat = palette[pkey]
			t.apply_look(rng.randf_range(scale_r.x, scale_r.y), rng.randf_range(0.0, TAU), leaf_mat)

			placed += 1
			total += 1
			if spawn_batch > 0 and total % spawn_batch == 0:
				await get_tree().process_frame


func _add_to_grid(grid: Dictionary, cell: float, p: Vector3) -> void:
	var key := Vector2i(floori(p.x / cell), floori(p.z / cell))
	if not grid.has(key):
		grid[key] = []
	grid[key].append(p)


func _too_close(grid: Dictionary, cell: float, p: Vector3, min_sq: float) -> bool:
	var key := Vector2i(floori(p.x / cell), floori(p.z / cell))
	for ox in range(-1, 2):
		for oz in range(-1, 2):
			var arr: Array = grid.get(key + Vector2i(ox, oz), [])
			for q in arr:
				var dx: float = q.x - p.x
				var dz: float = q.z - p.z
				if dx * dx + dz * dz < min_sq:
					return true
	return false
