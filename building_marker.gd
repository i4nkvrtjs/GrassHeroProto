@tool
extends Marker3D
## Marcador de edificio. Movelo y rotalo en el editor: el edificio aparece acá al empezar el juego
## (la puerta mira hacia el +Z local del marcador, la flecha azul) y baja solo hasta el terreno.
## En el editor muestra una caja naranja con el tamaño del edificio.
## Para que el terreno se aplane debajo, el nodo debe estar en el grupo "terrain_flatten".

@export var building_scene: PackedScene
## Diálogo del ítem de este edificio (un DialogueData .tres).
@export var dialogue: Resource
## Solo para la caja de vista previa en el editor.
@export var preview_size := Vector3(6.0, 3.4, 5.0)
@export_group("Terreno")
## Aplana el terreno debajo del edificio (a la altura del terreno en el centro del marcador).
@export var flatten_terrain := true
## Zona aplanada (x, z) en metros, centrada en el marcador y rotada con él.
@export var flatten_size := Vector2(7.6, 6.6)


func _ready() -> void:
	if Engine.is_editor_hint():
		_make_preview()
		return
	var terrain = get_tree().get_first_node_in_group("terrain")
	if terrain != null:
		global_position.y = terrain.get_height_at(global_position)
	if building_scene == null:
		return
	var b := building_scene.instantiate() as Node3D
	b.set("dialogue", dialogue)
	add_child(b)


func _make_preview() -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = preview_size
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.6, 0.2, 0.25)
	box.material = mat
	mi.mesh = box
	mi.position.y = preview_size.y * 0.5
	add_child(mi)   # sin "owner": solo se ve en el editor, no se guarda en la escena
