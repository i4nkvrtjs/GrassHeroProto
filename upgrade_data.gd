class_name UpgradeData
extends Resource
## Una mejora comprable en el campamento. Creá nuevas como .tres (Nuevo recurso → UpgradeData)
## y agregalas a la lista "upgrades" de upgrade_panel.tscn.

@export var id: StringName = &"upgrade"
@export var display_name := "Mejora"
## Nombre de la propiedad de PlayerStats que modifica (ej: max_stamina, attack_reach, move_speed).
@export var stat: StringName = &"max_stamina"
## A quién modifica: el jugador (Game.stats) o el compañero (Game.companion_stats).
@export_enum("player", "companion") var target: String = "player"
@export var amount_per_level := 1.0
## 0 = sin límite de niveles.
@export var max_level := 5
@export var base_cost := 5
## Costo del nivel N = base_cost * cost_growth^N, redondeado hacia arriba.
@export var cost_growth := 1.4
## Recurso con el que se paga (un ItemData, por ejemplo wood.tres).
@export var cost_item: Resource
