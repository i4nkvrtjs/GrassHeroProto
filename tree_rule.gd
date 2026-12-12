@tool
class_name TreeRule
extends Resource
## Regla para repartir un tipo de árbol en el mapa. Se agrega a la lista "extra_trees" del nodo Forest.
## Para un tipo nuevo: creá una escena de árbol (ver cuttable_tree.gd), creá un TreeRule (.tres),
## asignale la escena y la cantidad, y sumalo a "extra_trees".

@export var scene: PackedScene
## Cantidad de árboles de este tipo. Solo se usa si "density" es 0.
@export var count := 50
## Árboles por metro cuadrado. Con un valor mayor que 0 la cantidad acompaña al tamaño del área de cada Forest.
@export_range(0.0, 3.0, 0.01, "or_greater") var density := 0.0
## Separación mínima entre troncos para este tipo. 0 = usa la del Forest.
@export var spacing := 0.0
@export var scale_range := Vector2(0.9, 1.2)
## Pendiente máxima en grados. -1 = usa la del Forest.
@export var max_slope := -1.0
