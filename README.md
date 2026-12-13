# Grass Hero

# Documentación de sistemas, diseño y arte

*Godot 4.4 · renderer Compatibility · actualizado el 27/11/2026*

## 0. Secciones

- **Sección 1**: visión general de todos los sistemas (para todo el equipo).
- **Sección 2**: guía del **Game Designer**. Cómo armar un nivel completo y colocar cada elemento sin tocar código.
- **Sección 3**: guía del **Artista**. Cómo reemplazar cada modelo, con detalle de los árboles y sus partes que se desprenden.
- **Sección 4**: referencia técnica (grupos, capas de colisión, estructura de nodos, pendientes).

## 1. Visión general de los sistemas

### 1.1 El bucle de juego

1. El jugador aparece en el bosque (`main.tscn`) con la **stamina llena** (20 ataques).
2. Corta árboles con la espada. Cada árbol cortado da **madera**.
3. Cada ataque gasta stamina. Cuando llega a 0, después del último ataque hay un **fundido a negro** y se pasa al **campamento** (`camp.tscn`).
4. En el campamento gasta la madera en **mejoras** (resistencia, alcance, daño).
5. En el punto **"Pasar la noche"** vuelve al bosque con la stamina llena (según el nuevo máximo).

El bosque se regenera igual cada vez, porque la semilla del `Forest` es fija.

### 1.2 Escenas principales

- `main.tscn`: luz, cámaras, jugador, HUD. Carga el nivel que se indique en su campo `Level Scene`.
- `level_01.tscn`: el nivel de ejemplo (terreno, agua, edificios, árboles, punto de inicio).
- `camp.tscn`: el campamento.
- `player.tscn`: el jugador. `tree.tscn` y `tree_big.tscn`: los árboles. `building.tscn`: el edificio.
- Escenas de interfaz: `stamina_bar.tscn`, `dialogue_box.tscn`, `upgrade_panel.tscn`, `upgrade_row.tscn`.
- Otras: `campfire.tscn` (fuego), `sword_trail.tscn` (estela de la espada), `game.tscn` (autoload con el fundido).

### 1.3 Autoloads (siempre disponibles)

- **`Game`** (`game.tscn`): estadísticas actuales del jugador, stamina, niveles de mejora comprados, cambio de escena con fundido, control de carga, registro de controles y qué cámara está activa.
- **`Inventory`**: cantidades de cada recurso. Avisa cuando cambian.
- **`Dialogue`** (`dialogue_box.tscn`): el aviso "E: ..." y la caja de diálogo.

### 1.4 Controles

- **Mover**: WASD, flechas o stick izquierdo.
- **Atacar**: Espacio, J, clic izquierdo, botón X/A del joystick. **Mantener** el botón = ataque especial.
- **Interactuar**: E (botón Y del joystick). Sirve para diálogos, mejoras y pasar la noche.
- **C**: alterna entre la cámara orbital y la isométrica.
- **Rueda del mouse**: zoom de la cámara orbital.
- **F2**: activa o desactiva las sombras (útil si baja el rendimiento).
- **Esc**: cierra el juego en el bosque; en el campamento cierra el panel de mejoras.

### 1.5 Combate

**Ataque normal.** Se toca el botón y la espada sale **al soltarlo**. Es un tajo horizontal que golpea todo lo que la hoja barre. La zona de golpe coincide con la estela: el largo es `attack_reach` (0.73 m) y el arco es el recorrido de la hoja durante el tajo. Cada árbol recibe **un solo golpe por tajo**. La espada se ve chica en reposo y crece al alcance completo solo mientras ataca.

**Ataque especial.** Se mantiene el botón `special_hold_time` segundos (0.8 s):

- Mientras se mantiene aparece en el suelo un **cono** que crece con la carga y la espada se alarga. El jugador se mueve a media velocidad.
- Cuando está **listo**, el cono parpadea dorado. Si no alcanza la stamina, se pone **rojo**.
- Se ejecuta **solo al soltar**. Golpea todo lo que esté dentro del cono (2.6 m de largo, 100° de apertura), cuesta 5 de stamina y pega con el doble de daño.
- Si se suelta antes de tiempo, o sin stamina suficiente, sale el ataque normal.
- También **rompe las cajas de puzzle**, que reaparecen en su posición inicial. Romper cajas no gasta stamina, pero hay que tener la necesaria para cargarlo.

**Puzzles de cajas (`sokoban_puzzle.tscn`).** Empiezan con el tablero lleno de pasto y sin cajas. Al cortar todo el pasto aparecen las cajas, y desde entonces el pasto no vuelve a crecer en esa partida. Dentro de un puzzle activado, el alcance de la espada es siempre `Puzzle Reach` (1.0), sin importar las mejoras.

**Daño y vida.** Cada golpe resta `attack_damage` (1.0) a la vida del árbol. Un árbol de vida 1 cae de un golpe; uno de vida 3 necesita tres, salvo que se mejore el daño.

**Stamina.** Máximo 20, cada ataque normal cuesta 1. La barra está abajo a la izquierda del bosque. Al quedar sin stamina para un ataque normal, se va al campamento después del último golpe.

### 1.6 Estadísticas del jugador (`player_stats.tres`)

Es el único lugar donde se balancea el combate. Se abre con doble clic en el FileSystem y se edita desde el Inspector. En juego se trabaja sobre una copia en memoria: el archivo nunca se pisa.

- **Stamina**: `max_stamina` 20 · `attack_cost` 1.
- **Espada**: `attack_reach` 0.73 (m) · `attack_speed` 1.0 (multiplica la animación) · `attack_damage` 1.0.
- **Ataque especial**: `special_enabled` sí · `special_hold_time` 0.8 s · `special_cost` 5 · `special_range` 2.6 m · `special_angle` 100° · `special_damage_multiplier` 2.0.
- **Movimiento**: `move_speed` 4.6.

El cono visual del ataque especial se genera con `special_range` y `special_angle`, así que siempre coincide con la zona de golpe.

### 1.7 Recursos, inventario y mejoras

