extends StaticBody3D
## Árbol cortable. La forma vive en la escena (tree.tscn, tree_big.tscn...); este script es el mismo para todos.
##
## ESTRUCTURA PARA DISEÑAR TUS PROPIOS ÁRBOLES (duplicá tree_big.tscn y cambiá las mallas):
##   Tree (StaticBody3D, este script, grupo "cuttable", collision layer 1 + 2)
##   ├ CollisionShape3D       el tronco: choca con el jugador y es lo que toca la espada
##   └ Model                  se escala y rota al azar al crearse
##       ├ Lower              mitad de abajo (tocón): cae al cortar
##       │   └ CutFace        (opcional) cara de corte, oculta hasta cortar
##       └ Upper              mitad de arriba: cae al cortar. Su origen es la altura del corte
##           ├ CutFace        (opcional)
##           └ Parts          (opcional) cada hijo es una parte que se desprende con los golpes
##
## GOLPES: el árbol tiene "max_health". Cada golpe resta el daño de la espada (Game.stats.attack_damage).
## Las partes de "Parts" se desprenden repartidas a medida que baja la vida, en el orden de los hijos;
## cuando llega a 0 se corta y las partes que queden caen junto con la mitad de arriba.

@export_group("Golpes")
## Vida del árbol. Con daño 1: vida 1 = un golpe, vida 3 = tres golpes.
@export var max_health := 1.0
## Cuánto se sacude (grados) al recibir un golpe que no lo corta.
@export var shake_degrees := 6.0
## Nivel de corte que necesita el jugador para poder cortarlo (ver "cut_level" en player_stats.gd).
## 0 = cualquiera. Con un nivel mayor la espada rebota hasta que compre la mejora correspondiente.
@export var required_cut_level := 0.0
@export_group("Partes que se desprenden")
## Altura (en el espacio del modelo) a la que queda el centro de cada parte caída.
@export var part_land_height := 0.2
@export var part_fly_distance := 0.9
@export var part_hop := 0.5
## Recurso extra que da cada parte al desprenderse (0 = ninguno).
@export var part_drop_amount := 0
@export_group("Apariencia")
## MeshInstance3D que reciben el color de hoja que reparte el forest_spawner (el primero da el material base).
@export var leaf_nodes: Array[NodePath] = [^"Model/Upper/Crown"]
## Colores propios de este tipo. Si está vacío se usan los "Leaf Colors" del Forest.
@export var tint_colors: Array[Color] = []
@export_group("Colocación")
## Al empezar, baja/sube el árbol hasta la altura del terreno. Útil si lo arrastrás a mano al nivel.
@export var snap_to_terrain := true
@export_group("Animación de caída")
@export var fall_time := 0.45
@export var wait_time := 1.0
@export var shrink_time := 0.35
@export_subgroup("Mitad de arriba")
@export var upper_fall_angle := 90.0
@export var upper_fall_distance := 0.6
@export var upper_land_height := 0.4   # altura del pivote al quedar en el suelo (≈ radio de la copa)
@export var upper_hop := 0.45          # cuánto salta antes de caer
@export_subgroup("Mitad de abajo (tocón)")
@export var lower_fall_angle := 90.0
@export var lower_fall_distance := 0.25
@export var lower_land_height := 0.17  # ≈ radio del tronco
@export var lower_hop := 0.1
@export_group("Recurso")
@export var drop_item: Resource        # un ItemData (por ejemplo wood.tres)
@export var drop_amount := 1
## Tope de objetos que caen por corte. Si la cantidad es mayor, se agrupan (cada objeto vale más de 1).
@export var max_drops := 6

const DROP_SCENE := preload("res://resource_drop.tscn")
const SPARK_SCENE := preload("res://hit_spark.tscn")

var health := 1.0
var is_cut := false

var _parts: Array[Node3D] = []
var _next_part := 0
var _shake_tween: Tween

@onready var model: Node3D = $Model
@onready var lower: Node3D = $Model/Lower
@onready var upper: Node3D = $Model/Upper
@onready var collision: CollisionShape3D = $CollisionShape3D
var lower_face: Node3D
var upper_face: Node3D


