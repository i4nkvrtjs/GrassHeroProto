class_name ItemData
extends Resource
## Un tipo de recurso del juego (madera, piedra, etc.).
## Creá nuevos desde el Inspector: Nuevo recurso → ItemData, y guardalos como .tres.

@export var id: StringName = &"item"
@export var display_name := "Ítem"
@export var color := Color.WHITE
## Icono que se muestra en el pop-up "+N" al obtener el recurso (idealmente cuadrado, 32 × 32 o más).
@export var icon: Texture2D
## true = consumible instantáneo: al recogerlo NO va al inventario, recupera stamina al instante.
## Si la stamina está llena, queda en el suelo esperando (no se desperdicia).
@export var consumable := false
## Stamina que recupera cada unidad del consumible.
@export var stamina_restore := 5.0
