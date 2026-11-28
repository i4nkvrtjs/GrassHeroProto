extends StaticBody3D
## Puente. Se cruza a lo largo de su eje Z local (la flecha azul): colocalo en el centro del río,
## con el eje Z cruzando el agua, y el eje X a lo largo del río.
## Al empezar baja solo hasta el terreno (se inclina si las dos orillas tienen distinta altura),
## abre un hueco en el volumen sólido del agua (grupo "water_gap") y los árboles no nacen encima.

@export var deck_width := 2.8
## Largo del puente. Tiene que pasar de orilla a orilla, con terreno firme en las puntas.
@export var length := 9.6
## Ancho del hueco que abre en el agua (apenas mayor que el tablero, para que nadie se cuele al costado).
@export var gap_width := 2.9
@export var snap_to_terrain := true
## Altura extra sobre el terreno.
@export var deck_clearance := 0.0
## Margen extra sin árboles alrededor del puente.
@export var tree_margin := 0.3


func _ready() -> void:
	add_to_group("tree_exclusion")
	if snap_to_terrain:
		_snap()


func _snap() -> void:
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain == null:
		return
	var end_a: Vector3 = global_transform * Vector3(0.0, 0.0, -length * 0.5)
	var end_b: Vector3 = global_transform * Vector3(0.0, 0.0, length * 0.5)
	var ha: float = terrain.get_height_at(end_a)
	var hb: float = terrain.get_height_at(end_b)
	global_position.y = (ha + hb) * 0.5 + deck_clearance
	rotation.x = -atan2(hb - ha, length)   # el extremo +Z sube si la orilla de ese lado es más alta


# Los árboles consultan esto al crearse (ver forest_spawner.gd).
func blocks_tree_at(world_pos: Vector3, margin: float) -> bool:
	var l := global_transform.affine_inverse() * world_pos
	var m := margin + tree_margin
	return absf(l.x) < deck_width * 0.5 + m and absf(l.z) < length * 0.5 + m