func _ready() -> void:
	health = max_health
	lower_face = get_node_or_null("Model/Lower/CutFace") as Node3D
	upper_face = get_node_or_null("Model/Upper/CutFace") as Node3D
	var parts_root := get_node_or_null("Model/Upper/Parts")
	if parts_root != null:
		for c in parts_root.get_children():
			var n := c as Node3D
			if n != null:
				_parts.append(n)
	if snap_to_terrain:
		var terrain = get_tree().get_first_node_in_group("terrain")
		if terrain != null:
			global_position.y = terrain.get_height_at(global_position)


# Lo llama forest_spawner al crear el árbol: tamaño, giro y material de hoja (compartido entre árboles).
func apply_look(tree_scale: float, yaw: float, leaf_material: Material) -> void:
	model.scale = Vector3.ONE * tree_scale
	model.rotation.y = yaw
	if leaf_material == null:
		return
	for path in leaf_nodes:
		var mi := get_node_or_null(path) as MeshInstance3D
		if mi != null:
			mi.material_override = leaf_material


# Crea una variante del material de hoja con otro color. El spawner arma una paleta chica
# y la reparte entre los árboles, así no hay un material distinto por árbol.
func make_leaf_material(color: Color) -> Material:
	for path in leaf_nodes:
		var mi := get_node_or_null(path) as MeshInstance3D
		if mi == null:
			continue
		var base := mi.get_active_material(0)
		if base == null:
			continue
		var mat := base.duplicate() as Material
		if mat is ShaderMaterial:
			(mat as ShaderMaterial).set_shader_parameter("albedo", color)
		elif mat is StandardMaterial3D:
			(mat as StandardMaterial3D).albedo_color = color
		return mat
	return null


# ¿Alcanza este nivel de corte para cortarlo? (lo consultan el jugador y el compañero antes de pegar)
func can_be_cut_by(level: float) -> bool:
	return level >= required_cut_level


# La espada rebotó: el árbol todavía no se puede cortar. Se sacude y salta una chispa.
func on_blocked_hit(dir_world: Vector3) -> void:
	if is_cut:
		return
	var d := model.global_transform.basis.inverse() * dir_world
	d.y = 0.0
	d = d.normalized() if d.length() > 0.001 else Vector3(0.0, 0.0, -1.0)
	_shake(d)
	var root := get_tree().current_scene
	if root == null:
		return
	var spark := SPARK_SCENE.instantiate() as Node3D
	root.add_child(spark)
	spark.global_position = global_position + Vector3(0.0, 0.55, 0.0) - dir_world.normalized() * 0.3
	get_tree().create_timer(1.0).timeout.connect(spark.queue_free)


# Corta el árbol de un golpe, sin importar su vida.
func cut(dir_world: Vector3) -> void:
	hit(dir_world, 1.0e9)


# Un golpe: resta daño. Devuelve true si el árbol quedó cortado.
# dir_world: dirección horizontal desde el jugador hacia el árbol.
func hit(dir_world: Vector3, damage: float = 1.0) -> bool:
	if is_cut:
		return true
	health -= damage
	var d := model.global_transform.basis.inverse() * dir_world
	d.y = 0.0
	d = d.normalized() if d.length() > 0.001 else Vector3(0.0, 0.0, -1.0)

	if health <= 0.001:
		_do_cut(d)
		return true
	_detach_ready_parts(d)
	_shake(d)
	return false


# Suelta el recurso al suelo: objetos visibles que el jugador recoge acercándose.
# El pop-up "+N" aparece recién al recogerlos (ver resource_drop.gd).
func _spawn_drops(amount: int, base_pos: Vector3 = Vector3.INF) -> void:
	if drop_item == null or amount <= 0:
		return
	var root := get_tree().current_scene
	if root == null:
		return
	var origin := global_position if base_pos == Vector3.INF else base_pos
	var n := mini(amount, maxi(max_drops, 1))
	var per: int = amount / n
	var extra: int = amount - per * n   # el resto se reparte en los primeros objetos
	for i in n:
		var d := DROP_SCENE.instantiate() as Node3D
		root.add_child(d)
		d.setup(drop_item, per + (1 if i < extra else 0), origin)


