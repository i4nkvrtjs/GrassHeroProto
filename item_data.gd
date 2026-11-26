class_name ItemData
extends Resource
## Un tipo de recurso del juego (madera, piedra, etc.).
## Creá nuevos desde el Inspector: Nuevo recurso → ItemData, y guardalos como .tres.

@export var id: StringName = &"item"
@export var display_name := "Ítem"
@export var color := Color.WHITE
