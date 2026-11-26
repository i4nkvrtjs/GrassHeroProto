extends Node
## Inventario global (autoload "Inventory", registrado en project.godot).
## Uso desde cualquier script:  Inventory.add(item_data, 3)   /   Inventory.get_amount(&"wood")

signal changed(item_id: StringName, amount: int)

var amounts: Dictionary = {}   # id -> cantidad
var names: Dictionary = {}     # id -> nombre para mostrar


func add(item: Resource, amount: int = 1) -> void:
	if item == null or amount <= 0:
		return
	var id: StringName = item.id
	amounts[id] = int(amounts.get(id, 0)) + amount
	names[id] = item.display_name
	changed.emit(id, amounts[id])


func get_amount(id: StringName) -> int:
	return int(amounts.get(id, 0))


# Texto tipo "Madera: 5    Piedra: 2" para el HUD.
func summary() -> String:
	if amounts.is_empty():
		return "-"
	var parts: Array[String] = []
	for id in amounts:
		parts.append("%s: %d" % [names.get(id, str(id)), amounts[id]])
	return "    ".join(parts)


# Gasta cantidad de un recurso. Devuelve false (sin gastar nada) si no alcanza.
func spend(id: StringName, amount: int) -> bool:
	if amount < 0 or get_amount(id) < amount:
		return false
	amounts[id] = get_amount(id) - amount
	changed.emit(id, amounts[id])
	return true
