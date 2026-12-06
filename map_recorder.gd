extends Node
## Registra el mapa del nivel mientras se juega la run. Lo crea main.gd al cargar el nivel.
##
## TODO SALE DEL NIVEL, nada se dibuja a mano:
##  - Terreno: se pinta con el relieve real (color por altura, sombreado y roca en las pendientes).
##  - Agua: los nodos del grupo "water", recortados por el relieve (se ve la orilla real).
##  - Puntos de interés: se reconocen solos por lo que son los nodos del nivel:
##      edificios (tienen "footprint"), arco de entrada ("opening_width"), puentes ("deck_width"),
##      punto de inicio (grupo "player_start"), árboles duros ("required_cut_level" > 0)
##      y recursos colocados a mano (como el cristal).
##    Si el layout cambia, el mapa cambia con él.
##
## NIEBLA: mientras el jugador se mueve va revelando un círculo a su alrededor. Lo revelado se guarda en Game
## y se mantiene entre runs. Si el layout del nivel cambia (otra clave), se empieza de cero para ese nivel.

@export var resolution := 160          # píxeles por lado de la imagen del mapa
@export var reveal_radius := 7.0       # metros que revela alrededor del jugador
@export var reveal_interval := 0.2
@export_group("Colores")
@export var low_color := Color(0.30, 0.50, 0.26)
@export var high_color := Color(0.66, 0.70, 0.40)
@export var rock_color := Color(0.50, 0.42, 0.33)
@export var water_color := Color(0.35, 0.62, 0.85)

var _data: Dictionary = {}
var _terrain: Node3D
var _player: Node3D
var _timer := 0.0
var _last_stamp := Vector3(INF, 0.0, INF)
var _loading_registered := false


func _ready() -> void:
	add_to_group("map_recorder")
	Game.begin_loading()   # el armado del mapa se hace con la pantalla en negro
	_loading_registered = true
	await get_tree().process_frame
	_terrain = get_tree().get_first_node_in_group("terrain") as Node3D
	if _terrain != null:
		_build()
	_finish_loading()


func _exit_tree() -> void:
	_finish_loading()


func _finish_loading() -> void:
	if _loading_registered:
		_loading_registered = false
		Game.end_loading()


# Lo llama Game justo antes de cambiar de escena: deja los puntos de interés como estaban al terminar la run.
func snapshot_pois() -> void:
	if _terrain != null and not _data.is_empty():
		_data["pois"] = _collect_pois()


func _process(delta: float) -> void:
	if _data.is_empty():
		return
	_timer += delta
	if _timer < reveal_interval:
		return
	_timer = 0.0
	if _player == null:
		_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player == null:
			return
	var p := _player.global_position
	if Vector2(p.x - _last_stamp.x, p.z - _last_stamp.z).length() < 0.6:
		return
	_last_stamp = p
	_stamp(p)


# ---------------------------------------------------------------- construcción
func _build() -> void:
	var size: Vector2 = _terrain.get("size")
	var origin := Vector2(_terrain.global_position.x, _terrain.global_position.z)
	var pois := _collect_pois()
	var key := _make_key(size, origin, pois)
	Game.current_map_key = key

	if Game.maps.has(key):
		_data = Game.maps[key]          # mismo layout que en una run anterior: se conserva lo revelado
		_data["pois"] = pois
	else:
		var fog := Image.create(resolution, resolution, false, Image.FORMAT_L8)
		fog.fill(Color(0.0, 0.0, 0.0, 1.0))
		_data = {"key": key, "size": size, "origin": origin, "base": _render_base(size, origin), "fog": fog, "pois": pois}
		Game.maps[key] = _data

	_player = get_tree().get_first_node_in_group("player") as Node3D
	if _player != null:
		_last_stamp = _player.global_position
		_stamp(_player.global_position)


# Identifica el layout: tamaño, relieve (grilla gruesa), agua y puntos fijos. Los recursos y los árboles
# duros no cuentan (cambian durante la run).
func _make_key(size: Vector2, origin: Vector2, pois: Array) -> String:
	var parts: Array[String] = [str(size), str(origin)]
	for j in 6:
		for i in 6:
			var w := Vector3(origin.x + (float(i) / 5.0 - 0.5) * size.x, 0.0, origin.y + (float(j) / 5.0 - 0.5) * size.y)
			parts.append("%.1f" % _terrain.get_height_at(w))
	for n in get_tree().get_nodes_in_group("water"):
		var node := n as Node3D
		if node != null:
			parts.append("%s %s" % [str(node.global_position), str(node.get("size"))])
	for p in pois:
		var t: String = p["type"]
		if t == "pickup" or t == "hard_tree":
			continue
		var pos: Vector2 = p["pos"]
		parts.append("%s %.1f %.1f" % [t, pos.x, pos.y])
	return str(hash("|".join(parts)))


func _pixel_to_world(i: int, j: int, size: Vector2, origin: Vector2) -> Vector3:
	var n := float(resolution - 1)
	return Vector3(origin.x + (float(i) / n - 0.5) * size.x, 0.0, origin.y + (float(j) / n - 0.5) * size.y)