- **Recursos**: cada tipo es un `ItemData` (`id`, `display_name`, `color`). Hoy existe `wood.tres` ("Madera").
- **Drop**: al cortarse, cada árbol suma su recurso directo al inventario (sin objetos en el suelo). El HUD lo muestra en la línea "Recursos".
- **Mejoras**: cada una es un `UpgradeData` (`.tres`). Las tres actuales se pagan con madera:
  - **Resistencia** (`upgrade_stamina.tres`): `max_stamina` +5 por nivel, 10 niveles, costo base 5, crecimiento ×1.4.
  - **Alcance de la espada** (`upgrade_reach.tres`): `attack_reach` +0.15 por nivel, 8 niveles, costo base 5, ×1.5.
  - **Filo de la espada** (`upgrade_damage.tres`): `attack_damage` +0.5 por nivel, 6 niveles, costo base 6, ×1.5.
- **Costo del nivel N** = base × crecimiento^N, redondeado hacia arriba (N = nivel ya comprado).
- Las mejoras se aplican al instante: la espada cambia de tamaño en el campamento apenas se compra.

### 1.8 Cámaras

- **Orbital** (activa por defecto): el mouse gira alrededor del jugador (el cursor queda capturado), la rueda hace zoom (3 a 18 m, 9 por defecto), inclinación entre -80° y -8°. No se mete dentro de las lomas. Si algo se interpone entre la cámara y el jugador, se abre un **agujero circular** (radio 1.3 m) con punteado.
- **Isométrica**: ángulo fijo de 45° de giro y -42° de inclinación, campo de visión 32, distancia 15. Es la cámara original.
- La tecla **C** alterna y el juego recuerda la elección al ir y volver del campamento.

### 1.9 El mundo del bosque

Todo vive en el nivel (`level_01.tscn`) y se diseña desde el editor:

- **Terreno** con alturas y pendientes, generado desde una imagen en escala de grises.
- **Agua**: un plano celeste sobre el que no se puede caminar.
- **Edificios**: se colocan con marcadores. Se puede entrar, el techo se desvanece y las paredes del lado de la cámara bajan. Adentro hay un cofre que dispara un diálogo.
- **Árboles**: se reparten solos (cantidad, separación y tipos configurables) o se colocan a mano. Solo nacen en terreno plano.
- **PlayerStart**: el punto donde aparece el jugador.

### 1.10 Diálogos

Cada diálogo es un recurso `DialogueData` con texto plano. Se edita sin código, ya sea en el Inspector o en un archivo `.txt`. La caja muestra el texto letra por letra; E avanza (y completa la línea si todavía se está escribiendo). El jugador no se mueve mientras dura.

### 1.11 Campamento

Un **círculo de luz de 4 m de radio** que flota en el vacío negro. Una **pared invisible** justo en el borde impide salir: la oscuridad actúa de pared. Dentro del haz, a los lados del fuego, hay dos puntos de interacción: **"E: Mejoras"** (abre el panel) y **"E: Pasar la noche"** (vuelve al bosque). El jugador no puede atacar en el campamento.

### 1.12 Fundido y carga

La pantalla arranca en negro y se aclara recién cuando el bosque terminó de armarse (terreno, edificios y árboles), así no se ve cómo aparecen. Lo mismo ocurre al volver del campamento. Duración del fundido: `fade_time` = 0.6 s en `game.tscn`.

### 1.13 Rendimiento (MacBook Pro 2013, Intel Iris)

- Renderer **Compatibility** (OpenGL) y `allow_hidpi` desactivado (se renderiza a 1280×720, más liviano que la resolución Retina).
- Los árboles se crean de a 300 por frame, y el chequeo de separación usa una grilla (3000 árboles con separación 0.6 sin problema).
- La espada busca árboles con una consulta de física acotada, no recorre todos.
- Si baja el rendimiento: **F2** apaga las sombras, o bajar `Count` del `Forest`.

## 2. Guía del Game Designer

### 2.1 Reglas&#32;

- **Nunca hace falta tocar un archivo `.gd`.** Todo se hace con escenas, el Inspector y recursos `.tres`.
- Los niveles se diseñan en su propia escena (`level_01.tscn`). `main.tscn` solo sirve para elegir cuál nivel se carga.
- Para probar: abrir `main.tscn` . Esc cierra el juego.
- Hay cosas que se ven en el editor mientras se diseña (el terreno, el agua, una caja naranja donde irá cada edificio). Los edificios y el bosque aparecen al ejecutar.
- **No cambiar el orden de los nodos de `Level`**: `Terrain` primero, `Forest` al final.

### 2.2 Anatomía de un nivel

Abrir `level_01.tscn`. Esta es su estructura:

- **Level** (raíz)
  - **Terrain**: el terreno (mapa de alturas).
  - **Water**: un rectángulo de agua. Se pueden agregar más.
  - **PlayerStart**: donde aparece el jugador.
  - **Buildings**: contiene un marcador por edificio (`Building1`, `Building2`, `Building3`).
  - **Forest**: reparte los árboles automáticamente dentro de su área. Puede haber varios.
  - **Trees**: contiene árboles colocados a mano (hoy, `BigTreeDemo`).

### 2.3 Crear un nivel nuevo

1. En el FileSystem, clic derecho sobre `level_01.tscn` → **Duplicar** → llamarlo `level_02.tscn`.
2. Duplicar también la imagen `level_01_heightmap.png` (`level_02_heightmap.png`), y los diálogos que quieras cambiar (`dialogue_house1.tres`, etc.). Si no, los dos niveles comparten esos archivos y editar uno cambia el otro.
3. Abrir `level_02.tscn`, seleccionar `Terrain` y en **Heightmap** asignar la imagen nueva.
4. Editar el nivel con las secciones siguientes.
5. Abrir `main.tscn`, seleccionar el nodo raíz `Main` y arrastrar `level_02.tscn` al campo **Level Scene** del Inspector.
6. F5 para probar. Para volver al nivel anterior, volver a arrastrar el otro.

### 2.4 Terreno

Seleccionar `Terrain`. Campos del Inspector:

- **Heightmap**: imagen en escala de grises. **Negro = altura 0, blanco = Height Scale metros.**
- **Size**: tamaño del mundo en metros (56 × 56).
- **Height Scale**: altura del blanco puro (6 m).
- **Material**: el aspecto del suelo (ver sección 3.6).
- **Flatten Blend**: cuántos metros tarda en fundirse el aplanado bajo cada edificio (2.5).
- **Wall Height**: altura de las paredes invisibles del borde del mapa.
- **Rebuild**: marcar para reconstruir el terreno (se desmarca solo).

