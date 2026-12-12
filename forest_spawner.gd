@tool
extends Node3D
## Reparte árboles al empezar, dentro de un área propia. Todo se ajusta desde el Inspector.
##
## VARIOS BOSQUES: un nivel puede tener todos los que quieras. Duplicá forest.tscn, configuralo y arrastralo
## al nivel. Se arman en el orden del árbol de nodos y cada uno respeta lo que ya plantaron los anteriores.
##
## ÁREA: rectángulo, elipse o un contorno dibujado con un Path3D. Está centrada en este nodo: movelo y giralo
## con el gizmo (no lo escales: usá "area_size"). En el editor los límites se ven como un cerco de color.
##
## TIPOS DE ÁRBOL
##  - tree_scene + count (o density): el árbol "base" (el más común).
##  - extra_trees: lista de TreeRule (tipo, cantidad, separación...). Se reparten primero, así los
##    árboles grandes encuentran lugar antes de que el bosque se llene.
##  - A mano: arrastrá cualquier escena de árbol al nivel. Se ajusta al terreno solo y el spawner
##    no pone árboles encima.
##
## Solo nacen donde la pendiente lo permite (max_slope_degrees), a la altura del terreno, y no dentro de
## edificios ni del agua (grupo "tree_exclusion"), pero sí pegados a ellos.
## Mientras arma el bosque avisa a Game (begin/end_loading) para que el fundido espere.

enum AreaShape { RECTANGULO, ELIPSE, DIBUJADA }

@export_group("Área")
## Forma del área. "Dibujada" usa el contorno de un Path3D hijo (se crea solo al elegirla).
@export var area_shape := AreaShape.RECTANGULO:
	set(value):
		area_shape = value
		if Engine.is_editor_hint() and is_node_ready() and value == AreaShape.DIBUJADA:
			_ensure_path.call_deferred()
		update_configuration_warnings()
## Ancho (X) y largo (Z) en metros. En la forma "Dibujada" no se usa: manda el contorno.
@export var area_size := Vector2(52.0, 52.0)

@export_group("Árboles")
@export var tree_scene: PackedScene
## Cantidad de árboles base. Solo se usa si "density" es 0.
@export var count := 3000
## Árboles base por metro cuadrado. Con un valor mayor que 0 la cantidad acompaña al tamaño del área.
@export_range(0.0, 3.0, 0.01, "or_greater") var density := 0.0
## Otros tipos de árbol (cada uno es un TreeRule .tres).
@export var extra_trees: Array[Resource] = []
@export var scale_range := Vector2(0.8, 1.25)

@export_group("Distribución")
## Cambialo para obtener otra distribución con los mismos parámetros.
@export var random_seed := 1234
## Distancia mínima entre troncos.
@export var min_spacing := 0.6
## Metros desde el borde hacia adentro en los que el bosque se va raleando. 0 = borde neto.
@export_range(0.0, 20.0, 0.1, "or_greater") var edge_softness := 0.0
## 0 = parejo. Al subirlo aparecen manchas densas separadas por claros.
@export_range(0.0, 1.0, 0.01) var clumping := 0.0
## Tamaño aproximado (m) de las manchas y los claros.
@export_range(1.0, 40.0, 0.5, "or_greater") var clump_size := 8.0

@export_group("Dónde pueden nacer")
## Zona libre alrededor del punto de inicio del jugador.
@export var clear_radius := 2.5
## Pendiente máxima (grados) donde puede nacer un árbol.
@export var max_slope_degrees := 14.0
## Margen extra sin árboles alrededor de cada edificio.
@export var building_margin := 0.2

@export_group("Color")
@export var leaf_colors: Array[Color] = [
	Color(0.30, 0.60, 0.25),
	Color(0.36, 0.66, 0.28),
	Color(0.26, 0.54, 0.30),
	Color(0.42, 0.68, 0.26),
]
## Variantes de brillo por color (se comparten entre árboles).
@export_range(1, 5) var shades_per_color := 3

