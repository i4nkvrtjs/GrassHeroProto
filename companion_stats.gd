class_name CompanionStats
extends Resource
## Estadísticas del compañero (castor). Editá companion_stats.tres desde el Inspector.
## En juego se trabaja sobre una copia en memoria (Game.companion_stats); las mejoras la modifican.
## Por defecto es peor que el jugador en todo.

@export_group("Movimiento")
@export var move_speed := 3.0

@export_group("Ataque")
## Daño por golpe (el jugador tiene 1.0).
@export var attack_damage := 0.5
## Largo de su espada en metros (el jugador tiene 0.73).
@export var attack_reach := 0.6
## Multiplicador de la velocidad de la animación de ataque (el jugador tiene 1.0).
@export var attack_speed := 0.6
## Pausa entre un ataque y el siguiente, en segundos.
@export var attack_cooldown := 0.8
## Nivel de corte del compañero (ver player_stats.gd). 0 = no puede cortar árboles duros.
@export var cut_level := 0.0

@export_group("Comportamiento")
## A qué distancia del jugador se queda cuando no tiene nada que cortar.
@export var follow_distance := 2.5
## Hasta dónde busca árboles alrededor suyo.
@export var search_radius := 7.0
## Máxima distancia al jugador a la que se aleja para cortar.
@export var leash_radius := 11.0
## Si queda más lejos que esto del jugador (o trabado), reaparece a su lado.
@export var teleport_distance := 18.0
## Si el jugador pasa este tiempo (segundos) sin cortar nada, el compañero deja de cortar y vuelve a su lado.
@export var work_timeout := 3.0