**Cómo diseñar el relieve.**

- Abrir la imagen en cualquier programa de pintura (GIMP, Krita, Photoshop...), pintar con pinceles suaves (más claro = más alto) y guardar sobre el mismo archivo. Al volver a Godot se reimporta y el terreno se reconstruye solo; si no, marcar **Rebuild**.
- Tamaño recomendado: 1 píxel cada 0.5 m, o sea **113 × 113 px para 56 m**. Más píxeles dan más detalle pero tardan más en cargar (256 × 256 ≈ 65 mil vértices).
- La imagen es de 8 bits: 256 niveles de altura. Con 6 m de escala son pasos de unos 2.4 cm.
- **Pendientes.** El jugador sube hasta 50°. Los árboles solo nacen en pendientes de hasta **14°**. El suelo se pinta color roca donde la pendiente supera ese límite, así se ve de un vistazo dónde habrá árboles.
- **Lagos**: pintar una depresión oscura (ver 2.5).
- **No hace falta aplanar** a mano donde irán los edificios: se aplana solo.
- Si cambiás **Size**, ajustar también el área de los `Forest` (ver 2.9) y el tamaño de las aguas. Las paredes del borde acompañan el tamaño.

### 2.5 Agua

El agua es un plano celeste con un volumen sólido invisible: **no se puede caminar sobre ella**.

- **Agregar**: seleccionar `Water` y duplicar (**Ctrl+D**). Mover con el gizmo.
- **Posición Y** = nivel de la superficie. **Size** = rectángulo en x, z (14 × 14). Se puede **rotar** en Y.
- **Color**: el celeste.
- **Wall Height** (2.5 m): altura del muro invisible sobre la superficie. Si la orilla queda más de 2.5 m por encima del agua, subirlo para que no se pueda cruzar.
- **Shore Margin** (0.4 m): distancia extra sin árboles alrededor.
- **Cómo hacer un lago**: pintar una depresión oscura en el mapa de alturas y poner un `Water` encima, con la superficie por debajo de las orillas. En el nivel de ejemplo el lago está centrado en (20, -14) y el agua está a Y = 0.7 con tamaño 14 × 14.
- El rectángulo es **sólido en toda su extensión**, aunque el terreno de adentro sea alto. Ajustar el tamaño al lago.
- Los árboles no nacen dentro del rectángulo.

### 2.6 Punto de inicio del jugador

- Mover el nodo `PlayerStart` (un `Marker3D`) con el gizmo. Solo importan X y Z: el jugador aparece a la altura del terreno.
- Alrededor se deja una zona **sin árboles** (`Clear Radius` del `Forest`, 2.5 m).
- Ponerlo en terreno plano y lejos del agua. Debe haber un solo `PlayerStart`.

### 2.7 Edificios

Cada edificio se coloca con un **marcador** (`Marker3D`) dentro de `Buildings`.

- **Agregar**: seleccionar `Building1` → **Ctrl+D**. Duplicar conserva todos los ajustes, incluido el grupo `terrain_flatten` que necesita para aplanar el terreno. No hay límite de cantidad.
- **Mover y rotar** con el gizmo. En el editor se ve una **caja naranja** con el tamaño del edificio, y la **flecha azul (eje Z)** indica hacia dónde mira la **puerta**.
- Al ejecutar, el edificio aparece en el marcador, baja solo hasta la altura del terreno y **el terreno se aplana debajo**.
- Después de mover edificios en el editor, marcar **Rebuild** en `Terrain` para ver el aplanado.

Campos del marcador:

- **Building Scene**: la escena del edificio (`building.tscn`). Para variantes, asignar otra.
- **Dialogue**: el diálogo del cofre de ese edificio (ver 2.8). Si queda vacío, el cofre no hace nada.
- **Flatten Terrain** y **Flatten Size** (7.6 × 6.6 m): zona que se aplana, centrada en el marcador y rotada con él.
- **Preview Size**: solo la caja naranja del editor.

Qué hace el edificio al jugar:

- Al entrar el jugador, el **techo se desvanece** y las **paredes del lado de la cámara bajan**, así se ve el interior. Al salir vuelve todo.
- Adentro hay un **cofre**: al pararse encima aparece "E: Examinar" y se abre el diálogo.
- Los árboles **no nacen dentro ni frente a la puerta** (1.5 m libres), pero sí rodean el edificio.
- No superponer edificios entre sí ni con el agua.

### 2.8 Diálogos

**Crear uno.** En el FileSystem: clic derecho → **Nuevo recurso** → `DialogueData` → guardar como `.tres`. O duplicar uno existente (`dialogue_house1.tres`).

**Campos:**

- **Speaker**: quién habla antes de la primera línea con `#`. Vacío = sin nombre.
- **Text**: el texto, en un cuadro multilínea.
- **Text File**: opcional. Un `.txt` (UTF-8) en lugar del campo Text. Si está, tiene prioridad.

**Formato (cada línea es una página):**

- Una línea que empieza con `#` **cambia quién habla** hasta el próximo `#`.
- Las líneas vacías se ignoran.
- Cada línea de texto es una página de la caja. Mejor que no pasen de unos 160 caracteres.

Ejemplo:

```
# Anciano
Hace años que nadie pasa por aquí.
# Tú
¿Qué pasó con el pueblo?
```

**Asignarlo.** Seleccionar el marcador del edificio (`Building1`...) y arrastrar el `.tres` al campo **Dialogue**. Cada edificio puede tener el suyo. Ejemplos incluidos: `dialogue_house1.tres`, `dialogue_house2.tres` y `dialogue_house3.tres` (este usa `dialogues/casa_3.txt`).

### 2.9 Árboles

Hay tres formas de ubicarlos, que se combinan.

**A) Bosque automático (`Forest`).** Un nivel puede tener varios, cada uno con su área, sus plantas y su distribución.

**Crear un bosque nuevo:**

1. En el FileSystem, duplicar `forest.tscn` con otro nombre (por ejemplo `forest_denso.tscn`), abrirlo y configurarlo.
2. Arrastrarlo al nivel y ubicarlo con el gizmo. Se puede mover y girar, pero **no escalar**: agrandaría también los árboles.
3. Los cambios que se hagan en el Inspector desde el nivel valen solo para esa copia. Los que se hagan en el archivo valen para todos los niveles que lo usen.

