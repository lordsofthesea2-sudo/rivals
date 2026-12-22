# RivalsAimbot

Aimbot de un solo archivo para **Rivals** (Roblox), pensado para ejecutores tipo Synapse / Solara / Wave / Xeno. Usa `getgenv`, `hookmetamethod`, `hookfunction`, `firesignal`, `setthreadidentity`, `Drawing` y `writefile`/`readfile` cuando existen, y degrada solo si faltan.

- Script: `RivalsAimbot.lua` (autocontenido, sin librerias externas, sin `wait()`).
- Log en consola: solo al cargar, al detectar/usar un remote, al cambiar a fallback o si algo falla.

## Como ejecutar

1. Copia `RivalsAimbot.lua` y pegalo en tu ejecutor, o publicalo como raw y usa:

```lua
loadstring(game:HttpGet("https://TU-RAW-AQUI/RivalsAimbot.lua"))()
```

2. Al cargar imprime una linea `[RivalsAimbot] loaded v1.0.0 | hooks=... | silent=... | remote candidates=... | UI=...`.
3. La ventana aparece centrada (420x520). Arrastrala desde la barra superior.
4. Vuelve a ejecutar el script para recargar: descarga la instancia anterior (restaura hooks y destruye la UI) antes de montar la nueva.

API global en `getgenv().RivalsAimbot`: `Unload()`, `SaveConfig()`, `LoadConfig()`, `ResetConfig()`, `SetEnabled(bool)`, `SetSilent(bool)`, `Config`, `State`.

## Hotkeys (reconfigurables en Config > Keybinds)

| Accion | Tecla por defecto |
|---|---|
| Activar / desactivar aimbot | `RightShift` |
| Mostrar / ocultar UI | `RightControl` |
| Alternar Silent Aim / Camera Aim | `RightAlt` |
| Panic: desactivar todo, restaurar hooks y destruir UI | `End` |

En Keybinds: clic en la tecla, pulsa la nueva tecla; `Esc` cancela la captura.

## Interfaz

- `ScreenGui` `RivalsAimbotUI` en `gethui()` > `CoreGui` > `PlayerGui`, `ResetOnSpawn = false`, `IgnoreGuiInset = true`.
- Tema oscuro glass (`18, 18, 24`, transparencia 0.08), borde `UIStroke` con `UIGradient`, `UICorner` 12, sombras suaves, acento morado neon `170, 90, 255` (6 presets en Config).
- Barra superior: `RIVALS` / `AIMBOT`, pill `ON/OFF` con punto animado, `-` (minimiza a una barra compacta) y `X` (oculta la ventana; se reabre con la hotkey de UI).
- Tabs: **Aimbot**, **Visuals**, **Config**. Todos los controles usan `TweenService` 0.15 s en hover/click.
- Overlays en pantalla: `FOV Circle`, `Target Line`, `Target Box`. Usan `Drawing` si existe; si no, frames de GUI. Se ocultan al ocultar la UI si `Hide with UI` esta activo; el circulo sigue al slider `FOV` en vivo.
- Fuente: `Enum.Font.BuilderSans`, fallback `Enum.Font.Gotham`.

## Controles

### Aimbot

| Control | Que hace |
|---|---|
| `Enabled` | Interruptor maestro. |
| `Silent Aim` | ON: reescribe los argumentos del remote de disparo. OFF: Camera Aim (mueve la camara). |
| `Auto Fire` | Dispara automaticamente cuando el objetivo esta dentro de FOV, visible y (en camera mode) alineado a <= 0.5 grados. |
| `Visible Check` | Raycast camara -> objetivo; si hay pared u obstaculo, no lo elige ni dispara. Ignora tu personaje, partes del objetivo y efectos no colisionables. |
| `Team Check` | Ignora companeros de `Players.LocalPlayer.Team`. Si Teams no existe, todos los demas jugadores son objetivos validos. |
| `FOV` (10-600 px) | Radio en pixeles desde el centro de la pantalla (mira) para considerar objetivos. |
| `Head Chance` (0-100%) | Probabilidad por disparo de apuntar a cabeza/cuello en vez de torso. |
| `Smoothness` (1-10) | Velocidad de seguimiento de camara en Camera Aim. 1 = snappy, 10 = lento y suave (easing smoothstep por frame). En Silent Aim no se nota. |
| `Reaction` (0-250 ms) | Retardo antes de fijar un jugador nuevo como objetivo; evita cambios instantaneos de objetivo. |
| `Miss Chance` (0-20%) | Probabilidad por disparo de desviar la direccion 3-6 grados o no corregir el tiro. |
| `Fire Delay` (0.02-0.5 s) | Cadencia minima entre disparos. Si el `Tool` expone un cooldown mayor (atributos/valores `FireDelay`, `ShotDelay`, `FireCooldown`, `Cooldown`, `FireRate`, `FireInterval`), se respeta el mayor. |
| `Priority` | `Crosshair`: el mas cercano al centro de la mira. `Distance`: el mas cercano a la camara. |