@export_group("Rendimiento")
## Árboles que se crean por frame (0 = todos de una vez).
@export var spawn_batch := 300

@export_group("Vista en el editor")
## Muestra los límites del área en el editor (en el juego nunca se ven).
@export var show_limits := true
## Color de los límites. Usá uno distinto por bosque para diferenciarlos.
@export var limits_color := Color(1.0, 0.15, 0.7)

const ELLIPSE_POINTS := 64
const PREVIEW_INTERVAL := 0.2
const PREVIEW_HEIGHT := 2.5

var _loading_registered := false
var _preview: Node3D
var _preview_key := 0
var _preview_timer := 0.0


# Niveles guardados antes de que existiera "area_size": half_extent era medio lado de un cuadrado.
func _set(property: StringName, value: Variant) -> bool:
	if property == &"half_extent":
		area_size = Vector2.ONE * float(value) * 2.0
		return true
	return false


func _ready() -> void:
	set_process(Engine.is_editor_hint())
	if Engine.is_editor_hint():
		return
	if tree_scene == null and extra_trees.is_empty():
		return
	add_to_group("forest")
	Game.begin_loading()
	_loading_registered = true
	await get_tree().process_frame
	await get_tree().process_frame   # espera a que terreno, edificios y agua existan
	while _previous_forest_busy():   # de a un bosque por vez, así no se pisan
		await get_tree().process_frame
	await _spawn()
	_finish_loading()


func _exit_tree() -> void:
	_finish_loading()


func _finish_loading() -> void:
	if _loading_registered:
		_loading_registered = false
		Game.end_loading()


# ¿Falta terminar alguno de los bosques que están antes en el árbol de nodos?
func _previous_forest_busy() -> bool:
	for f in get_tree().get_nodes_in_group("forest"):
		if f == self:
			return false
		if f._loading_registered:
			return true
	return false


# ---------------------------------------------------------------- área
func _get_path_node() -> Path3D:
	for c in get_children():
		if c is Path3D:
			return c
	return null


# Contorno del área en el espacio de este nodo (x, z). Vacío si todavía no hay un contorno válido.
func get_contour() -> PackedVector2Array:
	var half := area_size.abs() * 0.5
	var pts := PackedVector2Array()
	match area_shape:
		AreaShape.RECTANGULO:
			pts = PackedVector2Array([Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)])
		AreaShape.ELIPSE:
			for i in ELLIPSE_POINTS:
				var a := TAU * float(i) / float(ELLIPSE_POINTS)
				pts.append(Vector2(cos(a) * half.x, sin(a) * half.y))
		AreaShape.DIBUJADA:
			var path := _get_path_node()
			if path != null and path.curve != null:
				for p in path.curve.tessellate():
					var l := path.transform * p
					var v := Vector2(l.x, l.z)
					if pts.is_empty() or pts[pts.size() - 1].distance_to(v) > 0.01:
						pts.append(v)
				if pts.size() > 1 and pts[0].distance_to(pts[pts.size() - 1]) <= 0.01:
					pts.remove_at(pts.size() - 1)
	return pts if pts.size() >= 3 else PackedVector2Array()


# Superficie en metros cuadrados.
func _contour_area(contour: PackedVector2Array) -> float:
	var sum := 0.0
	for i in contour.size():
		sum += contour[i].cross(contour[(i + 1) % contour.size()])
	return absf(sum) * 0.5


func _contour_bounds(contour: PackedVector2Array) -> Rect2:
	var r := Rect2(contour[0], Vector2.ZERO)
	for p in contour:
		r = r.expand(p)
	return r


func _distance_to_edge(contour: PackedVector2Array, p: Vector2) -> float:
	var best := INF
	for i in contour.size():
		var q := Geometry2D.get_closest_point_to_segment(p, contour[i], contour[(i + 1) % contour.size()])
		best = minf(best, p.distance_to(q))
	return best