**Límites en el editor.** Cada bosque muestra un **cerco de color** apoyado en el terreno y un cartel con su nombre, sus medidas y la cantidad máxima de plantas. Se actualizan solos y no aparecen en el juego. **Limits Color** cambia el color (conviene uno por bosque) y **Show Limits** los oculta. Las plantas aparecen recién al ejecutar.

**Orden.** Los bosques se arman de arriba hacia abajo en el árbol de nodos, y cada uno respeta lo que plantaron los anteriores. Si se superponen, **poner arriba los chicos o especiales** y abajo el que rellena.

**Área:**

- **Area Shape**: `Rectangulo`, `Elipse` o `Dibujada`.
- **Area Size**: ancho (X) y largo (Z) en metros, centrados en el nodo.
- **Dibujada**: al elegirla se crea un hijo `Contorno` (`Path3D`). Seleccionarlo y mover sus puntos en la vista 3D, o agregar más con las herramientas de curva de la barra superior. Solo importan X y Z, y el contorno no debe cruzarse a sí mismo.
- Si se duplica con Ctrl+D un bosque dibujado, los dos comparten la curva: en `Contorno` → **Curve**, elegir **Hacer único** antes de editarla.

**Árboles:**

- **Tree Scene**: la planta base.
- **Density**: plantas por m². Es lo más cómodo, porque la cantidad acompaña al tamaño del área. Con 0 se usa **Count** (cantidad fija).
- Ambas son un objetivo, no una garantía: si falta lugar, habrá menos.
- **Scale Range**: variación de tamaño del modelo (la colisión no cambia).

**Distribución:**

- **Random Seed**: cambiarla da otra distribución. Dos copias del mismo bosque con la misma semilla reparten igual.
- **Min Spacing**: separación mínima entre troncos. Limita cuántas plantas entran.
- **Edge Softness**: metros en los que el bosque se va raleando hacia el borde (0 = borde neto).
- **Clumping** (0 a 1) y **Clump Size**: forman manchas densas separadas por claros, y su tamaño aproximado en metros.
- Edge Softness y Clumping quitan plantas, así que habrá menos que las del cartel.

**Dónde pueden nacer:** **Clear Radius** (zona libre alrededor de `PlayerStart`), **Max Slope Degrees** (pendiente máxima) y **Building Margin** (margen alrededor de los edificios).

**Otros:** **Leaf Colors** y **Shades Per Color** (paleta de verdes) y **Spawn Batch** (árboles por frame).

**B) Otros tipos de árbol (lista `Extra Trees`).** Cada tipo es una regla `TreeRule` (`.tres`):

1. Clic derecho en el FileSystem → **Nuevo recurso** → `TreeRule`.
2. Completar: **Scene** (la escena del árbol), **Count** (cuántos) o **Density** (cuántos por m²), **Spacing** (separación; 0 = usa la del Forest), **Scale Range**, **Max Slope** (-1 = usa la del Forest).
3. En el `Forest`, agregar la regla a **Extra Trees** (agregar elemento y arrastrar el `.tres`).

El ejemplo es `tree_rule_big.tres`: 200 árboles grandes con separación 0.7. Los tipos extra se reparten **antes** que el árbol base, así los grandes encuentran lugar.

**C) A mano.** Arrastrar una escena de árbol (`tree.tscn`, `tree_big.tscn`, o una propia) al nodo `Trees` y moverla. Al ejecutar se ajusta sola a la altura del terreno (**Snap To Terrain**), y el bosque automático no pone árboles encima. En el ejemplo, `BigTreeDemo` está en (4.5, 0, 3).

**Tipos incluidos:**

- `tree.tscn`: tronco y copa esférica. **1 golpe**, da **1 madera**.
- `tree_big.tscn`: más grande, **3 golpes** (vida 3), da **3 madera**. Con cada golpe que no lo corta se sacude y se desprende una parte del follaje.

**Variantes sin modelo nuevo.** Duplicar un árbol y cambiar en el Inspector: **Max Health** (golpes que aguanta), **Drop Item** y **Drop Amount** (qué recurso da y cuántos), y los tiempos de caída.

### 2.10 Recursos, mejoras y balance

- **Nuevo recurso** (por ejemplo piedra): clic derecho → Nuevo recurso → `ItemData`. Completar `id`, `display_name`, `color`. Para que un árbol lo dé, arrastrarlo al campo **Drop Item** de la escena del árbol.
- **Nueva mejora**:
  1. Crear un `UpgradeData` (`.tres`) y completar: `id`, `display_name`, `stat`, `amount_per_level`, `max_level` (0 = sin límite), `base_cost`, `cost_growth` y `cost_item` (el recurso con el que se paga).
  2. Abrir `upgrade_panel.tscn`, seleccionar el nodo raíz y agregar el `.tres` a la lista **Upgrades**.
  3. `stat` debe ser **exactamente** una de: `max_stamina`, `attack_cost`, `attack_reach`, `attack_speed`, `attack_damage`, `special_hold_time`, `special_cost`, `special_range`, `special_angle`, `special_damage_multiplier`, `move_speed`.
- El panel tiene alto fijo: con muchas mejoras habrá que ajustarlo (tarea de UI, ver 3.9).
- Para balancear el combate, editar `player_stats.tres` (sección 1.6).

### 2.11 Campamento

Abrir `camp.tscn`. Para agrandar o achicar el círculo hay que mantener coherentes **cuatro valores**:

- **LightBeam**: radio del cilindro de luz (4.0).
- **BeamLight**: `spot_angle` (34°). El radio de luz en el suelo es la altura (6 m) × tan(ángulo): 6 × tan(34°) ≈ 4.0.
- **DarknessWall**: `radius` (4.2). Debe ser un poco mayor que el de la luz.
- **Ground**: el disco del suelo (radio 5.4), apenas más grande que la pared.

Los puntos **UpgradePoint** (0, 0, 2.4) y **RestPoint** (0, 0, -2.4) se pueden mover o duplicar (Ctrl+D). El campo **Prompt Text** de cada uno es lo que dice el cartel. Mantenerlos dentro de la luz (a menos de \~3.3 m del centro).

### 2.12 Checklist para entregar un nivel

