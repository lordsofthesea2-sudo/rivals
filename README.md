# RivalsAimbot v3.0.0

Aimbot + **Auto Fire** para **Rivals** (Roblox), en un solo archivo Luau autocontenido. Reescrito desde cero para **Delta Executor en Android / iOS** y **PC**: interfaz mínima, botones flotantes en pantalla, hook de *silent aim* con caída automática a **Camera Aim** y disparo por remoto, `firesignal`, `Activate`, input virtual o `mouse1click`.

> v3 elimina todo lo que tenía v2: **no hay ESP, círculo de FOV, triggerbot, stats, perfiles, temas ni pestañas**. Solo Aimbot, Auto Fire, interfaz mínima y estado.

- Script: `RivalsAimbot.lua` (3165 líneas, sin librerías externas, sin `Drawing`, sin `writefile` obligatorio).
- Entrada: `xpcall(INIT.main, ...)`; cada callback, hook y loop está protegido con `pcall`/`xpcall`; no hay `error()`/`assert()` en runtime.
- Log en consola: solo arranque, cambios de modo, detección de remotes/métodos y errores capturados. Prefijo `[RivalsAimbot]`.

## Cómo cargar

La URL raw publicada es:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/lordsofthesea2-sudo/rivals/main/RivalsAimbot.lua"))()
```

Pégalo en la consola de Delta y ejecútalo. Si ya había una instancia de RivalsAimbot cargada, primero se descarga sola (restaura hooks, destruye la UI, desconecta eventos) y luego monta la nueva.

Al arrancar verás algo como:

```
[RivalsAimbot] v3.0.0 starting (mobile)
[RivalsAimbot] executor APIs unavailable: hookmetamethod, gethui, protect_gui, firesignal, writefile (continuing with fallbacks)
[RivalsAimbot] remote candidate: Workspace.MeChar.Rifle.FireWeapon
[RivalsAimbot] hook installed: namecall (remotes=1)
[RivalsAimbot] fire method: firesignal
[RivalsAimbot] ready: active=true silent=true remotes=1 hook=namecall viewport=360x640
[RivalsAimbot] mode: Silent Aim via Workspace.MeChar.Rifle.FireWeapon
[RivalsAimbot] firing remote used: Workspace.MeChar.Rifle.FireWeapon via FireServer
```

La línea `executor APIs unavailable: ...` es informativa: el script sigue funcionando con lo que tenga el ejecutor.

## Delta Android / iOS — guía rápida

1. Ejecuta el `loadstring` de arriba con el juego ya cargado.
2. Arranca con **AIM ON** y **FIRE ON** (los valores por defecto son `Enabled=true`, `AutoFire=true`, `SilentAim=true`).
3. En móvil, toca el botón flotante **AIM** para activar/pausar el aimbot y **FIRE** para activar/pausar el disparo automático. No hace falta tocar la pantalla para disparar ni mantener ningún dedo apoyado.
4. Si quieres ajustar algo, abre el panel con el botón redondo **R** (o pulsa `RightControl` si tienes teclado físico).
5. **PANIC** apaga todo: desactiva aimbot/disparo, destruye la UI, desconecta eventos y restaura hooks. El script queda descargado; hay que volver a ejecutarlo.

### Botones flotantes (siempre visibles)

Son botones de 56x56 en la esquina inferior derecha, apilados de abajo hacia arriba y reubicados cuando cambia el tamaño del viewport:

| Botón | Qué hace |
|---|---|
| **AIM ON / AIM OFF** | En móvil activa o pausa la asistencia (`touchAim`). En PC alterna `Enabled`. El texto y el color reflejan el estado. |
| **FIRE ON / FIRE OFF** | Activa o pausa `Auto Fire`. |
| **PANIC** | Descarga completa y segura del script. |
| **R** (solo visible con el panel minimizado/cerrado) | Reabre el panel. |

En PC el botón AIM muestra `AIM ON/OFF` según `Enabled`; el panel y los flotantes siguen funcionando igual.

## Panel

- Tamaño lógico `300x360`, escalado con `UIScale = clamp(min(viewport.X / 360, viewport.Y / 520), 0.6, 1.0)`.
- Tema oscuro `18,18,24`, acento `170,90,255`, radio de esquina 12.
- Cabecera arrastrable (ratón o un dedo) con título `RIVALS`, insignia `v3.0`, botón `-` (minimizar) y botón `X` (cerrar). Ambos dejan visible el botón redondo `R`.
- Si el juego destruye o desemparenta la UI, el watchdog (cada 2 s) la reconstruye **como máximo una vez cada 5 s**, sin duplicar conexiones.
- Padre de la UI en orden: `gethui()` → `CoreGui` (+ `protect_gui`) → `PlayerGui`. `ResetOnSpawn=false`, `IgnoreGuiInset=true`, `DisplayOrder=999`.

### Controles

**Interruptores**

| Control | Clave | Por defecto | Qué hace |
|---|---|---|---|
| **Aimbot** | `Enabled` | ON | Interruptor maestro. En móvil se combina con `touchAim` (AIM ON/OFF); en PC con `Enabled` (AIM o `RightShift`). Si está apagado no selecciona objetivo, no mueve la cámara y no dispara. |
| **Auto Fire** | `AutoFire` | ON | Dispara automáticamente cuando hay objetivo válido y se cumplen las condiciones. También se controla con FIRE ON/OFF. |
| **Silent Aim (off = Camera)** | `SilentAim` | ON | ON: intercepta el remoto de disparo y reescribe la dirección/posición. OFF: usa Camera Aim (mueve la cámara suavemente y dispara cuando el ángulo es ≤ 0.75°). |
| **Visible Check** | `VisibleCheck` | OFF | ON: raycast desde la cámara al punto de impacto; si el primer punto está tapado, prueba el punto alternativo; nunca descarta obstáculos transparentes y sin colisión. OFF: no hace raycast (más compatible). |
| **Team Check** | `TeamCheck` | ON | Ignora jugadores del mismo equipo **solo** cuando ambos equipos (`player.Team` y `LocalPlayer.Team`) existen y son iguales. Si el juego no usa `Team`, no filtra a nadie. |
| **Hitscan prediction (ping/2)** | `Hitscan` | OFF | OFF: predicción `t = distancia / BulletSpeed`. ON: `t = ping / 2 + 0.01` (ping leído de `Stats.Network.ServerStatsItem["Data Ping"]`, con respaldo si no existe). |

**Sliders**

| Control | Clave | Rango | Por defecto | Qué hace |
|---|---|---|---|---|
| **FOV (px)** | `FOV` | 20–600 | 220 móvil / 160 PC | Radio en píxeles alrededor del centro de la pantalla. Solo se muestra como número/slider, no dibuja círculo. |
| **Head %** | `HeadChance` | 0–100 | 65 | Probabilidad de apuntar a `Head` (con variación aleatoria de ±0.12 studs). El resto apunta a `UpperTorso`/`HumanoidRootPart` con offset. Nunca repite el mismo punto dos veces seguidas. |
| **Smoothness** | `Smoothness` | 1–10 | 6 | Velocidad del Camera Aim: `alpha = 1 - exp(-Smoothness * 10 * dt)`. |
| **Reaction** | `ReactionMs` | 0–250 ms | 40 | Retardo antes de fijar un objetivo nuevo. |
| **Miss Chance** | `MissChance` | 0–20 % | 3 | Probabilidad de desviar el disparo entre 2° y 5° respecto al objetivo. |
| **Fire Delay** | `FireDelay` | 0.02–0.5 s | 0.06 | Cadencia mínima entre disparos. Respeta además el cooldown del arma si el juego expone `FireDelay`, `ShotDelay`, `FireCooldown`, `Cooldown`, `FireRate` o `FireInterval`. |
| **Bullet Speed** | `BulletSpeed` | 200–2000 st/s | 900 | Velocidad de proyectil usada para la predicción con `AssemblyLinearVelocity` del `HumanoidRootPart`. |

**Dropdown**

| Control | Clave | Opciones | Por defecto | Qué hace |
|---|---|---|---|---|
| **Priority** | `Priority` | `Crosshair` / `Distance` | `Crosshair` | `Crosshair`: el objetivo más cercano al centro de la pantalla dentro del FOV. `Distance`: el más cercano al personaje local dentro del FOV. Si no hay nadie dentro del FOV, no hay objetivo. |

**Hotkeys de PC** (esquema `Keys` en la configuración)

| Tecla | Acción |
|---|---|
| `RightShift` | Alterna AIM (en PC, `Enabled`; en móvil con teclado físico, `touchAim`). |
| `RightControl` | Muestra u oculta el panel. |
| `End` | PANIC / descarga completa. |

### Cómo elige y dispara

- Objetivos: `Players:GetPlayers()` menos `LocalPlayer`, vivos, con `Character`, `Humanoid`, `HumanoidRootPart` y `Head`/`UpperTorso`. También considera NPCs dentro de `Workspace.Enemies` si existen. Se evalúan como máximo 50 jugadores por frame; los registros se refrescan con eventos o como mucho cada 0.5 s.
- Punto de impacto: `Head` o torso según `HeadChance`, con offset aleatorio; predicción por velocidad; `MissChance` aplica una desviación angular de 2°–5°.
- **Silent Aim**: instala `hookmetamethod(game, "__namecall", ...)` + `getnamecallmethod()`, detecta `FireServer`/`InvokeServer` sobre el remoto de disparo y reescribe el `Vector3` de dirección/posición u `CFrame` de los argumentos. Si `__namecall` no está disponible o no reconoce el remoto, usa `hookfunction` sobre los métodos descubiertos. Si nada de eso funciona (dos llamadas sin argumentos de puntería, o argumentos no reescribibles), marca `silentSupported=false` y pasa a Camera Aim.
- **Camera Aim**: mueve la cámara con lerp exponencial por frame; en móvil escribe la `CFrame` de la cámara dentro de `BindToRenderStep("RivalsAimbotCam", Enum.RenderPriority.Camera.Value + 1, ...)` si existe, o en `RenderStepped`. Solo dispara cuando el ángulo entre la mirada y el objetivo es ≤ 0.75°.
- **Auto Fire**: exige `AutoFire` ON, objetivo válido, `VisibleCheck` si está activo, que el arma no esté recargando (detecta nombres/atributos de recarga, munición o `Reload` si el juego los expone), `FireDelay` y cooldown legibles. En Camera Aim exige además ángulo ≤ 0.75°. En móvil no requiere toques en pantalla.
- **Ruta silent de Auto Fire**: si hay remoto y hook funcional, llama `remote:FireServer(origin, look)` de forma sintética para que el hook lo reescriba. Si el hook no reconoce/reescribe esa llamada sintética, se bloquea (no se deja pasar un disparo sin reescribir) y se usa el fallback físico.
- **Fallback físico**, en este orden: (1) `firesignal(tool.Activated)`, (2) `tool:Activate()`, (3) `VirtualInputManager:SendMouseButtonEvent` / `SendMouseButtonEventAtInputPosition`, (4) `mouse1click` o `mouse1press`+`mouse1release`. Se registra una vez `fire method: <nombre>` en consola.

### Descubrimiento de remoto de disparo

Se escanea `ReplicatedStorage`, `Workspace` y `LocalPlayer` (`Backpack`, `Character`, `PlayerGui`) hasta profundidad 5 y con presupuesto máximo de 400 descendientes. Es candidato todo `RemoteEvent`, `UnreliableRemoteEvent` o `RemoteFunction` cuyo nombre contenga `fire`, `shoot`, `shot`, `bullet`, `attack`, `trigger`, `blast`, `projectile`, `gun` (y no contenga `reload`, `equip`, `anim`, `sound`, `effect`, `flash`, `skin`, `camera`, `emote`, `chat`, `shop`), o que esté dentro de la `Tool` equipada. Cada candidato se registra como `[RivalsAimbot] remote candidate: <ruta completa>`.

## Línea de estado (footer, 2 líneas)

```
MODE: SILENT | TARGET: yes | remotes: 1
FIRE: silent (FireWeapon) | FPS 60
```

**Línea 1**

- `MODE: SILENT` cuando el aimbot está activo, `SilentAim` está ON, hay remoto y hook válido. `MODE: CAMERA` en cualquier otro caso (sin hook, sin remoto, `SilentAim` OFF, hook roto o AIM pausado).
- `TARGET: yes` si hay un objetivo válido fijado ahora mismo; `no` si no hay nadie en el FOV o el aimbot está pausado.
- `remotes: N` cantidad de remotos candidatos descubiertos.

**Línea 2**

- `FIRE: NO TARGET`: no hay objetivo válido (o el aimbot está pausado).
- `FIRE: silent (<nombre del remoto>)`: ruta silent lista; los disparos salen reescritos por el remoto.
- `FIRE: OK (<método>)`: sin ruta silent, pero hay un método físico disponible (`firesignal`, `activate`, `SendMouseButtonEvent`, `SendMouseButtonEventAtInputPosition`, `mouse1click`, `mouse1press`...).
- `FIRE: NO METHOD`: no hay objetivo silencioso posible ni método físico. El auto-disparo queda inactivo; se registra una vez en consola el aviso `no fire method available (...)`. En ese estado el aimbot puede seguir moviendo la cámara en Camera Aim, pero no hay forma de disparar.
- `[auto off]` se añade al final cuando `Auto Fire` está apagado.
- `FPS N` al final.

## `FIRE: NO METHOD` y otros estados

| Lo que ves | Significado | Qué hacer |
|---|---|---|
| `FIRE: NO METHOD` | El ejecutor no dio `firesignal`, el arma no tiene `:Activate()`, no hay `VirtualInputManager` ni `mouse1click`, y el remoto no se pudo enganchar. | Revisar la consola: si faltan APIs, usar un ejecutor con `hookmetamethod`/`hookfunction` o `firesignal`; si el arma no expone `Activated`, el auto-disparo físico no es posible. |
| `MODE: CAMERA` con `SilentAim` ON | No hay hook, no hay remoto candidato o el hook no reconoce/reescribe los argumentos. | Normal en juegos con validación de servidor o remotos con nombres no estándar; Camera Aim sigue funcionando. |
| `TARGET: no` con enemigos cerca | Están fuera del FOV, son del mismo equipo con `Team Check`, están muertos, o `Visible Check` los tapa. | Subir `FOV`, desactivar `Team Check`/`Visible Check` para probar. |
| No dispara con `FIRE: OK (...)` | `Auto Fire` apagado, arma recargando, `Fire Delay` alto o el arma no responde a ese método. | Activar FIRE, bajar `Fire Delay`, probar otra arma. |
| La UI no aparece | El ejecutor no permitió `gethui`, `CoreGui` ni `PlayerGui`. | Mirar consola: `no GUI parent available...` |

## Configuración

- **En memoria**: `getgenv().RivalsAimbotConfig` es una tabla con las mismas claves que `Config` (`Enabled`, `AutoFire`, `SilentAim`, `VisibleCheck`, `TeamCheck`, `FOV`, `HeadChance`, `Smoothness`, `ReactionMs`, `MissChance`, `FireDelay`, `BulletSpeed`, `Hitscan`, `Priority`, `Keys`). Se lee al arrancar y se vuelve a escribir en cada cambio.
- **Archivo**: `RivalsAimbotConfig.json` en el workspace del ejecutor (`writefile`/`readfile`/`isfile` si existen).
- **Prioridad**: valores por defecto → archivo JSON → `getgenv().RivalsAimbotConfig` (lo que esté en `getgenv()` gana sobre el archivo). Todo se sanea: números fuera de rango se recortan, claves desconocidas se descartan.
- **Sin sistema de archivos**: si `writefile`/`readfile` no existen, el script sigue funcionando y guarda la configuración solo en `getgenv().RivalsAimbotConfig`.

Ejemplo antes de cargar el script:

```lua
getgenv().RivalsAimbotConfig = {
    FOV = 180,
    Smoothness = 7,
    HeadChance = 75,
    Priority = "Distance",
    AutoFire = true,
    SilentAim = true,
}
loadstring(game:HttpGet("https://raw.githubusercontent.com/lordsofthesea2-sudo/rivals/main/RivalsAimbot.lua"))()
```

## API de depuración

```lua
local api = getgenv().RivalsAimbot
-- api.Version  -> "3.0.0"
-- api.Config   -> tabla de configuración en vivo
-- api.State    -> estado en vivo
api.Enable(true)        -- enciende/apaga el aimbot (respeta touchAim en móvil)
api.SetSilent(true)     -- true = Silent Aim, false = Camera Aim; reengancha silent al reactivar
api.SetAutoFire(true)   -- enciende/apaga Auto Fire
api.Unload()            -- descarga completa (igual que PANIC)
```

Campos útiles de `api.State`: `active`, `target`, `silentSupported`, `lastModeSilent`, `camAngle`, `fireMethod`, `discoveredCount`, `touchAim`, `touchFire`, `fireWarned`.

## Solución de problemas y reporte

Antes de reportar, copia las líneas de consola con prefijo `[RivalsAimbot]` y el estado del footer. Sirven especialmente:

- `[RivalsAimbot] v3.0.0 starting (mobile|PC)`
- `[RivalsAimbot] executor APIs unavailable: ...`
- `[RivalsAimbot] remote candidate: ...`
- `[RivalsAimbot] hook installed: namecall|function (remotes=N)` / `hookfunction fallback installed on N remote methods`
- `[RivalsAimbot] fire method: ...`
- `[RivalsAimbot] mode: Silent Aim via ...` / `mode: Camera Aim (...)`
- `[RivalsAimbot] firing remote used: ... via FireServer`
- `[RivalsAimbot] firing remote was not intercepted/rewritten (...)` / `... carries no Vector3/CFrame aim arguments`
- `[RivalsAimbot] no fire method available (...)`
- `[RivalsAimbot] error in <tag>: ...`

Incluye en el reporte: modelo de dispositivo, versión de Delta, nombre del juego/experiencia, líneas de consola y texto de las dos líneas de estado.

## Límites conocidos

- **Validación de servidor**: si el juego valida en servidor la posición/dirección del disparo, el Silent Aim no sirve aunque el hook se instale; el script detecta que el remoto no es reescribible y cae a Camera Aim.
- **Sin `Activated` ni remoto reconocible**: si el arma no expone un remoto con nombre/tipo reconocible, no está dentro de la `Tool` equipada, y además fallan `firesignal`, `Activate`, `VirtualInputManager` y `mouse1click`, el auto-disparo muestra `FIRE: NO METHOD` y no dispara.
- **`Visible Check`** está apagado por defecto; con juegos que usan partes transparentes como hitboxes o accesorios, el raycast puede dar falsos negativos (por eso nunca descarta obstáculos transparentes y sin colisión, y reintenta con el punto alternativo).
- **`Team Check`** solo filtra cuando el juego asigna `Team` a ambos jugadores; si no, no hay forma fiable de distinguir equipos.
- **Máximo 50 jugadores** evaluados por frame; en servidores muy poblados los jugadores sobrantes no se consideran.
- **Configuración**: sin `writefile`/`readfile` no hay persistencia en disco; solo `getgenv().RivalsAimbotConfig` durante la sesión.
- **No hay keybinds configurables desde la UI** en v3 (se pueden fijar en `RivalsAimbotConfig.Keys` antes de cargar).
- El script está pensado para Rivals y experiencias con convenciones de Roblox similares; juegos con remotos ofuscados o armas totalmente del lado del servidor pueden quedar en `MODE: CAMERA` o `FIRE: NO METHOD`.

## Verificación realizada

- `RivalsAimbot.lua` compila limpio con el compilador de Luau (`luau-compile --null`, 0 errores).
- Se ejecutaron 14 escenarios de prueba con un **arnés de simulación (mocks) en PC sobre el intérprete Luau**, cubriendo: móvil `360x640` con `TouchEnabled=true`; con y sin `Drawing`; con y sin `hookmetamethod`; con y sin `firesignal`; con `hookfunction`; con `VirtualInputManager`, `Activate` y `mouse1click`; sin ningún método de disparo (`FIRE: NO METHOD`); hook roto (bloqueo del remoto sintético y caída a Camera Aim); `Visible Check` con reintento y obstáculo transparente; escalado de UI y `gethui`; configuración por JSON/`getgenv()` y sin sistema de archivos; PC con hotkeys; y PANIC/restauración de hooks.
- **No se realizó una prueba en un dispositivo real con Delta** (Android/iOS) ni contra el juego Rivals en producción. La verificación anterior es de lógica y compatibilidad de APIs simuladas; el comportamiento real de los remotos de Rivals puede variar y se refleja en la consola/estado.