# Cantidad a plantar: por densidad si está definida; si no, la cantidad fija.
func _target_count(fixed: int, per_m2: float, area: float) -> int:
	return roundi(per_m2 * area) if per_m2 > 0.0 else fixed


# ---------------------------------------------------------------- reparto
func _spawn() -> void:
	var contour := get_contour()
	var area := _contour_area(contour)
	if area < 0.01:
		push_warning("%s: el área está vacía, no se plantó nada." % name)
		return
	var bounds := _contour_bounds(contour)

	# trabajos: primero los tipos extra (suelen ser grandes y pocos), al final el árbol base
	var jobs: Array[Dictionary] = []
	for r in extra_trees:
		if r == null or r.scene == null:
			continue
		var amount := _target_count(int(r.count), float(r.density), area)
		if amount <= 0:
			continue
		var spacing: float = r.spacing if float(r.spacing) > 0.0 else min_spacing
		var slope: float = r.max_slope if float(r.max_slope) >= 0.0 else max_slope_degrees
		jobs.append({"scene": r.scene, "count": amount, "spacing": spacing, "scale": r.scale_range, "slope": slope})
	var base_amount := _target_count(count, density, area)
	if tree_scene != null and base_amount > 0:
		jobs.append({"scene": tree_scene, "count": base_amount, "spacing": min_spacing, "scale": scale_range, "slope": max_slope_degrees})
	if jobs.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var noise := FastNoiseLite.new()
	noise.seed = random_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	noise.frequency = 0.5 / maxf(clump_size, 0.1)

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

	# los árboles puestos a mano y los de los bosques anteriores cuentan como ocupados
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
		# Lugares que el raleo dejó vacíos. Cuentan como ocupados para este tipo: si no, los árboles
		# descartados volverían a probar suerte y terminarían rellenando los claros y los bordes.
		var empty_spots: Dictionary = {}

		while placed < target and tries < max_tries:
			tries += 1
			var p := Vector3(rng.randf_range(bounds.position.x, bounds.end.x), 0.0, rng.randf_range(bounds.position.y, bounds.end.y))
			if area_shape != AreaShape.RECTANGULO and not Geometry2D.is_point_in_polygon(Vector2(p.x, p.z), contour):
				continue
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
			if _too_close(grid, cell, p, min_sq) or _too_close(empty_spots, cell, p, min_sq):
				continue

			var keep := _keep_chance(contour, noise, Vector2(p.x, p.z))
			if keep < 1.0 and rng.randf() >= keep:
				_add_to_grid(empty_spots, cell, p)
				placed += 1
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


# Probabilidad (0 a 1) de que un lugar válido reciba su árbol: baja cerca del borde y en los claros.
func _keep_chance(contour: PackedVector2Array, noise: FastNoiseLite, p: Vector2) -> float:
	var chance := 1.0
	if edge_softness > 0.0:
		chance *= smoothstep(0.0, edge_softness, _distance_to_edge(contour, p))
	if clumping > 0.0:
		chance *= lerpf(1.0, smoothstep(-0.15, 0.15, noise.get_noise_2d(p.x, p.y)), clumping)
	return chance


func _add_to_grid(grid: Dictionary, cell: float, p: Vector3) -> void:
	var key := Vector2i(floori(p.x / cell), floori(p.z / cell))
	if not grid.has(key):
		grid[key] = []
	grid[key].append(p)


func _too_close(grid: Dictionary, cell: float, p: Vector3, min_sq: float) -> bool:
	if grid.is_empty():
		return false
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


# ---------------------------------------------------------------- editor
func _get_configuration_warnings() -> PackedStringArray:
	var out := PackedStringArray()
	if area_shape == AreaShape.DIBUJADA and get_contour().is_empty():
		out.append("La forma \"Dibujada\" necesita un Path3D hijo con al menos 3 puntos.")
	if not scale.is_equal_approx(Vector3.ONE):
		out.append("No escales este nodo (también agranda los árboles). Cambiá \"Area Size\" o el contorno.")
	return out