- Hay un solo `PlayerStart`, en terreno plano y lejos del agua.
- `Terrain` tiene su mapa de alturas y se ve bien en el editor (Rebuild si hace falta).
- Cada edificio tiene su diálogo asignado y ninguno se superpone con otro ni con el agua.
- Los límites de cada `Forest` (el cerco de color del editor) cubren las zonas que corresponden.
- `Main` apunta a este nivel en **Level Scene**.

### 2.13 Problemas frecuentes

- **No aparece el terreno**: la imagen todavía no se importó, o falta **Rebuild**.
- **Un edificio flota o está enterrado**: marcar Rebuild; el marcador debe estar en el grupo `terrain_flatten` (si lo creaste desde cero, agregarlo en el panel Nodo → Grupos).
- **Hay pocos árboles**: poco terreno plano, `Max Slope Degrees` muy bajo, o `Min Spacing` muy alto.
- **El cofre no abre diálogo**: el marcador no tiene **Dialogue** asignado.
- **Árboles dentro del agua**: el rectángulo de `Water` no cubre todo el lago.
- **La pantalla tarda en aclararse**: el `Forest` está armando el bosque; bajar `Count`.

## 3. Guía del Artista

### 3.1 Convenciones generales

- **Unidades**: 1 unidad de Godot = 1 metro. Eje Y hacia arriba. El **frente** de cualquier modelo mira hacia **-Z**. El origen (pivote) va en los pies o en la base (Y = 0).
- **Tamaños de referencia**: el jugador es una cápsula de 0.5 m de diámetro y 0.9 m de alto. Árbol base ≈ 1.15 m, árbol grande ≈ 1.7 m. Edificio: planta de 6 × 5 m, paredes de 2.2 m, cumbrera del techo a \~3.4 m.
- **Formato recomendado**: `.glb` (glTF binario). Guardado dentro de la carpeta del proyecto, Godot lo importa solo. Se arrastra a la escena y se instancia como un nodo más. Para cambiar sus materiales dentro de Godot: clic derecho sobre el nodo → **Editable Children**, o asignar un material en Surface Material Override.
- **No renombrar nodos** de las escenas (`Visual`, `SwordPivot`, `Blade`, `Lower`, `Upper`, `Parts`, `Pivot`, `Roof`, etc.): el código los busca por nombre. Mallas, materiales, posiciones y tamaños se pueden cambiar libremente.
- **Presupuesto orientativo** (MacBook Pro 2013, Intel Iris; no medido): jugador ≤ 2000 triángulos, árbol base ≤ 300, árbol grande ≤ 600, edificio ≤ 3000. Pocas texturas y chicas, sin transparencias reales (usar el shader cutout). Muchos objetos iguales está bien; muchos materiales distintos, no. Hay \~3000 árboles en el mapa pero se ven unas decenas a la vez.

### 3.2 El material de árboles y edificios (`cutout.gdshader`)

Todos los árboles y edificios usan un `ShaderMaterial` con `cutout.gdshader`. Parámetros (Inspector → Shader Parameters):

- **Albedo**: el color.
- **Roughness**: 1.0 por defecto.
- **Opacity**: 1.0; con menos se desvanece con un punteado. Lo usa el techo.
- **Cutout Softness**: suavidad del borde del agujero de la cámara.

Qué hace: (1) color plano; (2) abre un **agujero circular** para ver al jugador cuando la cámara orbital lo tiene detrás del objeto; (3) desvanece con punteado.

**Limitación**: solo color plano, no admite texturas. Si el arte las necesita, pedir a programación que agregue un parámetro de textura al shader. Mientras tanto se puede usar un `StandardMaterial3D` con textura, pero ese objeto **no se vuelve transparente** al interponerse y, si es el techo, no se desvanece.

**Crear el material**: en el `MeshInstance3D` → Material Override → Nuevo `ShaderMaterial` → Shader: cargar `cutout.gdshader` → ajustar Albedo. También se puede duplicar uno existente de la escena. Las variables globales del shader las maneja la cámara orbital: no tocarlas.

### 3.3 Jugador (`player.tscn`)

Estructura:

- **Player** (`CharacterBody3D`)
  - `CollisionShape3D`: cápsula de radio 0.25 y alto 0.9, a 0.45 de altura.
  - **Visual**: rota para mirar hacia donde camina. Todo lo visible va acá.
	- **Model**: el cuerpo. Hoy tiene `Body` (cápsula naranja) y `Front` (bloque oscuro que marca el frente).
	- **SwordPivot**: pivote de la espada en la mano derecha, en (0.38, 0.45, 0). Contiene `Blade`, `Guard`, `Handle`, `TrailBase`, `TrailTip` y `Trail`.
	- **SpecialBeam** y **ChargePreview**: los haces del ataque especial.
  - `AnimationPlayer`: animación `attack`.

**Cambiar el modelo del personaje:**

1. Abrir `player.tscn`.
2. En `Visual/Model`, borrar u ocultar `Body` y `Front`.
3. Arrastrar el `.glb` como hijo de `Visual/Model`.
4. Alinear: pies en Y = 0, frente hacia -Z (el bloque `Front` actual muestra la dirección) y escala de \~0.9 m de alto.
5. Mover `Visual/SwordPivot` hasta la mano del nuevo modelo. Mantener su rotación de reposo (-70°, -8°, 0°) o ajustarla.
6. Revisar la cápsula de colisión: si el modelo es mucho más grande o más chico, ajustar `CollisionShape3D`. Afecta la jugabilidad (choques con árboles y paredes).

El modelo puede traer su propio esqueleto, pero **hoy no hay animación de caminata**: solo un saltito vertical de `Visual` al moverse. Animar la caminata requiere programación. Mantener los nombres `Visual`, `SwordPivot`, `Blade`, `TrailTip`, `SpecialBeam`, `ChargePreview` y `AnimationPlayer`.

**La espada:**

- Apunta hacia -Z desde `SwordPivot`. `Blade` es un `BoxMesh` de 0.07 × 0.025 × 0.62 centrado en z = -0.42; `Guard` está en z = -0.1 y `Handle` en z = 0. En reposo la espada está rotada (-70°, -8°, 0°): apunta adelante y abajo.
- `Guard` y `Handle` se pueden reemplazar libremente por modelos.
- **Largo de la hoja**: el script **estira `Blade` en Z**. En reposo mide el 30 % y crece al alcance completo (`attack_reach`, 0.73 m) solo durante el ataque. **Hoy eso funciona solo si `Blade` es un `BoxMesh`.** Con una hoja modelada, la hoja quedaría de tamaño fijo; para que crezca, pedir a programación que lea el largo desde la malla.
- `TrailTip` se ubica solo en la punta (z = -alcance). `TrailBase` está en z = -0.15.

