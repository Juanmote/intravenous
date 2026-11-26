# Estado del Proyecto — Intravenous (Steam) para Android

> **Versión actual:** `v0.4.1` (rama `main`, `versionCode 5`)  
> **APK de pruebas:** rama `test-builds/v0.4.1-test` → `intravenous-android-v0.4.1-debug.apk` (21 MB)  
> **Carpeta de Google Drive del juego (solo lectura/inspección temporal en `/tmp`, nunca en el repo):** `1Rb6eSdH5F5utHn_s59IdkhVtCvgTSBst`  
> **Arquitectura:** Motor + Launcher independiente (`com.juanmote.intravenous`). Cero archivos con copyright del juego en el repositorio ni en el APK; el usuario aporta su propio `intravenous.exe` de Steam.  
> **Regla de trabajo del usuario (también guardada como regla global `context-management-handoff`):** Cuando un chat empiece a ir muy cargado de contexto, avisar al usuario proactivamente, actualizar este `PROJECT_STATUS.md` con el resumen y proponer pasar a un chat nuevo para ahorrar tokens.

---

## 1. Estructura del Repositorio (`Juanmote/intravenous`)

- **Submódulo `love-android`:** fijado en tag `11.4` (`git submodule update --init --recursive`).
- **`launcher/`:** código Lua del launcher y capas de compatibilidad:
  - `conf.lua` — configuración de LÖVE (`t.modules.physics = true`, `width = 0`, `height = 0`, `usedpiscale = false`).
  - `main.lua` — arranque directo con barra de carga en vivo (módulos + shaders), selector SAF, exportar/importar partidas `.zip`, importar mods locales `.zip`, botón *Salir*, suspensión/reanudación (`love.focus`/`love.visible`) y cierre completo (`love.quit` + `_ivForceExit`).
  - `modules/exe_mounter.lua` — detección de almacenamiento (prioriza MicroSD), montaje directo en raíz (`""`) en un solo paso sin doble montaje.
  - `modules/aim_assist.lua` — asistente de apuntado / auto-apuntado (`OFF` / `Suave` / `Auto-Apuntado`) que magnetiza/fija directamente la retícula nativa (`camera:setMousePosition`) sobre enemigos vivos y conscientes en línea de visión (`playerActor.losList`), con rombo indicador táctico y **opción integrada de forma nativa dentro del menú del juego (`Opciones → Mando → Asistente de apuntado`)**.
  - `modules/steam_stub.lua` — shim Win32 `ffi.C.GetUserDefaultUILanguage()` (`0x040A`), `ffi.metatype` idempotente; deja ejecutar `game/steam_envinit.lua` y `game/steam.lua` de forma nativa.
  - `modules/android_compat.lua` — resolución fullscreen nativa (16:9, 4:3, 1:1), fallback de formatos de canvas (`rg11b10f -> rgba16f -> rgba8 -> normal`), **soporte de Mods Locales** (`getWorkingDirectory -> saveDir` + montaje PhysFS real en `setCurrentDirectory`/`clearCurrentDirectory`), **vibración háptica Android (`VibrationEffect`)** sobre el metatable de `Joystick`, inyección de las 17 definiciones `struct ImageData_Pixel_*` y shims en el hilo principal y en todos los `love.thread`.
  - `modules/shader_compat.lua` — parcheo dinámico en tiempo de ejecución sobre `love.graphics.newShader` para OpenGL ES 3.0 (49/49 shaders compatibles).
  - `modules/touch_controls.lua` — controles táctiles translúcidos (cruceta 8 direcciones, stick derecho, botones tácticos + botón rápido `AA` de Aim Assist) con ocultación automática al detectar mando físico.
  - `modules/bytecode_diag.lua` — diagnóstico de entorno y bytecode LuaJIT.
- **`patches/`:**
  - `love-android-embed.patch` — `app/build.gradle` (`com.juanmote.intravenous`, `0.4.0`) y `GameActivity.java` (SAF con reempaquetado `STORED` sin compresión, SAF Exportar/Importar partidas `.zip`, SAF Importar Mod local `.zip`, `vibrateAmplitude` con `VibrationEffect`, `nativePauseAudio`/`nativeResumeAudio` en `onPause`/`onResume`, `ACTION_OPEN_LAUNCHER`, `forceIvExit`).
  - `love-core-android-saf.patch` — `Audio.cpp` (`alcDevicePauseSOFT`/`alcDeviceResumeSOFT` en Android), `android.cpp`/`android.h` y `wrap_Filesystem.cpp` (`_ivMountExternal`, `_ivGetStorageDirs`, `_ivPickGameFile`, `_ivShouldOpenLauncher`, `_ivForceExit`, `_ivExportSaves`, `_ivImportSaves`, `_ivImportMod`, `_ivGetSaveTransferStatus`, `_ivVibrate`).
  - `embed-AndroidManifest.xml` — manifiesto embed con Adaptive Icons (`@mipmap/ic_launcher`) y Android App Shortcuts (`@xml/shortcuts`).
  - `embed-res/` — Adaptive Icons centrados a sangre completa (`mipmap-anydpi-v26/`, `mipmap-mdpi`..`xxxhdpi/`, `values/ic_launcher_background.xml`) y `xml/shortcuts.xml` (*"Opciones del Launcher"*).
