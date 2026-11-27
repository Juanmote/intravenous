# Estado del Proyecto — Intravenous (Steam) para Android

> **Versión actual:** `v1.1.1` (rama `main`, `versionCode 9`, **Release en GitHub**)  
> **Firma persistente:** Keystore `mod` configurado en GitHub Secrets (`MOD_KEYSTORE_PASSWORD` y `MOD_KEYSTORE_B64`) y en la regla global `android-apk-signing`.  
> **Carpeta de Google Drive del juego (solo lectura/inspección temporal en `/tmp`, nunca en el repo):** `1Rb6eSdH5F5utHn_s59IdkhVtCvgTSBst`  
> **Arquitectura:** Motor + Launcher independiente (`com.juanmote.intravenous`). Cero archivos con copyright del juego en el repositorio ni en el APK; el usuario aporta su propio `intravenous.exe` de Steam.  
> **Regla de trabajo del usuario (regla global `context-management-handoff`):** Cuando un chat empiece a ir muy cargado de contexto, avisar al usuario proactivamente, actualizar este `PROJECT_STATUS.md` con el resumen y proponer pasar a un chat nuevo para ahorrar tokens.

---

## 1. Estructura del Repositorio (`Juanmote/intravenous`)

- **Submódulo `love-android`:** fijado en tag `11.4` (`git submodule update --init --recursive`).
- **`launcher/`:** código Lua del launcher y capas de compatibilidad:
  - `conf.lua` — configuración de LÖVE (`t.modules.physics = true`, `width = 0`, `height = 0`, `usedpiscale = false`).
  - `main.lua` — arranque directo con barra de carga en vivo (módulos + 49 shaders), selector SAF, exportar/importar partidas `.zip`, importar mods locales `.zip`, botón *Salir*, suspensión/reanudación (`love.focus`/`love.visible`) y cierre completo (`love.quit` + `_ivForceExit`).
  - `modules/i18n.lua` — localización completa en los **8 idiomas del juego** (`en`, `spa`, `ru`, `ptbr`, `ger`, `tr`, `cn`, `kr`) para todas las opciones in-game añadidas (Asistente de apuntado, Trucos, Filtro, Colores y Créditos).
  - `modules/game_extras.lua` — entrada `- Ported by Juanmote -` en los créditos (popup y créditos finales) y menú nativo **Trucos** en el menú principal debajo de Opciones (`Invulnerable`, `Munición infinita`, `Desbloquear armas`, `Desbloquear niveles`) con persistencia y navegación táctil/mando.
  - `modules/post_fx.lua` — shader GLSL ES 3.0 de un solo pase con los **6 filtros** (`Nítido`, `Nítido suavizado`, `Suave`, `Scanlines`, `CRT`, `CRT curvo`) y **6 perfiles de color** (`Original`, `Tele antigua`, `Vivos`, `Nocturna`, `Sepia`, `Pantalla verde`) de *Master of Darkness*, integrados en `Opciones → General` justo debajo de Brillo (cero overhead en `Nítido` + `Original`).
  - `modules/exe_mounter.lua` — detección de almacenamiento (prioriza MicroSD), montaje directo en raíz (`""`) en un solo paso sin doble montaje.
  - `modules/aim_assist.lua` — asistente de apuntado / auto-apuntado (`Desactivado` / `Suave` / `Auto-Apuntado`) traducido a los 8 idiomas, con hook directo sobre `playerState:handleJoyCamera(dt)`, detección 360° vía `losList` + `quadtree` + raycast LOS nativo (`runGenericRaycast`), rombo indicador táctico y **opción nativa en `Opciones → Mando → Asistente de apuntado`** (+ atajo `L3+R3`).
  - `modules/steam_stub.lua` — shim Win32 `ffi.C.GetUserDefaultUILanguage()` (`0x040A`), `ffi.metatype` idempotente; ejecuta `game/steam_envinit.lua` y `game/steam.lua` de forma nativa.
  - `modules/android_compat.lua` — resolución fullscreen nativa (16:9, 4:3, 1:1), fallback de formatos de canvas (`rg11b10f -> rgba16f -> rgba8 -> normal`), soporte de **Mods Locales** (`getWorkingDirectory -> saveDir` + montaje PhysFS real), **vibración háptica Android (`VibrationEffect`)** sobre el metatable de `Joystick`, inyección de las 17 definiciones `struct ImageData_Pixel_*` y shims en hilo principal y `love.thread`.
  - `modules/shader_compat.lua` — parcheo dinámico de `love.graphics.newShader` para OpenGL ES 3.0 (49/49 shaders compatibles) con caché de estrategias.
  - `modules/touch_controls.lua` — controles táctiles translúcidos (cruceta 8 direcciones, stick derecho, botones tácticos + botón rápido `AA`) con ocultación automática al detectar mando físico.
  - `modules/bytecode_diag.lua` — diagnóstico de entorno y bytecode LuaJIT.
- **`patches/`:**
  - `love-android-embed.patch` — `app/build.gradle` (`com.juanmote.intravenous`, `versionCode 8`, `versionName 1.1.0`) y `GameActivity.java` (SAF con desempaquetado directo a carpeta `game_unpacked/`, Exportar/Importar partidas `.zip`, Importar Mod local `.zip`, `vibrateAmplitude` con `VibrationEffect`, `nativePauseAudio`/`nativeResumeAudio` en `onPause`/`onResume`, `ACTION_OPEN_LAUNCHER`, `forceIvExit`).
  - `love-core-android-saf.patch` — `Audio.cpp` (`alcDevicePauseSOFT`/`alcDeviceResumeSOFT` en Android), `android.cpp`/`android.h` y `wrap_Filesystem.cpp`.
  - `embed-AndroidManifest.xml` y `embed-res/` — Adaptive Icons centrados a sangre completa y Android App Shortcuts (*"Opciones del Launcher"*).
