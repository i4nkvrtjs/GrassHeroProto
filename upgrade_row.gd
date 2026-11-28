extends HBoxContainer
## Una fila del panel de mejoras: nombre, valor actual → siguiente, costo y botón.

var upgrade: Resource

@onready var info: Label = $Info
@onready var cost: Label = $Cost
@onready var buy: Button = $Buy


func setup(u: Resource) -> void:
	upgrade = u
	buy.pressed.connect(_on_buy_pressed)
	refresh()


func _on_buy_pressed() -> void:
	Game.buy_upgrade(upgrade)


func refresh() -> void:
	var lvl := Game.get_level(upgrade)
	var max_level: int = upgrade.max_level
	var amount: float = upgrade.amount_per_level
	var stat: StringName = upgrade.stat
	var current: float = Game.stats_for(upgrade).get(stat)
	var level_text := "nv. %d" % lvl
	if max_level > 0:
		level_text += " / %d" % max_level

	if Game.is_maxed(upgrade):
		info.text = "%s  (%s)\n%s" % [upgrade.display_name, level_text, _fmt(current)]
		cost.text = "MAX"
		buy.disabled = true
	else:
		info.text = "%s  (%s)\n%s → %s" % [upgrade.display_name, level_text, _fmt(current), _fmt(current + amount)]
		cost.text = "%d %s" % [Game.get_cost(upgrade), upgrade.cost_item.display_name]
		buy.disabled = not Game.can_afford(upgrade)


func _fmt(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return "%.2f" % v