# Crea el contorno editable la primera vez que se elige la forma "Dibujada".
func _ensure_path() -> void:
	if not is_inside_tree() or _get_path_node() != null:
		return
	var h := area_size.abs() * 0.5
	var c := Curve3D.new()
	for p in [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(-1, 1), Vector2(-1, 0)]:
		c.add_point(Vector3(p.x * h.x, 0.0, p.y * h.y))
	c.closed = true
	var path := Path3D.new()
	path.name = "Contorno"
	path.curve = c
	add_child(path)
	path.owner = get_tree().edited_scene_root
	update_configuration_warnings()


# Revisa cada tanto si cambió algo que afecte a los límites (área, posición, contorno, relieve...).
func _process(delta: float) -> void:
	_preview_timer -= delta
	if _preview_timer > 0.0:
		return
	_preview_timer = PREVIEW_INTERVAL
	var line := _preview_line() if show_limits else PackedVector3Array()
	var key := hash([line, limits_color, _preview_text()])
	if key == _preview_key:
		return
	_preview_key = key
	_build_preview(line)
	update_configuration_warnings()


# Contorno cerrado, apoyado sobre el terreno, en el espacio de este nodo.
func _preview_line() -> PackedVector3Array:
	var out := PackedVector3Array()
	var contour := get_contour()
	var terrain = get_tree().get_first_node_in_group("terrain")
	for i in contour.size():
		var a := contour[i]
		var b := contour[(i + 1) % contour.size()]
		var steps := clampi(ceili(a.distance_to(b)), 1, 200)
		for s in steps:
			var v := a.lerp(b, float(s) / float(steps))
			var w := global_transform * Vector3(v.x, 0.0, v.y)
			if terrain != null and terrain.has_method("get_height_at"):
				w.y = terrain.get_height_at(w)
			out.append(to_local(w))
	if not out.is_empty():
		out.append(out[0])
	return out


func _preview_text() -> String:
	var contour := get_contour()
	if contour.is_empty():
		return String(name)
	var area := _contour_area(contour)
	var size := _contour_bounds(contour).size
	var plants := _target_count(count, density, area) if tree_scene != null else 0
	for r in extra_trees:
		if r is TreeRule and r.scene != null:
			plants += _target_count(r.count, r.density, area)
	return "%s\n%.0f × %.0f m  (%.0f m²)\nhasta %d plantas" % [name, size.x, size.y, area, plants]


# Cerco de color sobre el borde, línea visible a través de las lomas y cartel con los datos.
func _build_preview(line: PackedVector3Array) -> void:
	if _preview != null:
		_preview.queue_free()
		_preview = null
	if line.size() < 4:
		return
	_preview = Node3D.new()
	add_child(_preview, false, Node.INTERNAL_MODE_BACK)   # interno y sin "owner": no se guarda en la escena

	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _preview_material(false))
	for p in line:
		im.surface_set_color(Color(limits_color, 0.9))
		im.surface_add_vertex(p)
		im.surface_set_color(Color(limits_color, 0.3))
		im.surface_add_vertex(p + Vector3.UP * PREVIEW_HEIGHT)
	im.surface_end()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, _preview_material(true))
	for p in line:
		im.surface_set_color(limits_color)
		im.surface_add_vertex(p + Vector3.UP * 0.05)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.add_child(mi)

	var box := AABB(line[0], Vector3.ZERO)
	for p in line:
		box = box.expand(p)
	var label := Label3D.new()
	label.text = _preview_text()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = 0.0008
	label.font_size = 32
	label.outline_size = 10
	label.modulate = limits_color.lightened(0.4)
	label.position = box.get_center() + Vector3.UP * (box.size.y * 0.5 + 3.0)
	_preview.add_child(label)


func _preview_material(on_top: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = on_top
	return m