- **`scripts/`:** `build_luajit.sh` y `build_apk.sh`.
- **`.github/workflows/build-apk.yml`:** workflow de GitHub Actions que compila el APK Release (`embedNoRecordRelease`), lo firma con `MOD_KEYSTORE_B64`/`MOD_KEYSTORE_PASSWORD` (alias `mod`) y lo adjunta automáticamente al Release en tags `v*`.

---

## 2. Historial de versiones

### `v1.1.1` (Corrección visual en menú de Trucos)
- Corregido el fallo por el cual los nombres de las opciones en el menú de **Trucos** desaparecían al mover el foco hacia *Cerrar*: `ControlElement:draw()` no reiniciaba `love.graphics.setColor` / `setColorModulation` tras el dibujado de `Button`/`Checkbox` hermanos. Ahora cada fila restablece el color y tiene `depth` determinista.

### `v1.1.0` (Créditos, Trucos, Filtros/Colores de Master of Darkness y traducción a los 8 idiomas)
- **Créditos:** añadido `- Ported by Juanmote -` a `game.CREDITS` (visible tanto en el popup de Créditos como en los créditos finales).
- **Menú nativo `Trucos`:** nueva entrada en el menú principal justo debajo de `Opciones`, con modal nativo (táctil/ratón/mando) y 4 opciones marcables con persistencia: `Invulnerable`, `Munición infinita`, `Desbloquear armas` y `Desbloquear niveles` (no destructivas sobre las partidas guardadas).
- **Filtros y Colores en `Opciones → General` (debajo de `Brillo`):** añadidos los 6 filtros (`Nítido`, `Nítido suavizado`, `Suave`, `Scanlines`, `CRT`, `CRT curvo`) y 6 perfiles de color (`Original`, `Tele antigua`, `Vivos`, `Nocturna`, `Sepia`, `Pantalla verde`) de *Master of Darkness* en un shader GLSL ES 3.0 de un solo pase con vista previa instantánea y coste cero en `Nítido` + `Original`.
- **Traducción completa a los 8 idiomas del juego (`en`, `spa`, `ru`, `ptbr`, `ger`, `tr`, `cn`, `kr`):** todas las opciones nuevas y el `Asistente de apuntado` se traducen automáticamente al idioma seleccionado en Intravenous.

### `v1.0.1` (Optimizaciones de arranque rápido — verificado en dispositivo real)
- **Caché persistente de estrategia de shaders (`shader_strategy_cache.txt`)** + heurística previa en `shader_compat.lua`: elimina las compilaciones fallidas en la GPU; tras el primer arranque, los 49 shaders compilan a la primera.
- **Barra de carga limitada por tiempo (`0.25 s`) y `require()` sin overhead:** pasa de ~35 `eglSwapBuffers` con VSync a ~4–6 swaps totales durante el arranque.
- **Fast-path de montaje directo (`exe_mounter.try_fast_mount`):** monta la ruta guardada en <1 ms sin escanear 15+ ubicaciones alternativas.
- **Desempaquetado directo a carpeta (`game_unpacked/`):** al importar o re-importar `intravenous.exe`, extrae los archivos directamente a una carpeta real (eliminando el parseo del índice ZIP de 525 MB en cada arranque y aprovechando la caché de páginas del kernel Android; compatible también con instalaciones previas `intravenous_payload.zip`).

### `v1.0.0` (Release oficial — verificado en dispositivo real)
- Todas las funcionalidades verificadas en consola/dispositivo real: arranque directo con barra de carga, 49/49 shaders GLES3, pantalla completa nativa, Aim Assist (`Suave` y `Auto-Apuntado` con hook en `handleJoyCamera` + `quadtree`/`runGenericRaycast` LOS), vibración háptica Android, soporte e instalador de Mods Locales (`.zip`), exportar/importar partidas (`.zip`), controles táctiles con auto-ocultación, App Shortcut, suspensión/cierre limpio y botón *Salir*.
- Publicación de Release oficial `v1.0.0` firmada con el keystore persistente `mod`, workflow de GitHub Actions y limpieza de ramas temporales `test-builds/*`.

### `v0.4.1` (verificado en dispositivo real)
- Reescritura definitiva del Aim Assist: hook directo en `playerState:handleJoyCamera(dt)`, descubrimiento `losList` + `quadtree` con raycast LOS `runGenericRaycast`, `Auto-Apuntado` siempre activo y telemetría opcional en Debug HUD.
- Configurada firma persistente con keystore `mod` (`MOD_KEYSTORE_PASSWORD` y `MOD_KEYSTORE_B64`).

### `v0.4.0`
- Barra de carga en vivo al iniciar el juego (`0% → 100%`).
- Vibración háptica real en Android (`VibrationEffect.createOneShot`).
- Soporte de Mods Locales + instalador SAF `.zip`.
- Botón `Exit / Salir` en el Launcher.

### `v0.3.0`
- Opción nativa `Asistente de apuntado` integrada en `Opciones → Mando`.
- Exportar e Importar partidas (`.zip`) mediante Android SAF.

### `v0.2.0`
- Arranque directo en 0 s sin doble montaje + reempaquetado `STORED`.
- Android App Shortcut (*"Opciones del Launcher"*), suspensión/minimizado reales (`alcDevicePauseSOFT`/`ResumeSOFT`), cierre limpio y Adaptive Icon centrado.
