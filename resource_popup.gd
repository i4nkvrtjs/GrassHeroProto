extends Node3D
## Aviso flotante "+N" con el icono del recurso. Aparece donde se obtuvo, sube y se desvanece.
## Lo crea cuttable_tree.gd al entregar un recurso: se le llama setup(item, cantidad) justo después de ubicarlo.

@export var rise := 0.9            # cuánto sube (m)
@export var duration := 1.0        # duración total (s)
@export var fade_delay := 0.45     # cuándo empieza a desvanecerse (s)

@onready var icon: Sprite3D = $Icon
@onready var amount: Label3D = $Amount


func setup(item: Resource, count: int) -> void:
	amount.text = "+%d" % count
	var tex = null
	if item != null:
		tex = item.get("icon")
	if tex is Texture2D:
		icon.texture = tex
		icon.visible = true
	else:
		icon.visible = false      # recurso sin icono: solo el número
		amount.position.x = 0.0

	var start_y := global_position.y
	scale = Vector3.ONE * 0.6
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", Vector3.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position:y", start_y + rise, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(icon, "modulate:a", 0.0, duration - fade_delay).set_delay(fade_delay)
	tw.tween_property(amount, "modulate:a", 0.0, duration - fade_delay).set_delay(fade_delay)
	tw.chain().tween_callback(queue_free)
