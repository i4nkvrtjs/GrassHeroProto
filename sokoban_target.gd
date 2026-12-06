extends Node3D
## Meta de un puzzle: se enciende (verde) cuando hay una caja quieta sobre ella.
## El puzzle se resuelve cuando todas sus metas están encendidas.
## Colocá metas arrastrando sokoban_target.tscn dentro de un SokobanPuzzle.

## Distancia máxima (m) entre el centro de la caja y el de la meta para que cuente.
@export var radius := 0.55
@export var color_off := Color(1.0, 0.82, 0.3)
@export var color_on := Color(0.4, 1.0, 0.5)

var lit := false

var _mat: StandardMaterial3D

@onready var plate: MeshInstance3D = $Plate


func _ready() -> void:
	add_to_group("sokoban_target")
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = color_off
	plate.material_override = _mat
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain != null:
		global_position.y = terrain.get_height_at(global_position) + 0.03


func set_lit(on: bool) -> void:
	lit = on
	_mat.albedo_color = color_on if on else color_off
