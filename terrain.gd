@tool
extends Node3D
## Terreno a partir de un mapa de alturas: una imagen en escala de grises
## (negro = bajo, blanco = alto). Pintala en cualquier programa de imágenes y asignala a "heightmap".
## Se reconstruye solo al cambiar propiedades. Si movés edificios, marcá "rebuild" para actualizar.
##
## Aplana el terreno debajo de los nodos del grupo "terrain_flatten" (los marcadores de edificio).
## API para otros scripts: get_height_at(pos), get_slope_degrees_at(pos).

@export var heightmap: Texture2D:
	set(value):
		heightmap = value
		_queue_rebuild()
## Tamaño del terreno en metros (x, z). La imagen se estira a este tamaño.
@export var size := Vector2(56.0, 56.0):
	set(value):
		size = value
		_queue_rebuild()
## Altura en metros del blanco puro de la imagen.
@export var height_scale := 6.0:
	set(value):
		height_scale = value
		_queue_rebuild()
@export var material: Material:
	set(value):
		material = value
		_queue_rebuild()
## Distancia en la que el aplanado bajo cada edificio se funde con el terreno.
@export var flatten_blend := 2.5:
	set(value):
		flatten_blend = value
		_queue_rebuild()
@export var wall_height := 30.0
## Marcalo para reconstruir el terreno (se desmarca solo).
@export var rebuild := false:
	set(value):
		if value and is_node_ready():
			_rebuild()
		rebuild = false

var _w := 0
var _h := 0
var _cell := Vector2.ONE
var _heights := PackedFloat32Array()
var _slopes := PackedFloat32Array()
var _generated: Node3D
var _pending := false


func _ready() -> void:
	add_to_group("terrain")
	_rebuild()


func _queue_rebuild() -> void:
	if not is_node_ready() or _pending:
		return
	_pending = true
	_rebuild.call_deferred()


# ---------------------------------------------------------------- consultas
func get_height_at(world_pos: Vector3) -> float:
	if _w < 2:
		return world_pos.y
	var l := global_transform.affine_inverse() * world_pos
	var h := _sample(l.x, l.z)
	return (global_transform * Vector3(l.x, h, l.z)).y


# Pendiente en grados del vértice más cercano (0 = plano).
func get_slope_degrees_at(world_pos: Vector3) -> float:
	if _w < 2:
		return 0.0
	var l := global_transform.affine_inverse() * world_pos
	var x := clampi(roundi((l.x + size.x * 0.5) / _cell.x), 0, _w - 1)
	var z := clampi(roundi((l.z + size.y * 0.5) / _cell.y), 0, _h - 1)
	return _slopes[z * _w + x]