- **`scripts/`:**
  - `build_luajit.sh` — compila LuaJIT v2.1 (`ROLLING`, GC64/FR2) en estático (`-fPIC`) para `arm64-v8a`, `armeabi-v7a` y `x86_64`.
  - `build_apk.sh` — aplica automáticamente `patches/` + `patches/embed-res/`, empaqueta `launcher/` en `game.love` y compila el APK (`embed`/`normal`, `debug`/`release`).

---

## 2. Historial de versiones

### `v0.4.1`
- **Aim Assist / Auto-Apuntado reescrito sobre el bytecode real de Intravenous:**
  - Hook directo sobre `playerState:handleJoyCamera(dt)` para inyectar la asistencia **dentro** de `handleCamera(dt)` justo antes de `camera:mousePosition()`, `actor:setLookDelta()`, `actor:approachLookAngle()` y el disparo (evitando que `handleJoyCamera` sobreescribiera la retícula cada frame).
  - Descubrimiento de enemigos combinando `player.losList` + `player.quadtree:query(...)` con verificación nativa de línea de visión real mediante `player:runGenericRaycast()` (cubre 360° en pantalla sin atravesar jamás paredes).
  - Modo **`Auto-Apuntado`** siempre activo sobre enemigos visibles en LOS (sin exigir mantener LT ni mover el stick derecho; mover el stick derecho permite cambiar de objetivo fácilmente) y modo **`Suave`** con magnetismo progresivo.
  - Diagnóstico compacto `AA:<modo> h= l= v= t=` visible en el `Debug FPS/Res HUD` opcional.

### `v0.4.0` (verificado en dispositivo real salvo Aim Assist)
- **Aim Assist corregido definitivamente:** eliminado el guard invertido `if player.inputEnabled == false` (en el bytecode de Intravenous `player.inputEnabled` es `false` durante la partida normal, lo que impedía que el asistente se ejecutara).
- **Barra de carga en vivo al iniciar el juego:** sustituye la pantalla en negro durante el arranque por una pantalla táctica con progreso real de carga de módulos y compilación de los 49 shaders (`0% → 100%`).
- **Vibración real en Android (háptica con intensidad):** implementado `vibrateAmplitude` con `VibrationEffect.createOneShot` (API 26+) y parcheado el metatable de `Joystick` (`isVibrationSupported`/`setVibration`) para enrutar la vibración del juego al motor háptico de la consola/móvil respetando la opción *Vibración* del menú del juego.
- **Soporte para Mods Locales:** `getWorkingDirectory` apunta a `saveDir` en Android, `setCurrentDirectory`/`clearCurrentDirectory` montan y desmontan realmente cada carpeta de mod con PhysFS (`_ivMountExternal`), y se añade **`Import Local Mod (.zip)`** en *Opciones del Launcher* para instalar mods locales en `mods/` con 1 toque.
- **Botón `Exit / Salir` en el Launcher:** añadido al final del menú de *Opciones del Launcher*.

### `v0.3.0` (verificado en dispositivo real)
- Opción nativa **`Asistente de apuntado`** integrada dentro de `Opciones → Mando` del juego.
- Exportar e Importar partidas (`.zip`) mediante Android SAF desde *Opciones del Launcher*.

### `v0.2.0` (verificado en dispositivo real)
- Arranque directo en 0 s sin doble montaje + reempaquetado `STORED` sin compresión al importar.
- Android App Shortcut (*"Opciones del Launcher"* manteniendo pulsado el icono).
- Suspensión y minimizado reales con `alcDevicePauseSOFT`/`ResumeSOFT` + `love.focus`/`love.visible`.
- Cierre completo con `finishAndRemoveTask()` + salida limpia del proceso.
- Icono Android Adaptive Icon centrado sin márgenes blancos.
- Build 100 % reproducible en `scripts/build_apk.sh`.

---

## 3. Próximos pasos sugeridos

- Probar en dispositivo real `v0.4.0`: Aim Assist en combate (`Suave` y `Auto-Apuntado`), barra de carga al iniciar, vibración háptica y carga de Mods Locales.
- Generar APK Release firmado y limpiar las ramas temporales `test-builds/*` al publicar la Release oficial en GitHub.
