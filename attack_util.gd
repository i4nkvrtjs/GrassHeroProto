extends RefCounted
## Utilidades de combate compartidas por el jugador y el compañero.
##
## Las paredes que bloquean los ataques (edificios, arco del pueblo) están en la capa de física 5
## (valor 16), además de la capa 1 que las hace sólidas. Un golpe no puede atravesarlas.

const BLOCKER_MASK := 16


# true si NO hay ninguna pared entre los dos puntos.
static func line_clear(from_node: Node3D, from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to, BLOCKER_MASK)
	return from_node.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
