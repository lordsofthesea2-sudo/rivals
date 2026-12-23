# RivalsAimbot v2.0.0

Aimbot + **FOV circle** + **ESP** para **Rivals** (Roblox), en un solo archivo Luau autocontenido. Reescrito para **Delta Executor en Android / iOS** (y funciona igual en PC): UI movil-first que no se cierra al morir, botones en pantalla, recuperacion automatica de la UI y degradacion segura cuando el ejecutor no tiene `Drawing`, hooks o `writefile`.

- Script: `RivalsAimbot.lua` (~3960 lineas, sin librerias externas, sin `wait()`, sin `error()`/`assert()` en runtime).
- Entrada: `xpcall(INIT.main, ...)`; cada callback, hook y loop va envuelto con `pcall`/`xpcall`.
- Log en consola: solo arranque, cambios de modo, remotes detectados y errores capturados (una linea por tag, sin spam).

## Como cargar

Pega el contenido de `RivalsAimbot.lua` en tu ejecutor, o publicalo como raw y usa:

```lua
loadstring(game:HttpGet("https://TU-RAW-AQUI/RivalsAimbot.lua"))()
```

Al arrancar veras algo como:

```
[RivalsAimbot] mobile mode: touch AIM button, auto-fire toggle
[RivalsAimbot] remote candidate: Workspace.MeChar.Rifle.FireWeapon (Workspace)
[RivalsAimbot] hooks=on silent=on input=touch
[RivalsAimbot] loaded v2.0.0 | ui=true (CoreGui) | overlays=drawing | drawing=true | remotes=1
```

Volver a ejecutar el script descarga la instancia anterior (restaura hooks, destruye la UI, cierra conexiones) antes de montar la nueva. No queda ninguna UI duplicada.

## Delta Android / iOS — guia rapida

| Elemento | Que hace |
|---|---|
| **Botón flotante 56x56** (`FloatButton`, esquina superior derecha) | Reabre la ventana si la minimizaste o cerraste con `X`/`—`. |
| **AIM ON / AIM OFF** (abajo a la izquierda) | En movil el aimbot arranca **pausado**. Toca **AIM ON** para activar la asistencia de camara; **AIM OFF** la pausa. El status pill de la barra superior refleja el estado. |
| **FIRE ON / FIRE OFF** | `ON`: auto-disparo mientras haya objetivo dentro del FOV (con `Auto Fire` activo). `OFF`: no dispara salvo que toques la **zona de fuego** (si `Touch Zone Fire` esta activo). |
| **PANIC** | Desactivacion total: apaga aimbot/ESP, oculta el circulo FOV, destruye la UI, desconecta todo y restaura hooks. El script queda descargado; hay que re-ejecutarlo. |
| **Zona de fuego** | Toques en la zona configurada (`Fire Zone`: `Corner` por defecto, `RightHalf`, `BottomHalf`) cuentan como disparo mientras el dedo este apoyado. Multi-touch rastreado por `UserInputId`. |

- En movil los keybinds de PC no se muestran como pickers: la pagina **Config** muestra `Touch` en su lugar. Si hay teclado fisico conectado, `End` sigue funcionando como PANIC.
- La ventana se escala sola: `UIScale = clamp(min(viewport.X/520, viewport.Y/760), 0.55, 1.0)` y se recentra dentro del area visible usando `GuiService:GetGuiInset()`. Se recalcula al cambiar el viewport o la camara.
- Arrastra la ventana desde la barra superior con un dedo; el arrastre queda limitado a la pantalla.

## PC vs movil