**Estela (`sword_trail.tscn`):** cinta curva entre `TrailBase` y `TrailTip`, visible solo durante el tajo. Parámetros del nodo `Trail`: **Color** (blanco, alfa 0.75), **Base Alpha** (0.15: opacidad del borde de la base respecto de la punta), **Lifetime** (0.2 s), **Subdivisions** (3) y **Max Points** (24). El material (`StandardMaterial3D` sin sombreado, con alfa y a doble cara) se edita en `sword_trail.tscn`. La cinta usa color por vértice para el degradé y no tiene UVs: no admite texturas sin cambios de programación.

**Haces del ataque especial:**

- `SpecialBeam` (el haz que se ve al soltar) y `ChargePreview` (el cono que aparece mientras se carga) son un **abanico generado por código** con el tamaño exacto del cono de golpe (largo `special_range`, apertura `special_angle`). **No se reemplazan por modelos**: perderían la coincidencia con la zona de golpe.
- Sí se editan sus **materiales** (Material Override). Ambos son `StandardMaterial3D` sin sombreado, con alfa y color por vértice. `SpecialBeam` usa mezcla aditiva y su transparencia se anima (se desvanece en 0.35 s). Al `ChargePreview` el script le cambia el color según el estado: blanco creciente mientras carga, dorado parpadeante cuando está listo, rojo si no alcanza la stamina. Si se cambia el material, mantener `StandardMaterial3D` con **Vertex Color Use As Albedo** activado.

**Animación de ataque (AnimationPlayer → `attack`, 0.4 s):**

- **Rotación de `SwordPivot`**: reposo → preparación (0°, -110°, 0°) a los 0.09 s → centro (0°, 0°, 0°) a los 0.16 s → fin del tajo (0°, +100°, 0°) a los 0.23 s → reposo a los 0.4 s.
- **`Trail:emitting`**: se prende a los 0.09 s y se apaga a los 0.24 s.
- **Llamadas a `_begin_slash` (0.09 s) y `_end_slash` (0.24 s)**: delimitan el tajo.
- **`sword_extension`** (largo de la hoja): de 0 a 1 en 0.06 s, se mantiene hasta 0.26 s y vuelve a 0 a los 0.4 s.
- **Cuidado**: el golpe se calcula con la rotación en Y de `SwordPivot` entre `_begin_slash` y `_end_slash`. Cambiar el arco (-110° a +100°) cambia el área que corta, y mover las llamadas cambia cuándo corta. Al retocar tiempos, mantener alineados la estela, las llamadas y la rotación.

### 3.4 Árboles (`tree.tscn`, `tree_big.tscn`)

**Estructura:**

- **Tree** (`StaticBody3D`, script `cuttable_tree.gd`, grupo `cuttable`, capa de colisión 1 + 2)
  - `CollisionShape3D`: cilindro del tronco.
  - **Model**: se escala (0.8 a 1.25) y rota al azar al crearse el árbol.
	- **Lower**: mitad de abajo (tocón). Contiene `Trunk` y `CutFace` (oculta).
	- **Upper**: mitad de arriba. **Su origen está a la altura del corte.** Contiene `Trunk`, `Crown` (copa), `CutFace` (oculta) y, opcional, `Parts` con `Part1`, `Part2`...

**Cómo se corta:** `Upper` sale despedida alejándose del jugador y cae girando 90°; `Lower` cae hacia el otro lado. Aparecen las caras de corte (`CutFace`), esperan 1 s en el suelo y se achican en 0.35 s. Los golpes que no cortan sacuden la mitad de arriba y sueltan partes.

**Medidas de referencia** (metros, antes del escalado aleatorio):

- **Árbol base**: tronco inferior de radio 0.17 → 0.155 y alto 0.25. Corte a Y = 0.25. Tronco superior de radio 0.155 → 0.13 y alto 0.45. Copa esférica de radio 0.4 con centro a Y = 0.75. Altura total 1.15. Colisión: cilindro de radio 0.19 y alto 0.6.
- **Árbol grande**: tronco inferior de radio 0.28 → 0.25 y alto 0.35. Corte a Y = 0.35. Tronco superior de radio 0.25 → 0.20 y alto 0.55. Copa de radio 0.5 con centro a Y = 1.2. Dos partes esféricas de radio 0.3. Altura total 1.7. Colisión: radio 0.3 y alto 0.8.

**Reglas para modelar:**

1. **`Lower`**: origen en la base del árbol (el suelo). Contiene el tronco desde Y = 0 hasta la altura de corte.
2. **`Upper`**: su origen va **a la altura del corte**, en el centro del tronco. Todo lo que sube desde ahí (tronco superior, copa, partes) cuelga de `Upper`. También es el pivote del sacudón.
3. **El corte es horizontal** y las dos mitades deben **coincidir en el corte** (mismo radio) para que no se vea un escalón. Conviene que caiga en el tronco, por debajo de la copa.
4. **`CutFace`** (opcional): disco muy fino de color madera clara, con radio un poco menor que el tronco en el corte. Empieza **oculto** (Visible apagado) y se muestra al cortar. Uno en `Lower`, a la altura del corte, y otro en `Upper`, en su origen.
5. **Colisión**: `CollisionShape3D` solo del tronco, no de la copa. Es lo que bloquea al jugador y lo que detecta la espada. No cambiar la capa de colisión (3 = mundo + árboles).
6. **No colgar mallas directo de `Model`**: todo va dentro de `Lower` o `Upper`.
7. **Altura total** del orden del jugador (0.9 m) o algo mayor.

**Partes que se desprenden (`Upper/Parts`):**

