extends ProgressBar
## Barra de stamina. Se actualiza sola con Game.stamina_changed.

@onready var text: Label = $Text


func _ready() -> void:
	Game.stamina_changed.connect(_update)
	var maximum: float = Game.stats.max_stamina
	_update(Game.stamina, maximum)


func _update(current: float, maximum: float) -> void:
	max_value = maximum
	value = current
	text.text = "Stamina  %d / %d" % [int(ceil(current)), int(maximum)]