| Aspecto | PC | Movil (Delta Android/iOS) |
|---|---|---|
| Deteccion | `TouchEnabled = false` | `UserInputService.TouchEnabled` o `GuiService:IsTenFootInterface()` |
| Aimbot | `Enabled` (arranca ON) | Arranca pausado hasta pulsar **AIM ON** |
| Disparo | `Auto Fire` + click virtual (`VirtualInputManager` / `mouse1click` / `firesignal` / `Tool:Activate`) | `Auto Fire` + **FIRE ON** o zona tactil; hook del remote (`FireServer`) o `firesignal(Tool.Activated)` |
| Botones en pantalla | No | AIM / FIRE / PANIC + FAB |
| Hotkeys | RightShift / RightControl / RightAlt / End | Solo con teclado fisico; visibles como `Touch` |
| FOV por defecto | 120 px | 140 px |
| Keybinds en Config | Pickers (clic y pulsa tecla; `Esc` cancela) | Etiquetas `Touch` |

## Interfaz

- `ScreenGui` `RivalsAimbotUI`: `gethui()` > `CoreGui` (+ `protect_gui`) > `PlayerGui`; `ResetOnSpawn=false`, `IgnoreGuiInset=true`, `DisplayOrder=999`. Hijos: `Holder`, `FloatButton`, `FireButton`, `AimButton`, `PanicButton`, `OverlayLayer` (y `Dock` al minimizar).
- Si el juego destruye o desemparenta la UI (`Destroying`, `AncestryChanged`, watchdog cada 2 s), se reconstruye sola **como maximo una vez cada 5 s**, sin duplicar conexiones ni loops.
- Ventana 440x700: barra superior con titulo, status pill `ON/OFF` con punto animado, `—` minimizar (barra compacta con `OPEN`), `X` cerrar y `PANIC` siempre visible. Botones de 44x44 dp o mas; sliders con knob de 28 dp que responden a `TouchMoved`, `InputChanged` y mouse; dropdowns con popup.
- Tabs: **Aimbot**, **Visuals**, **Config**. Fuente `BuilderSans` con fallback `Gotham`/`SourceSansBold`.

## Controles

### Aimbot

| Control | Que hace |
|---|---|
| `Enabled` | Interruptor maestro. |
| `Silent Aim` | ON: reescribe los argumentos del remote de disparo (requiere hooks). OFF o sin hooks: Camera Aim. |
| `Auto Fire` | Dispara solo cuando hay objetivo alineado (en movil ademas requiere **FIRE ON** o toque en zona). |
| `Visible Check` | Raycast camara -> objetivo; ignora tu personaje, el objetivo y objetos no colisionables. Si esta OFF no se lanza ningun raycast. |
| `Team Check` | Ignora companeros de `Team`. |
| `FOV` (10-600 px) | Radio en pixeles desde el centro del viewport. |
| `Head Chance` (0-100%) | Probabilidad de apuntar a cabeza en vez de torso. |
| `Smoothness` (1-10) | Velocidad de seguimiento de camara en Camera Aim. |
| `Reaction` (0-250 ms) | Retardo antes de fijar un jugador nuevo como objetivo. |
| `Miss Chance` (0-20%) | Probabilidad de desviar el disparo. |
| `Fire Delay` (0.02-0.5 s) | Cadencia minima; si el `Tool` expone un cooldown mayor, se respeta el mayor. |
| `Priority` | `Crosshair` (mas cerca del centro) o `Distance` (mas cerca de la camara). |
| `Show FOV` | Muestra u oculta el circulo FOV. |
| `FOV follows aimbot` | ON: radio = slider `FOV`. OFF: radio = `FOV Radius (manual)`. |
| `FOV Radius (manual)` (10-600 px) | Radio manual del circulo. |
| `Touch Zone Fire` / `Fire Zone` (solo movil) | Activa la zona tactil de disparo y elige `Corner`, `RightHalf` o `BottomHalf`. |

### Visuals (ESP)