### Visuals

| Control | Que hace |
|---|---|
| `FOV Circle` | Circulo en el centro de la pantalla con radio = `FOV`. |
| `Target Line` | Linea desde el centro de la mira al objetivo bloqueado. |
| `Target Box` | Caja 2D aproximada alrededor del objetivo (cabeza a pies proyectados). |
| `Hide with UI` | Oculta los overlays cuando la UI esta oculta/minimizada. |

### Config

| Control | Que hace |
|---|---|
| `Save` | Guarda en `getgenv().RivalsAimbotConfig` y, si `writefile` existe, en `RivalsAimbotConfig.json`. |
| `Load` | Lee `RivalsAimbotConfig.json` (si `readfile`/`isfile` existen) y si no `getgenv().RivalsAimbotConfig`; aplica y refresca la UI. |
| `Reset` | Vuelve a los valores por defecto. |
| Swatches de acento | 6 colores; actualizan UI y overlays al instante. |
| `Hitscan` / `Bullet Speed` | Modo de prediccion. Hitscan: `t = ping/2 + 0.01`. Proyectil: `t = distancia / Bullet Speed` (default 900 studs/s). |

## Head / body mix

Cada disparo llama a `chooseShotPoint`:

1. Se tira `math.random() * 100 < HeadChance`. Si `HeadChance = 0` nunca va a cabeza; con `100` siempre.
2. **Cabeza**: 86% de las veces usa `Head` con offset aleatorio en `[-0.12, 0.12]` studs por eje; 14% usa cuello/zona alta del torso (`UpperTorso` o `Torso`: `Y = tamano * 0.36` con jitter lateral).
3. **Cuerpo**: 35% `HumanoidRootPart` con jitter `[-0.35, 0.35]` / `[-0.4, 0.35]`; el resto `UpperTorso`/`Torso` con jitter `[-0.24, 0.24]`. Si no hay `UpperTorso` (R6), cae a `Torso` y luego a `HumanoidRootPart`.
4. **Nunca dos disparos al mismo punto**: si el nuevo punto queda a menos de 0.07 studs del anterior (`STATE.lastPoint`), se re-tira el jitter hasta 6 veces; si insiste, se desplaza en X.

Despues se aplica prediccion (`predictPoint`):

- Proyectil: `p + AssemblyLinearVelocity * (distancia / BulletSpeed)`.
- Hitscan: `p + AssemblyLinearVelocity * (ping/2 + 0.01)`, con ping leido de `Stats.Network.ServerStatsItem["Data Ping"]:GetValue()/1000`.

En Camera Aim el punto base se guarda (`STATE.camBase`) y la prediccion se recalcula cada frame con la camara actual; tras cada disparo se vuelve a tirar head/body/jitter. En Silent Aim se resuelve en cada llamada interceptada. Si `Miss Chance` sale elegida, se rota la direccion final 3-6 grados en un angulo aleatorio (`applyAngles`), y ese desvio tambien se hornea en `camMissYaw/camMissPitch` para que Camera Aim no lo corrija en el frame siguiente.

## Como funciona Silent Aim / descubrimiento del remote

Al iniciar, `scanForRemotes` recorre `ReplicatedStorage` (profundidad 3, presupuesto 600 nodos) y `workspace` (presupuesto 200), y registra:

