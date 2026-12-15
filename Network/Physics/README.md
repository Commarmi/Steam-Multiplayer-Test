# Física de red y partidas (Godot 4.8)

En `Root3DGame.tscn` el nodo `PhysicsSync` busca los `NetworkRigidBody3D` de la escena. Para añadir un objeto fijo de mapa, adjunta `network_body.gd` a un RigidBody3D con colisión y pon un `persistent_id` único y estable. No añadas un segundo sincronizador del transform. `pushable` permite empujes; `persist` controla el disco. La plataforma no admite empujes. El registro no instancia escenas en otros peers.

El host calcula con Jolt. Los clientes envían solicitudes, no impulsos. El host comprueba la autoridad del personaje, proximidad, visibilidad y frecuencia. El personaje sigue teniendo movimiento local: esto no es una simulación antitrampas del jugador. Los clientes congelan el cuerpo e interpolan el destino. Estados de movimiento a 20 Hz (canal 1), secuencia por objeto, estado completo fiable al entrar y cada 2 s incluso en reposo. Si dejan de llegar controles el cliente vuelve a solicitar uno. Al migrar, se intenta retomar la última muestra disponible; no se transfieren otras secciones del disco.

## Objetos dinámicos (autoload ItemSpawner)

En la escena 3D, **C** crea un cubo naranja en la mano vacía si hay espacio libre. **E** recoge el cuerpo que estás mirando (hasta 3,6 m) o suelta el actual. Los objetos siguen la cámara mediante velocidad del cuerpo físico, sin atravesar intencionadamente obstáculos. La plataforma no es recogible. Solo el host crea IDs, procesa agarres y publica el estado; no se transfiere autoridad al jugador. Límite de 64 objetos dinámicos por mundo.

```gdscript
var escena = preload("res://Games/3D Shooter/Items/cube.tscn")
ItemSpawner.spawn(escena, true) # false para dejarlo libre delante del jugador
var objeto = ItemSpawner.held_item() # consulta posterior, la solicitud es asíncrona
```

Para otra escena, llama a `ItemSpawner.register_scene("mi_tipo", escena)` en todos los equipos antes de cargar el mapa (por ejemplo en `_ready` del autoload). No se aceptan rutas remotas. La raíz debe ser un NetworkRigidBody3D con hijo CollisionShape3D. `spawn` devuelve si se pudo solicitar la creación, no si el host la aprobó. El solicitante se identifica por el emisor de la RPC. Para borrar un objeto dinámico usa `ItemSpawner.despawn(objeto)` en el host. Cada mapa requiere `DynamicItems` (Node3D) antes de `PhysicsSync`. El catálogo del mundo y las manos se replican en cada control fiable; en disco se conserva el tipo y el estado físico pero no el agarre de una sesión anterior.

## Guardado

El host usa `user://saves/shooter_3d.sav`, no una partida por sala. Cambia `slot` antes de entrar al árbol para otro mundo. Se carga al entrar y se guarda cada 30 segundos y al salir de la escena. Un guardado anterior queda en `.bak`. Si no hay versión legible se bloquea la escritura; conserva los archivos antes de intentar repararlos. Se admiten valores planos de Godot (no nodos, recursos ni scripts), hasta 16 MiB por partida. El hash detecta corrupción, no autentica el archivo.

Ejemplo desde la raíz de la escena, sólo en el host, después de `_ready` de PhysicsSync:

```gdscript
var store = $PhysicsSync.store
if store != null:
    var items = store.section("inventories")
    items[str(steam_id)] = {"coins": 8, "slots": ["apple"]}
    store.put_section("inventories", items)
    $PhysicsSync.save_world() # opcional para guardar inmediatamente
```

La lectura devuelve una copia. Usar `put_section` tras modificarla. No usar `physics` para otras secciones. Esto no replica inventarios por red.

## Pruebas desde la raíz

Con Godot 4.8, tras `godot --headless --import`, ejecutar `godot --headless res://Tests/save_cycle.tscn`. Para la prueba local, abrir dos terminales, ejecutar `godot --headless res://Tests/physics_test.tscn -- host` y, al aparecer `READY HOST`, `godot --headless res://Tests/physics_test.tscn -- client`. Se puede añadir el mismo puerto detrás del rol. Usa ENet en localhost con un personaje de prueba, sin crear una sala Steam. Los slots de prueba son independientes.
