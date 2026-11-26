extends StaticBody3D
## Árbol cortable. La forma vive en tree.tscn (editá meshes, materiales y tamaños ahí).
## Al cortarlo: se muestran las caras de corte, las dos mitades (Lower / Upper) caen,
## esperan wait_time segundos en el suelo y se achican hasta desaparecer.

@export_group("Animación de caída")
@export var fall_time := 0.45
@export var wait_time := 1.0
@export var shrink_time := 0.35
@export_subgroup("Mitad de arriba (copa)")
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

var is_cut := false

@onready var model: Node3D = $Model
@onready var lower: Node3D = $Model/Lower
@onready var upper: Node3D = $Model/Upper
@onready var crown: MeshInstance3D = $Model/Upper/Crown
@onready var lower_face: Node3D = $Model/Lower/CutFace
@onready var upper_face: Node3D = $Model/Upper/CutFace
@onready var collision: CollisionShape3D = $CollisionShape3D


# Lo llama forest_spawner al crear el árbol: tamaño, giro y material de la copa (compartido entre árboles).
func apply_look(tree_scale: float, yaw: float, leaf_material: Material) -> void:
	model.scale = Vector3.ONE * tree_scale
	model.rotation.y = yaw
	if leaf_material != null:
		crown.material_override = leaf_material


# Crea una variante del material de la copa con otro color. El spawner arma una paleta chica
# y la reparte entre los árboles, así no hay un material distinto por árbol.
func make_leaf_material(color: Color) -> Material:
	var base := crown.get_active_material(0)
	var mat := base.duplicate() as Material
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("albedo", color)
	elif mat is StandardMaterial3D:
		(mat as StandardMaterial3D).albedo_color = color
	return mat


# dir_world: dirección horizontal desde el jugador hacia el árbol.
func cut(dir_world: Vector3) -> void:
	if is_cut:
		return
	is_cut = true
	remove_from_group("cuttable")
	if drop_item != null:
		Inventory.add(drop_item, drop_amount)
	collision.set_deferred("disabled", true)
	lower_face.visible = true
	upper_face.visible = true

	var d := model.global_transform.basis.inverse() * dir_world
	d.y = 0.0
	d = d.normalized() if d.length() > 0.001 else Vector3(0.0, 0.0, -1.0)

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