func _sample(lx: float, lz: float) -> float:
	var fx := clampf((lx + size.x * 0.5) / _cell.x, 0.0, float(_w - 1) - 0.0001)
	var fz := clampf((lz + size.y * 0.5) / _cell.y, 0.0, float(_h - 1) - 0.0001)
	var x0 := int(fx)
	var z0 := int(fz)
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	var h00 := _heights[z0 * _w + x0]
	var h10 := _heights[z0 * _w + x0 + 1]
	var h01 := _heights[(z0 + 1) * _w + x0]
	var h11 := _heights[(z0 + 1) * _w + x0 + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


# ---------------------------------------------------------------- construcción
func _rebuild() -> void:
	_pending = false
	if _generated != null:
		_generated.queue_free()
		_generated = null
	if heightmap == null:
		return
	var img := heightmap.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	_w = img.get_width()
	_h = img.get_height()
	if _w < 2 or _h < 2:
		return
	_cell = Vector2(size.x / float(_w - 1), size.y / float(_h - 1))

	_heights.resize(_w * _h)
	for z in _h:
		for x in _w:
			_heights[z * _w + x] = img.get_pixel(x, z).r * height_scale

	_apply_flatten()
	_compute_slopes()

	_generated = Node3D.new()
	_generated.name = "Generated"   # sin "owner": no se guarda en la escena
	add_child(_generated)
	_build_mesh()
	if not Engine.is_editor_hint():
		_build_collision()


# Aplana el terreno bajo cada marcador del grupo "terrain_flatten" a la altura que tiene en su centro.
func _apply_flatten() -> void:
	var to_local_t := global_transform.affine_inverse()
	for m in get_tree().get_nodes_in_group("terrain_flatten"):
		var node := m as Node3D
		if node == null:
			continue
		var fs = node.get("flatten_size")
		if not (fs is Vector2):
			continue
		if node.get("flatten_terrain") == false:
			continue
		var t := to_local_t * node.global_transform
		var half: Vector2 = (fs as Vector2) * 0.5
		var center := t.origin
		var inv := t.basis.inverse()
		var plateau := _sample(center.x, center.z)
		for z in _h:
			var pz := -size.y * 0.5 + float(z) * _cell.y
			for x in _w:
				var px := -size.x * 0.5 + float(x) * _cell.x
				var rel := inv * Vector3(px - center.x, 0.0, pz - center.z)
				var dx := maxf(absf(rel.x) - half.x, 0.0)
				var dz := maxf(absf(rel.z) - half.y, 0.0)
				var w := 1.0 - smoothstep(0.0, flatten_blend, sqrt(dx * dx + dz * dz))
				if w > 0.0:
					var i := z * _w + x
					_heights[i] = lerpf(_heights[i], plateau, w)


func _normal_at(x: int, z: int) -> Vector3:
	var xl := maxi(x - 1, 0)
	var xr := mini(x + 1, _w - 1)
	var zu := maxi(z - 1, 0)
	var zd := mini(z + 1, _h - 1)
	var dx := (_heights[z * _w + xr] - _heights[z * _w + xl]) / (float(xr - xl) * _cell.x)
	var dz := (_heights[zd * _w + x] - _heights[zu * _w + x]) / (float(zd - zu) * _cell.y)
	return Vector3(-dx, 1.0, -dz).normalized()


func _compute_slopes() -> void:
	_slopes.resize(_w * _h)
	for z in _h:
		for x in _w:
			_slopes[z * _w + x] = rad_to_deg(acos(clampf(_normal_at(x, z).y, -1.0, 1.0)))


func _build_mesh() -> void:
	var count := _w * _h
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(count)
	norms.resize(count)
	uvs.resize(count)
	for z in _h:
		for x in _w:
			var i := z * _w + x
			verts[i] = Vector3(-size.x * 0.5 + float(x) * _cell.x, _heights[i], -size.y * 0.5 + float(z) * _cell.y)
			norms[i] = _normal_at(x, z)
			uvs[i] = Vector2(float(x) / float(_w - 1), float(z) / float(_h - 1))

	var idx := PackedInt32Array()
	idx.resize((_w - 1) * (_h - 1) * 6)
	var k := 0
	for z in _h - 1:
		for x in _w - 1:
			var a := z * _w + x
			var b := a + 1
			var c := a + _w
			var d := c + 1
			idx[k] = a
			idx[k + 1] = b
			idx[k + 2] = c
			idx[k + 3] = b
			idx[k + 4] = d
			idx[k + 5] = c
			k += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = am
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_generated.add_child(mi)


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 5   # bit 1 = mundo, bit 3 = terreno (la cámara orbital lo usa para no meterse adentro)

	var shape := HeightMapShape3D.new()
	shape.map_width = _w
	shape.map_depth = _h
	shape.map_data = _heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(_cell.x, 1.0, _cell.y)
	body.add_child(cs)

	# paredes invisibles en el borde del mapa
	for side in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var w := CollisionShape3D.new()
		var box := BoxShape3D.new()
		if absf(side.x) > 0.5:
			box.size = Vector3(1.0, wall_height, size.y + 2.0)
		else:
			box.size = Vector3(size.x + 2.0, wall_height, 1.0)
		w.shape = box
		w.position = Vector3(side.x * (size.x * 0.5 + 0.5), wall_height * 0.35, side.z * (size.y * 0.5 + 0.5))
		body.add_child(w)

	_generated.add_child(body)