| Control | Que hace |
|---|---|
| `ESP` | Interruptor maestro del ESP. |
| `Boxes` | Caja de 8 esquinas calculada con `Model:GetBoundingBox()` proyectada a pantalla. |
| `Names` | Nombre + distancia: `Nombre [42m]`, tamano de texto escalando con la distancia, `TextStrokeTransparency=0.5`. |
| `Health Bar` | Barra verde -> amarillo -> rojo segun vida. |
| `Snaplines` | Linea desde el borde inferior central hasta el objetivo. |
| `Target Highlight` | Resalta al objetivo actual: borde mas grueso (3 px) + tinte accent + `Highlight` del pool (solo el objetivo actual). |
| `Visible Check (dim)` | Si el objetivo no tiene linea de vision, atenua caja/nombre/barra (transparencia 0.6) en vez de ocultarlo. |
| `Max Distance` (50-1000 studs) | Distancia maxima renderizada. |
| `ESP Update` (5-20 Hz, default 10) | Frecuencia del loop ESP, separado del RenderStepped. |
| Colores | Presets configurables de enemigo (`255,70,70`), aliado (`70,180,255`), NPC (`255,190,50`) y accent. |

- Renderer unico: `Drawing` (1 circulo + 30 slots de 5 primitivas) si funciona completo; si no, pool de frames reciclados en `OverlayLayer` (30 slots). Nunca mezclados, nunca instancias por frame.
- NPCs: modelos dentro de `Workspace.Enemies` (hasta 20), color amarillo.
- `Highlight`: pool de 20 instancias en `Workspace.RivalsAimbot_HL`; solo se asigna al objetivo actual. Se destruye en PANIC.

### Config

| Control | Que hace |
|---|---|
| `Save` | Guarda en `getgenv().RivalsAimbotConfig` y, si hay `writefile`, en `RivalsAimbotConfig.json`. |
| `Load` | Lee `RivalsAimbotConfig.json` (`isfile`/`readfile`) o, si no, `getgenv().RivalsAimbotConfig`; sanea rangos/tipos y sincroniza la UI. |
| `Reset` | Vuelve a los valores por defecto. |
| Swatches | Presets de accent y de colores de ESP. |
| `Hitscan` / `Bullet Speed` | Prediccion hitscan (`ping/2 + 0.01`) o proyectil (`distancia / Bullet Speed`). |

### API global

`getgenv().RivalsAimbot`: `Unload()`, `SaveConfig()`, `LoadConfig()`, `ResetConfig()`, `SetEnabled(bool)`, `SetSilent(bool)`, `RebuildUI()`, `Config`, `State`, `version`, `__instance`.

## Si a Delta le falta algo

| API ausente | Que pasa |
|---|---|
| `Drawing` | El circulo FOV y el ESP usan frames reciclados (`overlays=frame`, `drawing=false`). Todo sigue funcionando. |
| `hookmetamethod` / `hookfunction` | Log `no hookmetamethod/hookfunction on this executor; silent aim disabled, camera aim only`. El aimbot usa Camera Aim y la camara converge al objetivo. |
| Remote de disparo no interceptable / `firesignal` ausente | Log `no mobile fire method available ...; auto-fire disabled, camera assist only`. El aimbot sigue apuntando con la camara; dispara tu manualmente. |
| `writefile` / `readfile` / `isfile` | La config persiste solo en `getgenv().RivalsAimbotConfig` (`Save`/`Load` siguen funcionando en la sesion). |
| `gethui` | La UI intenta `CoreGui` (con `protect_gui` si existe) y si falla `Players.LocalPlayer.PlayerGui`. |
| `protect_gui` | La UI se crea igual, sin proteccion. |
| `setthreadidentity` | Se usa si existe; no es necesario. |
| `syn.request` / `http_request` / `request` / `getcustomasset` | No se usan en ningun punto. |

## Solucion de problemas: "se sale el script"

