class_name DialogueData
extends Resource
## Un diálogo. Se edita sin tocar código, de dos maneras:
##  1) escribiendo el texto en "text" (Inspector), o
##  2) apuntando "text_file" a un archivo .txt (si está, tiene prioridad sobre "text").
##
## Formato: cada línea es una página del diálogo.
##   - Las líneas que empiezan con # cambian quién habla (valen hasta el próximo #).
##   - Las líneas vacías se ignoran.
##
## Ejemplo:
##   # Anciano
##   Hace años que nadie pasa por aquí.
##   # Tú
##   ¿Qué pasó con el pueblo?

## Quien habla hasta que aparezca la primera línea con #. Vacío = sin nombre.
@export var speaker := ""
@export_multiline var text := ""
@export_file("*.txt") var text_file := ""


func get_pages() -> Array:
	var source := text
	if text_file != "" and FileAccess.file_exists(text_file):
		source = FileAccess.get_file_as_string(text_file)
	var pages: Array = []
	var current := speaker
	for raw in source.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty():
			continue
		if line.begins_with("#"):
			current = line.substr(1).strip_edges()
			continue
		pages.append({"speaker": current, "text": line})
	return pages
