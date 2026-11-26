extends StaticBody3D
## Pared invisible circular: impide salir del círculo. Se arma con cajas alrededor del radio.

@export var radius := 4.2
@export var segments := 32
@export var wall_height := 4.0
@export var thickness := 1.0


func _ready() -> void:
	var r := radius + thickness * 0.5
	var seg_w := TAU * r / float(segments) * 1.2
	for i in segments:
		var a := TAU * float(i) / float(segments)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(seg_w, wall_height, thickness)
		cs.shape = box
		cs.position = Vector3(sin(a) * r, wall_height * 0.5, cos(a) * r)
		cs.rotation.y = a
		add_child(cs)