1. **Mira la consola de Delta** (boton de consola/logs del ejecutor). Busca lineas `[RivalsAimbot]`. Si hay `fatal: ...`, ese es el error exacto de arranque; si hay `error in <tag>: ...`, ese callback fallo una vez y el script siguio.
2. **Desactiva `Silent Aim`** en la pestana Aimbot. Si el problema desaparece, el hook del remote en ese ejecutor/juego es el causante: en Delta movil muchos ejecutores no permiten hooks estables. Con Silent Aim OFF el script trabaja en Camera Aim.
3. **Baja `ESP Update` a 5-8 Hz** en Visuals. En telefonos de gama baja, 10-20 Hz con muchos jugadores suma carga.
4. **Desactiva `Target Highlight`**. Los `Highlight` son caros en movil y en algunos juegos provocan cierres; el pool se crea solo si esta activado al cargar.
5. **Desactiva `Visible Check`** si el juego tiene muchas partes o raycasts costosos; con el toggle OFF no se lanza ningun raycast.
6. **Prueba forzar `PlayerGui` si `gethui` falla**: si tras cargar no ves la ventana, revisa el log; si dice `no GUI parent`, tu ejecutor no expone `gethui` ni `CoreGui`. Usa la API `getgenv().RivalsAimbot.RebuildUI()` cuando el juego haya cargado del todo.
7. **No ejecutes el script dos veces a la vez**: la segunda instancia descarga la primera automaticamente. Si una carga anterior quedo a medias, `PANIC` o `End` limpia todo.
8. **Mira si el juego te expulsa** (kick) en vez de cerrarse el script: eso es del servidor del juego (anti-cheat), no de un error Lua. Baja `Head Chance`/`Miss Chance`/`Fire Delay` o prueba en un servidor privado.
9. **Pide capturas de pantalla y logs al chat de soporte** si nada de lo anterior lo arregla: la linea `loaded v2.0.0 | ...` y las lineas `error in`/`fatal` dicen exactamente que fallo.

## Calibracion natural

| Parametro | Discreto | Natural | Nota |
|---|---|---|---|
| `HeadChance` | 15-35% | 50-70% | 100% canta; 55-65% con `Reaction` 60-90 ms y `Miss` 3-5%. |
| `Smoothness` | 1-3 | 5-7 | En Camera Aim; en Silent Aim no afecta al hit. |
| `MissChance` | 0% | 3-6% | 3-5% es raro pero rompe la sensacion de infalible. |
| `FireDelay` | 0.02-0.04 | 0.07-0.12 | Deja respirar entre rafagas. |
| `Reaction` | 0-30 ms | 60-110 ms | Simula tiempo de reaccion humano. |
| `FOV` | 60-90 | 120-160 (PC) / 140-180 (movil) | En 4K el mismo radio cubre menos pantalla. |

## Limitaciones conocidas

- **Validacion en servidor**: si Rivals valida direccion, cadencia, municion o posicion del canon en el servidor, el Silent Aim puede no aplicarse. Usa Camera Aim o ajusta `Hitscan`/`BulletSpeed`.
- **Remotes desconocidos o renombrados**: el diagnostico esta en el log (`remote candidate`, `firing remote used`). Si no aparece ningun remote, el script usa Camera Aim.
- **Forma de argumentos distinta**: si el remote no lleva `Vector3`/`CFrame` reconocible, se registra una linea y se cae a Camera Aim.
- **Keybinds**: los pickers de PC se guardan en la config; en movil la pagina Config muestra `Touch`.
- **Verificacion**: compilado con `luau-compile` y ejercitado en un harness Luau simulado (movil 360x640 con `Drawing`+hooks+archivos, movil 360x640 sin `Drawing`/hooks/archivos, PC 1280x720). No se probo en un dispositivo Delta real; el comportamiento exacto de hooks/`Drawing` depende de la version del ejecutor.

## Archivos

- `RivalsAimbot.lua`: script completo. Secciones: `SERVICES`, `CONFIG`, `STATE`, `UTILS`, `TARGETS`, `HUMANIZE`, `REMOTES`, `AIMBOT`, `ESP`, `UI`, `CONFIG IO`, `INIT`, `ENTRY`.
- `README.md`: este documento.
