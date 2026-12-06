extends Control
## Dibuja el mapa: el terreno con niebla (hijo "Terrain") y encima los puntos de interés (hijo "Overlay").
## Recibe los datos de map_recorder.gd a través de Game.maps. Norte (-Z) arriba.

## Lado más largo del mapa en pantalla (px). La proporción es la del terreno.
@export var view_size := 480.0
## true = muestra los puntos de interés aunque todavía no se haya explorado ese lugar.
@export var show_undiscovered_pois := false
@export var label_font_size := 12

var _data: Dictionary = {}
var _fog: Image

@onready var terrain_rect: TextureRect = $Terrain
@onready var overlay: Control = $Overlay


func _ready() -> void:
	overlay.draw.connect(_draw_overlay)
	overlay.resized.connect(overlay.queue_redraw)


func show_map(data: Dictionary) -> void:
	_data = data
	_fog = data["fog"]
	var size: Vector2 = data["size"]
	custom_minimum_size = size * (view_size / maxf(size.x, size.y))
	terrain_rect.texture = ImageTexture.create_from_image(data["base"])
	(terrain_rect.material as ShaderMaterial).set_shader_parameter("fog_tex", ImageTexture.create_from_image(_fog))
	overlay.queue_redraw()


func _to_view(w: Vector2) -> Vector2:
	var o: Vector2 = _data["origin"]
	var s: Vector2 = _data["size"]
	return Vector2((w.x - o.x) / s.x + 0.5, (w.y - o.y) / s.y + 0.5) * overlay.size


func _revealed(w: Vector2) -> bool:
	var o: Vector2 = _data["origin"]
	var s: Vector2 = _data["size"]
	var last := float(_fog.get_width() - 1)
	var px := clampi(roundi(((w.x - o.x) / s.x + 0.5) * last), 0, _fog.get_width() - 1)
	var py := clampi(roundi(((w.y - o.y) / s.y + 0.5) * last), 0, _fog.get_height() - 1)
	return _fog.get_pixel(px, py).r > 0.5


# Rectángulo del mundo (tamaño en metros, rotado) convertido a polígono en pantalla, con un mínimo visible.
func _rect_poly(center: Vector2, size_m: Vector2, yaw: float, min_px: float) -> PackedVector2Array:
	var s: Vector2 = _data["size"]
	var ppm := Vector2(overlay.size.x / s.x, overlay.size.y / s.y)
	var half := Vector2(maxf(size_m.x * 0.5, min_px * 0.5 / ppm.x), maxf(size_m.y * 0.5, min_px * 0.5 / ppm.y))
	var pts := PackedVector2Array()
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var lx: float = corner.x * half.x
		var lz: float = corner.y * half.y
		var off := Vector2(lx * cos(yaw) + lz * sin(yaw), -lx * sin(yaw) + lz * cos(yaw))
		pts.append(center + Vector2(off.x * ppm.x, off.y * ppm.y))
	return pts


func _draw_overlay() -> void:
	var font := overlay.get_theme_default_font()
	overlay.draw_rect(Rect2(Vector2.ZERO, overlay.size), Color(0.92, 0.86, 0.7), false, 2.0)
	if _data.is_empty():
		return
	overlay.draw_string_outline(font, Vector2(overlay.size.x * 0.5 - 4.0, 16.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0))
	overlay.draw_string(font, Vector2(overlay.size.x * 0.5 - 4.0, 16.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1))

	for p in _data.get("pois", []):
		var wp: Vector2 = p["pos"]
		if not show_undiscovered_pois and not _revealed(wp):
			continue
		var c := _to_view(wp)
		var type: String = p["type"]
		var label: String = p["label"]
		var size_m: Vector2 = p["size"]
		var yaw: float = p["yaw"]
		var show_label := true

		match type:
			"building":
				var poly := _rect_poly(c, size_m, yaw, 10.0)
				overlay.draw_colored_polygon(poly, Color(0.86, 0.7, 0.45, 0.95))
				overlay.draw_polyline(poly + PackedVector2Array([poly[0]]), Color(0.25, 0.15, 0.08), 1.5)
			"bridge":
				var poly := _rect_poly(c, size_m, yaw, 8.0)
				overlay.draw_colored_polygon(poly, Color(0.62, 0.42, 0.22, 0.95))
				overlay.draw_polyline(poly + PackedVector2Array([poly[0]]), Color(0.2, 0.12, 0.06), 1.5)
			"gate":
				var poly := _rect_poly(c, size_m, yaw, 12.0)
				overlay.draw_colored_polygon(poly, Color(0.95, 0.82, 0.3, 0.95))
				overlay.draw_polyline(poly + PackedVector2Array([poly[0]]), Color(0.3, 0.22, 0.05), 1.5)
			"start":
				overlay.draw_circle(c, 7.0, Color(0.3, 0.85, 0.4))
				overlay.draw_arc(c, 7.0, 0.0, TAU, 20, Color(1, 1, 1), 2.0)
			"hard_tree":
				overlay.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(5, 0), c + Vector2(0, 6), c + Vector2(-5, 0)]), Color(0.3, 0.85, 0.95))
				show_label = false
			"pickup":
				var tex = p.get("icon")
				if tex is Texture2D:
					overlay.draw_texture_rect(tex, Rect2(c - Vector2(9, 9), Vector2(18, 18)), false)
				else:
					overlay.draw_circle(c, 5.0, Color(1, 1, 1))
			"puzzle":
				var poly := _rect_poly(c, size_m, yaw, 12.0)
				overlay.draw_colored_polygon(poly, Color(0.68, 0.5, 0.9, 0.9))
				overlay.draw_polyline(poly + PackedVector2Array([poly[0]]), Color(0.2, 0.1, 0.35), 1.5)
			_:
				overlay.draw_circle(c, 5.0, Color(1, 0.4, 0.4))

		if show_label:
			var at := c + Vector2(-60.0, 20.0)
			overlay.draw_string_outline(font, at, label, HORIZONTAL_ALIGNMENT_CENTER, 120.0, label_font_size, 4, Color(0, 0, 0))
			overlay.draw_string(font, at, label, HORIZONTAL_ALIGNMENT_CENTER, 120.0, label_font_size, Color(1, 1, 1))