- `RemoteEvent`, `RemoteFunction`, `UnreliableRemoteEvent`.
- Cuyo nombre contenga `fire`, `shoot`, `shot`, `bullet`, `weapon`, `attack`, `trigger`, `blast`, `projectile` o `gun`, y no contenga bloqueos como `reload`, `equip`, `sound`, `anim`, `effect`, `flash`, `muzzle`, `trail`, `skin`, `inventory`, `shop`, `screen`, `capture`, `photo`, `camera`, `emote`, `chat`, etc.
- Cada candidato se loguea una vez: `[RivalsAimbot] remote candidate: <ruta> (<origen>)`.

Hook:

- `hookmetamethod(game, "__namecall", ...)` intercepta `FireServer` e `InvokeServer` sin reemplazar metodos. Si el remote es de disparo (`isFireRemote`: esta en la lista descubierta, o su nombre matchea, o cuelga del `Tool` equipado y su nombre no esta bloqueado), se procesa.
- Si `hookmetamethod` no existe, se intenta `hookfunction` sobre `FireServer`/`InvokeServer` de cada candidato.
- `detectOrigin`: busca un `Vector3`/`CFrame` que parezca origen (cerca del personaje/camara); si no, usa la posicion de la camara.
- `rewriteAimArgs`: reemplaza en una copia de los argumentos:
  - `CFrame` de apuntado -> `CFrame.lookAt(pos, pos + aimDir)`.
  - Primer `Vector3` direccion (magnitud 0.85-1.15) -> `aimDir * magnitud`.
  - `Vector3` lejano (punto de impacto, magnitud > 1.5 y lejos del jugador) -> `aimPoint` predicho.
  - `Vector3` chico no unitario (< 0.85, no cero) -> `aimDir * magnitud`.
  - Los origenes tipo `muzzle`/camara cercanos y `Vector3.zero` no se tocan.
- Cada vez que se intercepta con exito por primera vez un remote se loguea: `[RivalsAimbot] firing remote used: <ruta> via FireServer`.
- Si un remote de disparo confirmado recibe 2+ llamadas sin ningun `Vector3`/`CFrame` (por ejemplo solo un boton/"hola"), se marca `silentSupported = false` y se pasa a Camera Aim, con una linea de log.

### Camera Aim (fallback y modo alternativo)

- Interpola `workspace.CurrentCamera.CFrame` por frame con `Lerp` + `aimAlpha(dt)` (smoothstep dependiente de `Smoothness`) hacia la direccion predicha, con micro-jitter de +/-0.09 grados.
- Dispara cuando el angulo entre `LookVector` y la direccion objetivo es <= 0.5 grados.
- `fireInput`: `VirtualInputManager:SendMouseButtonEvent` (down+up en x=8, mitad de pantalla, fuera de la ventana centrada), luego `mouse1click()` si existe, luego `firesignal(Tool.Activated)`, luego `Tool:Activate()`.

## Limitaciones

- **Validacion en servidor**: si Rivals valida en el servidor direccion, origen, cadencia, municion o posicion del cañon, el Silent Aim puede no aplicar total o parcialmente (el servidor corrige o rechaza el disparo). El script no puede saltarse validaciones del servidor; usa Camera Aim o configura `Hitscan`/`BulletSpeed` para que la prediccion coincida.
- **Remote desconocido o renombrado**: si el disparo no pasa por un `RemoteEvent`/`RemoteFunction` con nombre reconocible ni cuelga del `Tool`, no se detecta. Mira el log: si no hay `firing remote used`, activa Camera Aim y, si quieres, amplia `REMOTE_KEYWORDS` o anade el nombre exacto a `REMOTE_KEYWORDS` y su ruta a `STATE.discovered`.
- **Forma de argumentos distinta**: si el remote lleva la direccion dentro de una tabla/string o en un formato no contemplado, `rewriteAimArgs` devuelve `false` y se cae a Camera Aim tras el aviso en el log. Revisa los argumentos que recibe el remote para adaptar `rewriteAimArgs`.
- **Herramientas sin cooldown detectable**: `Fire Delay` es el unico limite; `isToolReloading` solo detecta recarga si el `Tool`/personaje/jugador expone atributos (`Reloading`, `IsReloading`, `Ammo`, etc.), valores `NumberValue`/`BoolValue` hijos con "reload"/"ammo", `Enabled = false` o un `Humanoid`/atributo que lo indique. Si el juego usa otra convencion, no se detecta y dispara igual (el servidor decidira).
- **FOV y resolucion**: el FOV esta en pixeles de viewport; en 4K el mismo valor cubre menos pantalla que en 1080p.
- **Ejecutores sin `Drawing`**: los overlays usan frames de GUI (mas costosos); sin `hookmetamethod`/`hookfunction` solo funciona Camera Aim; sin `writefile` la config persiste solo en `getgenv()`.
- **Viewport lejos del centro**: el click de `VirtualInputManager` va a `x = 8`, asumiendo la ventana del juego enfocada. Si tu layout lo impide, Auto Fire en Camera Aim puede no disparar.
- **Cambios de Rivals**: si cambian nombres de remotes, estructura del `Tool` o anaden cifrado/checksum a los argumentos, el silent aim dejara de aplicar; revisa el log y actualiza listas/rewrite.