func _render_base(size: Vector2, origin: Vector2) -> Image:
	var n := resolution
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	var hmin := INF
	var hmax := -INF
	for j in n:
		for i in n:
			var h: float = _terrain.get_height_at(_pixel_to_world(i, j, size, origin))
			heights[j * n + i] = h
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)

	# agua: transformación inversa y tamaño de cada nodo, para no recalcularlos por píxel
	var water_inv: Array[Transform3D] = []
	var water_size: Array[Vector2] = []
	var water_y: Array[float] = []
	for w in get_tree().get_nodes_in_group("water"):
		var wn := w as Node3D
		if wn == null:
			continue
		water_inv.append(wn.global_transform.affine_inverse())
		water_size.append(wn.get("size"))
		water_y.append(wn.global_position.y)

	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var cell := Vector2(size.x / float(n - 1), size.y / float(n - 1))
	var light := Vector3(-0.5, 0.75, -0.45).normalized()
	for j in n:
		for i in n:
			var idx := j * n + i
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, n - 1)
			var ju := maxi(j - 1, 0)
			var jd := mini(j + 1, n - 1)
			var dx := (heights[j * n + ir] - heights[j * n + il]) / (float(ir - il) * cell.x)
			var dz := (heights[jd * n + i] - heights[ju * n + i]) / (float(jd - ju) * cell.y)
			var nrm := Vector3(-dx, 1.0, -dz).normalized()
			var shade := clampf(nrm.dot(light), 0.0, 1.0) * 0.6 + 0.55
			var t := (heights[idx] - hmin) / maxf(hmax - hmin, 0.001)
			var col := low_color.lerp(high_color, t)
			col = col.lerp(rock_color, smoothstep(0.03, 0.12, 1.0 - nrm.y))
			col = Color(col.r * shade, col.g * shade, col.b * shade, 1.0)

			var wp := _pixel_to_world(i, j, size, origin)
			for k in water_inv.size():
				var l := water_inv[k] * Vector3(wp.x, water_y[k], wp.z)
				if absf(l.x) < water_size[k].x * 0.5 and absf(l.z) < water_size[k].y * 0.5 and heights[idx] <= water_y[k] + 0.1:
					col = water_color
					break
			img.set_pixel(i, j, col)
	return img


# ---------------------------------------------------------------- puntos de interés
func _poi(type: String, label: String, node: Node3D, size := Vector2.ZERO) -> Dictionary:
	return {"type": type, "label": label, "pos": Vector2(node.global_position.x, node.global_position.z), "size": size, "yaw": node.global_rotation.y}


func _collect_pois() -> Array:
	var pois: Array = []
	for n in get_tree().get_nodes_in_group("player_start"):
		var s := n as Node3D
		if s != null:
			pois.append(_poi("start", "Inicio", s))

	# edificios, arco y puentes: se reconocen por las propiedades de su script
	for n in get_tree().get_nodes_in_group("tree_exclusion"):
		var node := n as Node3D
		if node == null:
			continue
		var fp = node.get("footprint")
		var opening = node.get("opening_width")
		var deck = node.get("deck_width")
		var board = node.get("board_cells")
		if fp is Vector2:
			pois.append(_poi("building", "Edificio", node, fp))
		elif opening != null:
			pois.append(_poi("gate", "Entrada", node, Vector2(float(opening) + 2.0 * float(node.get("pillar_width")), 1.2)))
		elif deck != null:
			pois.append(_poi("bridge", "Puente", node, Vector2(float(deck), float(node.get("length")))))
		elif board is Vector2i:
			var cells: Vector2i = board
			var label := "Puzzle (resuelto)" if bool(node.get("is_solved")) else "Puzzle"
			pois.append(_poi("puzzle", label, node, Vector2(cells) * float(node.get("cell_size"))))

	# árboles duros y recursos colocados a mano
	for n in get_tree().get_nodes_in_group("cuttable"):
		var level = n.get("required_cut_level")
		if level != null and float(level) > 0.0 and n is Node3D:
			pois.append(_poi("hard_tree", "Árbol duro", n))
	for n in get_tree().get_nodes_in_group("resource_drop"):
		var item = n.get("item")
		if item != null and n.get("collect_on_scene_change") == false and n is Node3D:
			var poi := _poi("pickup", str(item.get("display_name")), n)
			poi["icon"] = item.get("icon")
			pois.append(poi)
	return pois


# ---------------------------------------------------------------- niebla
# Revela un círculo (con borde suave) alrededor de una posición del mundo.
func _stamp(world: Vector3) -> void:
	var fog: Image = _data["fog"]
	var size: Vector2 = _data["size"]
	var origin: Vector2 = _data["origin"]
	var n := resolution
	var last := float(n - 1)
	var px := ((world.x - origin.x) / size.x + 0.5) * last
	var py := ((world.z - origin.y) / size.y + 0.5) * last
	var rx := reveal_radius / size.x * last
	var ry := reveal_radius / size.y * last
	for j in range(maxi(int(py - ry) - 1, 0), mini(int(py + ry) + 2, n)):
		for i in range(maxi(int(px - rx) - 1, 0), mini(int(px + rx) + 2, n)):
			var d := Vector2((float(i) - px) / rx, (float(j) - py) / ry).length()
			if d >= 1.0:
				continue
			var v := clampf((1.0 - d) * 2.5, 0.0, 1.0)
			if v > fog.get_pixel(i, j).r:
				fog.set_pixel(i, j, Color(v, v, v, 1.0))