- Cada hijo de `Parts` (un `MeshInstance3D`, o un `Node3D` con varias mallas) es **una parte**. Se desprenden **en el orden de los hijos** y puede haber tantas como se quiera.
- El árbol reparte su vida entre las partes. Con **Max Health 3** y 2 partes: el golpe 1 suelta `Part1`, el golpe 2 suelta `Part2` y el golpe 3 corta el árbol. Con más partes que golpes, un golpe puede soltar varias a la vez. Las que queden cuando se corta caen junto con la mitad de arriba.
- **El origen de la parte es su centro.** Al caer se apoya con su centro a **Part Land Height** sobre el suelo (0.2 por defecto, 0.3 en el árbol grande): ponerlo cerca del radio de la parte para que no quede hundida ni flotando.
- Ubicarlas **pegadas a la copa o a las ramas**, dentro de `Upper`: se mueven con ella hasta desprenderse.
- Al desprenderse salen despedidas **alejándose del jugador** (con una desviación al azar de unos ±40°), **giran al azar** hasta 1.5 radianes por eje, caen en 0.45 s, esperan 1 s y se achican en 0.35 s. **Tienen que verse bien en cualquier orientación.**
- Ajustes del Inspector (grupo "Partes que se desprenden"): **Part Land Height**, **Part Fly Distance** (0.9 m de recorrido), **Part Hop** (0.5 m de salto) y **Part Drop Amount** (recurso extra por parte; 0 por defecto).
- Un golpe que no corta también hace que el árbol se **sacuda** (**Shake Degrees**, 6°) rotando `Upper` alrededor de su origen. Por eso ese origen debe estar bien ubicado.

**Color de la copa (`Leaf Nodes`):**

- El bosque reparte una **paleta** de verdes (4 colores × 3 brillos) entre los árboles. Los nodos de la lista **Leaf Nodes** reciben ese color (por ejemplo, la copa y las partes).
- El **primer nodo** de la lista aporta el material base y debe ser un `MeshInstance3D` con un material que tenga parámetro de color (el `ShaderMaterial` cutout con `albedo`, o un `StandardMaterial3D`).
- Si un árbol tiene colores fijos (por ejemplo, uno otoñal), **vaciar la lista**.

**Parámetros de la caída (grupo "Animación de caída"):**

- **Upper Land Height**: altura del pivote de la mitad de arriba al quedar en el suelo. Usar aproximadamente el **radio de la copa** (0.4 en el base, 0.5 en el grande).
- **Lower Land Height**: lo mismo para el tocón, aproximadamente el **radio del tronco** (0.17 y 0.28).
- **Upper Fall Distance** (0.6), **Upper Hop** (0.45), **Lower Fall Distance** (0.25), **Fall Time** (0.45 s), **Wait Time** (1 s) y **Shrink Time** (0.35 s).
- Si se cambian las medidas del modelo y no se ajustan los *Land Height*, la mitad de arriba o el tocón quedan hundidos en el suelo o flotando.

**Paso a paso para un árbol nuevo:**

1. Duplicar `tree_big.tscn` (varios golpes, con partes) o `tree.tscn` (un golpe, sin partes) desde el FileSystem y renombrar la copia.
2. Abrir la copia. En `Lower`, `Upper` y `Parts`, reemplazar las mallas de ejemplo por las propias (arrastrar el `.glb` como hijo o cambiar la malla en el Inspector).
3. Ubicar el origen de `Upper` a la altura del corte y reposicionar sus hijos.
4. Asignar materiales con `cutout.gdshader` (3.2).
5. Ajustar la colisión del tronco.
6. Crear o ubicar las `CutFace` (ocultas).
7. Ordenar los hijos de `Parts` y poner el origen de cada uno en su centro.
8. Completar **Leaf Nodes** con las rutas de la copa y las partes.
9. Ajustar **Max Health**, **Drop Item** / **Drop Amount** y los *Land Height*.
10. Probar: arrastrar el árbol al nodo `Trees` de `level_01.tscn`, F5 y cortarlo. Revisar que las mitades y las partes apoyen bien en el suelo.
11. Para que aparezca en el bosque, pedir al game designer que cree un `TreeRule` (sección 2.9).

**Si el modelo viene en una sola pieza:** cortarlo en el programa 3D (Blender, Maya...) en dos mallas con el corte horizontal y cerrar ambas caras con una tapa. Exportar las mallas por separado, con el origen de la inferior en la base y el de la superior en el corte. Las partes se exportan como objetos aparte, con su origen en el centro.

**Lo que los árboles no tienen hoy:** animación por huesos, partículas ni sonidos. Todo el movimiento de la caída lo hace el código sobre las mallas.

### 3.5 Edificios (`building.tscn`)

**Estructura:**

- **Building** (`Node3D`)
  - **Floor**: piso solo visual (5.8 × 0.04 × 4.8 m).
  - **Walls**: `WallN`, `WallW`, `WallE`, `WallSL` y `WallSR` (cada una un `StaticBody3D`). Cada pared tiene un hijo `Pivot` (`Node3D` a nivel del suelo) con el `Mesh` adentro, y un `Shape` (colisión) al lado.
  - **Roof**: techo en prisma (6.8 × 1.2 × 5.8 m, a Y = 2.8).
  - **Interior**: `Area3D` (caja de 5.6 × 2 × 4.6 m) que detecta al jugador adentro.
  - **Item**: `Area3D` con colisión esférica (radio 0.9) y el cofre `Chest` (0.6 × 0.36 × 0.4 m).

**Medidas:** planta de 6 × 5 m centrada; paredes de 2.2 m de alto y 0.2 m de espesor; **puerta de 1.6 m de ancho** en la pared sur (+Z), entre `WallSL` y `WallSR`; cumbrera del techo a lo largo del eje Z.

**Reemplazar los modelos:**

- **Paredes**: reemplazar el `Mesh` de cada pared por la malla propia, manteniendo los nombres `Pivot`, `Mesh` y `Shape`. El **`Pivot` debe quedar a nivel del suelo y la malla subir desde Y = 0**: cuando el jugador entra, el script **baja la escala en Y del `Pivot`** (al 12 %) en las paredes que dan hacia la cámara, y la pared se aplasta contra el piso. Ajustar el `Shape` a la nueva pared: la colisión no baja.
- **Qué paredes bajan**: depende de dónde está cada nodo de pared respecto del centro del edificio (el eje dominante decide si es norte, sur, este u oeste). Mantener cada pared en su borde.
- **Techo**: `Roof` debe seguir siendo **un solo `MeshInstance3D` con un `ShaderMaterial` cutout**, porque el script lo desvanece animando el parámetro `opacity`. Cada edificio usa una copia propia del material. Si el techo son varias mallas, avisar a programación.
- **Piso, cofre e `Interior`**: libres. `Interior` define "estar adentro": ajustarlo si cambia la planta.
- **Cambiar el tamaño de la planta**: además de las mallas, ajustar **Footprint** del nodo `Building` (zona sin árboles), `Interior`, y en cada marcador del nivel **Flatten Size** y **Preview Size**.
- Todos los edificios comparten `building.tscn`: un cambio afecta a todos. Para variantes, duplicarla y asignarla en el campo **Building Scene** del marcador.
- La **puerta mira a +Z**.