## Calibracion natural

| Parametro | Valor discreto | Valor natural | Nota |
|---|---|---|---|
| `HeadChance` | 15-35% | 50-70% | 100% canta mucho. 55-65% con `Reaction 60-90 ms` y `Miss 3-5%` parece aim humano bueno. |
| `Smoothness` | 1-3 | 5-7 | 5-7 en Camera Aim; con Silent Aim da igual el movimiento de camara, pero `Smoothness` no cambia el hit. En camera aim 6+ con `FOV` 80-140. |
| `MissChance` | 0% | 3-6% | 3-5% es raro que falle y rompe la sensacion de "infalible". Con `Reaction` 60-120 ms y `FOV` 80-160. |
| `FireDelay` | 0.02-0.04 | 0.07-0.12 | Deja respirar entre rafagas; el juego suele tener su propio cooldown. |
| `Reaction` | 0-30 ms | 60-110 ms | 0 fija objetivo en el mismo frame; 60-110 ms simula tiempo de reaccion. |
| `BulletSpeed` / `Hitscan` | - | segun arma | Si las balas son instantaneas activa `Hitscan`; si son proyectil, mide con el arma y ajusta `BulletSpeed`. |

Rutina rapida para que se vea natural: `HeadChance 60`, `MissChance 4`, `Reaction 80 ms`, `Smoothness 6`, `FOV 120`, `FireDelay 0.09`. Prueba en un servidor privado o contra bots y sube/baja segun lo que veas en killcam/repeticiones.

## Log y solucion de problemas

- `[RivalsAimbot] loaded v1.0.0 | hooks=... | silent=... | remote candidates=... | UI=...`: resumen de arranque.
- `[RivalsAimbot] remote candidate: ...`: remotes con nombre de disparo encontrados en el escaneo.
- `[RivalsAimbot] firing remote used: ... via FireServer`: el remote realmente interceptado.
- `... carries no Vector3/CFrame aim arguments; falling back to camera aim`: el remote no trae vector/cframe; se pasa a camara.
- `... arguments could not be rewritten; falling back to camera aim`: la forma de argumentos no encaja con el rewrite.
- `[RivalsAimbot] no GUI parent available`: no hay `CoreGui`/`PlayerGui` accesible; la UI no se crea, el aimbot sigue funcionando sin ella.
- `[RivalsAimbot] hookmetamethod(__namecall) failed` / `hooking failed`: ejecutor sin hooks; solo Camera Aim.
- `[RivalsAimbot] render loop error`: primer error del loop (se registra una sola vez para no spamear).
- `[RivalsAimbot] unloaded, hooks restored, UI destroyed`: panic o recarga.

## Archivos

- `RivalsAimbot.lua`: script completo. Secciones: `SERVICES`, `CONFIG`, `STATE`, `UTILS`, `TARGETS`, `HUMANIZE`, `REMOTES`, `AIMBOT`, `UI`, `CONFIG IO`, `INIT`.
- `README.md`: este documento.