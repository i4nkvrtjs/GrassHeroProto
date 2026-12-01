extends StaticBody3D
## Arco de entrada al pueblo. Es la ÚNICA forma de pasar de la zona de inicio al resto del nivel.
##
## El arco mira hacia +Z (la flecha azul): giralo para que mire al centro del mapa.
## A los costados salen paredes que cierran el paso. Con "auto_wings" se extienden solas hasta el borde
## del terreno: es la menor pared posible para cerrar una esquina del mapa.
##
## Para dejar otra zona de inicio: poné el arco entre esa zona y el resto del nivel, de modo que las
## paredes la cierren contra los bordes del mapa (o poné auto_wings en falso y ajustá "wing_length").
##
## Las paredes y los pilares bloquean el paso y también los ataques (capa 5).

@export_group("Arco")
## Separación entre pilares. Si movés los pilares en la escena, ajustá estos dos números.
@export var opening_width := 3.0
@export var pillar_width := 0.6
@export_group("Paredes laterales")
## true = las paredes llegan solas hasta el borde del terreno.
@export var auto_wings := true
## Si auto_wings está apagado: largo de cada pared, contado desde el pilar (m).
@export var wing_length := 3.7
## Cuánto se mete la pared dentro del borde del mapa, para que no quede ninguna rendija.
@export var border_overlap := 0.8
@export var wall_height := 1.6
@export var wall_thickness := 0.4
## Largo de cada tramo; cada tramo se apoya a la altura del terreno.
@export var segment_length := 2.0
@export var wall_material: Material
@export_group("Terreno")
## Baja el arco hasta el terreno al empezar.
@export var snap_to_terrain := true
## Aplana el terreno alrededor del arco (el terreno lee estos dos valores).
@export var flatten_terrain := true
@export var flatten_size := Vector2(12.0, 8.0)
@export_group("Árboles")
## Zona sin árboles detrás del arco (la zona de inicio) y delante (la entrada), en metros.
@export var clear_behind := 6.0
@export var clear_front := 2.5

var _extent := 0.0   # hasta dónde llegan las paredes a cada lado, medido desde el centro del arco


func _ready() -> void:
	add_to_group("tree_exclusion")
	var terrain = get_tree().get_first_node_in_group("terrain")
	if snap_to_terrain and terrain != null:
		global_position.y = terrain.get_height_at(global_position)
	_build_wing(1.0, terrain)
	_build_wing(-1.0, terrain)


# Los árboles consultan esto al crearse (ver forest_spawner.gd).
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	return absf(l.x) < _extent + margin and l.z > -(clear_behind + margin) and l.z < clear_front + margin


# Distancia desde el centro del arco hasta el borde del terreno, en la dirección dada (-1 si no hay).
func _distance_to_border(terrain, dir_world: Vector3) -> float:
	var half: Vector2 = terrain.get("size") * 0.5
	var o: Vector3 = terrain.to_local(global_position)
	var d: Vector3 = terrain.global_transform.basis.inverse() * dir_world
	var best := INF
	if absf(d.x) > 0.0001:
		var tx := ((half.x if d.x > 0.0 else -half.x) - o.x) / d.x
		if tx > 0.0:
			best = minf(best, tx)
	if absf(d.z) > 0.0001:
		var tz := ((half.y if d.z > 0.0 else -half.y) - o.z) / d.z
		if tz > 0.0:
			best = minf(best, tz)
	return best if best < INF else -1.0


# Arma la pared de un lado (side = 1 derecha, -1 izquierda) en tramos que siguen el terreno.
func _build_wing(side: float, terrain) -> void:
	var start := opening_width * 0.5 + pillar_width
	var end := start + wing_length
	if auto_wings and terrain != null:
		var t := _distance_to_border(terrain, global_transform.basis * Vector3(side, 0.0, 0.0))
		if t > 0.0:
			end = t + border_overlap
	_extent = maxf(_extent, end)
	var span := end - start
	if span < 0.1:
		return

	var n := maxi(ceili(span / maxf(segment_length, 0.5)), 1)
	var seg_len := span / float(n)
	for i in n:
		var cx := side * (start + (float(i) + 0.5) * seg_len)
		var ground_y := 0.0
		if terrain != null:
			var wp: Vector3 = global_transform * Vector3(cx, 0.0, 0.0)
			ground_y = terrain.get_height_at(wp) - global_position.y

		# parte visible: un poco enterrada para que no quede flotando en las pendientes
		var box := BoxMesh.new()
		box.size = Vector3(seg_len + 0.02, wall_height, wall_thickness)
		box.material = wall_material
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.position = Vector3(cx, ground_y + wall_height * 0.5 - 0.5, 0.0)
		add_child(mi)

		# colisión más alta que lo visible para que no se pueda trepar por las pendientes
		var shape := BoxShape3D.new()
		shape.size = Vector3(seg_len + 0.02, 4.0, wall_thickness + 0.2)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = Vector3(cx, ground_y + 1.0, 0.0)
		add_child(cs)