# ---------------------------------------------------------------- golpe sin cortar
func _detach_ready_parts(d: Vector3) -> void:
	var n := _parts.size()
	while _next_part < n:
		var threshold := max_health * (1.0 - float(_next_part + 1) / float(n + 1))
		if health > threshold + 0.001:
			break
		_detach_part(_parts[_next_part], d)
		_next_part += 1


func _detach_part(part: Node3D, d: Vector3) -> void:
	part.reparent(model)   # conserva su posición en el mundo y se independiza de la mitad de arriba
	if drop_item != null and part_drop_amount > 0:
		_spawn_drops(part_drop_amount, Vector3(part.global_position.x, global_position.y, part.global_position.z))

	var dir := d.rotated(Vector3.UP, randf_range(-0.7, 0.7))
	var start := part.position
	var end := Vector3(start.x + dir.x * part_fly_distance, part_land_height, start.z + dir.z * part_fly_distance)
	var peak := maxf(start.y, end.y) + part_hop

	var tw := part.create_tween().set_parallel(true)
	tw.tween_property(part, "position:x", end.x, fall_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(part, "position:z", end.z, fall_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(part, "position:y", peak, fall_time * 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(part, "position:y", end.y, fall_time * 0.6).from(peak).set_delay(fall_time * 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(part, "rotation", part.rotation + Vector3(randf_range(-1.5, 1.5), randf_range(-1.5, 1.5), randf_range(-1.5, 1.5)), fall_time)

	# en el suelo espera wait_time, se achica y desaparece
	var tw2 := part.create_tween()
	tw2.tween_interval(fall_time + wait_time)
	tw2.tween_property(part, "scale", Vector3.ONE * 0.001, shrink_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw2.tween_callback(part.queue_free)


func _shake(d: Vector3) -> void:
	if _shake_tween != null:
		_shake_tween.kill()
	var axis := Vector3.UP.cross(d).normalized()
	var amp := deg_to_rad(shake_degrees)
	_shake_tween = create_tween()
	_shake_tween.tween_method(func(t: float) -> void: upper.basis = Basis(axis, amp * sin(t * TAU * 2.0) * (1.0 - t)), 0.0, 1.0, 0.3)


# ---------------------------------------------------------------- corte final
func _do_cut(d: Vector3) -> void:
	is_cut = true
	remove_from_group("cuttable")
	_spawn_drops(drop_amount)
	collision.set_deferred("disabled", true)
	if _shake_tween != null:
		_shake_tween.kill()
	if lower_face != null:
		lower_face.visible = true
	if upper_face != null:
		upper_face.visible = true

	_fall(upper, d, upper_fall_angle, upper_fall_distance, upper_land_height, upper_hop)
	_fall(lower, -d, lower_fall_angle, lower_fall_distance, lower_land_height, lower_hop)

	var tw := create_tween()
	tw.tween_interval(fall_time + wait_time)
	tw.tween_callback(_shrink)


func _fall(piece: Node3D, dir: Vector3, angle_deg: float, dist: float, end_y: float, hop: float) -> void:
	var axis := Vector3.UP.cross(dir).normalized()
	var angle := deg_to_rad(angle_deg)
	var start := piece.position
	var peak := maxf(start.y, end_y) + hop

	var tw := piece.create_tween().set_parallel(true)
	# rotación: cae girando
	tw.tween_method(func(t: float) -> void: piece.basis = Basis(axis, angle * t), 0.0, 1.0, fall_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	# desplazamiento horizontal
	tw.tween_property(piece, "position:x", start.x + dir.x * dist, fall_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(piece, "position:z", start.z + dir.z * dist, fall_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# altura: sube un poco y cae al suelo
	tw.tween_property(piece, "position:y", peak, fall_time * 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(piece, "position:y", end_y, fall_time * 0.6).from(peak).set_delay(fall_time * 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _shrink() -> void:
	var tiny := Vector3.ONE * 0.001
	var tw := create_tween().set_parallel(true)
	tw.tween_property(lower, "scale", tiny, shrink_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(upper, "scale", tiny, shrink_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(queue_free)
