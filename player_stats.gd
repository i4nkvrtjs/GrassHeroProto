class_name PlayerStats
extends Resource
## Estadísticas base del jugador. Editá player_stats.tres (doble clic en el FileSystem)
## y cambiás todo desde el Inspector. En el juego se accede con Game.stats.
## Las mejoras modifican una copia en memoria: este archivo nunca se pisa.

@export_group("Stamina")
## Stamina máxima. Con attack_cost = 1 equivale a la cantidad de ataques por salida.
@export var max_stamina := 20.0
## Stamina que consume cada ataque.
@export var attack_cost := 1.0

@export_group("Espada")
## Largo del haz: distancia del pivote de la espada a la punta (hoja, estela y zona de golpe).
@export var attack_reach := 0.73
## Multiplicador de velocidad de la animación de ataque.
@export var attack_speed := 1.0

@export_group("Ataque especial")
## Mantener apretado el ataque este tiempo (segundos) dispara el ataque especial en cono.
@export var special_enabled := true
@export var special_hold_time := 0.8
@export var special_cost := 5.0
## Largo del cono en metros y apertura total en grados. El haz visual tiene este mismo tamaño.
@export var special_range := 2.6
@export var special_angle := 100.0

@export_group("Movimiento")
@export var move_speed := 4.6