### 3.6 Terreno y suelo

- El **material del suelo** (`ground.gdshader`) se edita en `Terrain` → Material → Shader Parameters: **Color A** y **Color B** (manchas de pasto), **Rock Color** (zonas en pendiente), **Rock Start** (0.03) y **Rock End** (0.12). Estos dos son los umbrales de pendiente donde empieza y termina la roca (pendiente = 1 − normal.y; 0.03 equivale a unos 14°, el límite de los árboles). El suelo no usa texturas.
- Se puede asignar otro material propio en **Material**. El terreno tiene UVs de 0 a 1 sobre todo el mapa: una textura repetida requeriría que programación escale las UVs.
- El **mapa de alturas** se pinta como se explicó en 2.4.
- La malla del terreno no proyecta sombras (decisión de rendimiento).

### 3.7 Agua

Un plano liso sin sombreado cuyo único dato visual es el **color** (campo **Color** del nodo `Water`, celeste por defecto). Si el arte quiere un material propio (animado, transparente, etc.), pedirlo a programación, porque el plano se genera desde el script.

### 3.8 Campamento y fuego

- **`campfire.tscn`**: `Logs` (tres troncos cilíndricos), `Flame` (dos conos sin sombreado: `Outer` naranja e `Inner` amarillo), `Light` (`OmniLight3D` cálida) y `Sparks` (chispas, 14 partículas).
- El script hace **parpadear** la luz y escala `Flame` en vertical. Se puede reemplazar el modelo del fuego manteniendo los nodos **`Flame`** y **`Light`** (el script los busca por nombre). El parpadeo se ajusta con **Flicker Speed** y **Flicker Amount**.
- **`camp.tscn`**: `LightBeam` (cilindro aditivo translúcido que forma el haz), `Ground` (disco de suelo, verde oscuro) y las **runas** de interacción (dorada = mejoras, azul = pasar la noche), que son discos planos sin sombreado y se pueden reemplazar por modelos.

### 3.9 Interfaz

- **Barra de stamina** (`stamina_bar.tscn`): un `ProgressBar` con dos `StyleBoxFlat` (fondo y relleno) y un `Label`. Colores, bordes y esquinas se editan desde el Inspector.
- **Caja de diálogo** (`dialogue_box.tscn`): `Prompt` (el aviso "E: ...") y `Box` con `Speaker`, `Text` y `Hint`.
- **Panel de mejoras** (`upgrade_panel.tscn`) y **fila** (`upgrade_row.tscn`): cada fila tiene nombre, costo y botón. El panel tiene alto fijo (360 px): con más mejoras hay que agrandarlo o agregar scroll.
- **Estilo global**: crear un `Theme` con fuentes y estilos y asignarlo a las raíces de estas escenas. No renombrar los nodos de UI.
- El texto de depuración (`Info`, arriba a la izquierda del bosque) es provisorio.

### 3.10 Luz, cielo y cámaras

- En `main.tscn`: **Sun** (`DirectionalLight3D`, energía 1.15, sombras con 26 m de alcance) y **WorldEnvironment** (fondo celeste y luz ambiente). Se retocan colores y energía.
- En `camp.tscn`: ambiente casi negro, **Moon** apenas visible, la luz del haz (**BeamLight**) y la luz del fuego.
- Las cámaras (`Camera`, la isométrica, y `OrbitCamera`) se ajustan desde el Inspector (campo de visión, distancias).

## 4. Referencia técnica

### 4.1 Grupos de nodos

- `player`: el jugador (lo usan las zonas y los diálogos).
- `terrain`: el nodo `Terrain`.
- `water`: cada nodo `Water`.
- `tree_exclusion`: nodos donde no nacen árboles (agua y edificios).
- `terrain_flatten`: marcadores que aplanan el terreno (edificios).
- `player_start`: el punto de inicio.
- `cuttable`: cada árbol cortable (sale del grupo al cortarse).

### 4.2 Capas de colisión

- **Bit 1 (valor 1)**: mundo (suelo, paredes, jugador, árboles, edificios).
- **Bit 2 (valor 2)**: **árboles**. La espada solo consulta esta capa; los árboles están en 3 (1 + 2).
- **Bit 3 (valor 4)**: **terreno**. La cámara orbital lo usa para no meterse en las lomas; el terreno está en 5 (1 + 4).

### 4.3 Variables globales de shader

`cutout_camera_pos`, `cutout_target_pos` y `cutout_radius`, definidas en Project Settings → Shader Globals y actualizadas por la cámara orbital. Con radio 0 el efecto está apagado (cámara isométrica y campamento).

### 4.4 Nodos de `main.tscn`

`Main` → `WorldEnvironment`, `Sun`, `Player` (instancia de `player.tscn`), `Camera` (isométrica), `OrbitCamera` y `HUD` (`Info`, `StaminaBar`). Al empezar se agrega el **nivel** (`Level Scene`) como hijo.

### 4.5 Nodos de `camp.tscn`

`Camp` → `WorldEnvironment`, `Moon`, `Ground`, `DarknessWall`, `Campfire`, `LightBeam`, `BeamLight`, `UpgradePoint`, `RestPoint`, `Player`, `Camera` y `HUD` (`Info`, `Prompt`, `UpgradePanel`).

### 4.6 Pendientes y límites conocidos

- Sin sonido, sin guardado de partida y sin enemigos.
- El bosque se regenera igual cada vez (semilla fija); cambiar **Random Seed** para variarlo.
- Árboles y edificios usan color plano (sin texturas) hasta ampliar `cutout.gdshader`.
- La hoja de la espada solo crece si es un `BoxMesh`.
- Los controles se registran por código en `Game`. Se pueden mover al Input Map de Godot usando las mismas acciones: `move_left`, `move_right`, `move_up`, `move_down`, `attack`, `interact`, `toggle_camera`.
