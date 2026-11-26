# Estado del Proyecto — Intravenous (Steam) para Android

> **Versión actual:** `v0.2.0` (rama `main`, `versionCode 2`)  
> **Arquitectura:** Motor + Launcher independiente (`com.juanmote.intravenous`). Cero archivos con copyright del juego en el repositorio ni en el APK; el usuario aporta su propio `intravenous.exe` de Steam.

---

## 1. Estructura del Repositorio (`Juanmote/intravenous`)

- **Submódulo `love-android`:** fijado en tag `11.4` (`git submodule update --init --recursive`).
- **`launcher/`:** código Lua del launcher y capas de compatibilidad:
  - `conf.lua` — configuración de LÖVE (`t.modules.physics = true`, `width = 0`, `height = 0`, `usedpiscale = false`).
  - `main.lua` — arranque directo en 0 s, selector SAF, suspensión/reanudación (`love.focus`/`love.visible`), cierre completo (`love.quit` + `_ivForceExit`), gestión de errores y hooks de juego.
  - `modules/exe_mounter.lua` — detección de almacenamiento (prioriza MicroSD), montaje directo en raíz (`""`) en un solo paso sin doble montaje.
  - `modules/aim_assist.lua` — asistente de apuntado / auto-apuntado configurable (`OFF` / `SOFT` / `LOCK`) usando la lista nativa de línea de visión (`playerActor.losList`), respetando paredes y filtrando enemigos muertos o inconscientes.
  - `modules/steam_stub.lua` — shim Win32 `ffi.C.GetUserDefaultUILanguage()` (`0x040A`), `ffi.metatype` idempotente; deja ejecutar `game/steam_envinit.lua` y `game/steam.lua` de forma nativa.
  - `modules/android_compat.lua` — resolución fullscreen nativa (16:9, 4:3, 1:1), fallback de formatos de canvas (`rg11b10f -> rgba16f -> rgba8 -> normal`), polyfills de `love.filesystem.*CurrentDirectory`, inyección de las 17 definiciones `struct ImageData_Pixel_*` y shims en el hilo principal y en todos los `love.thread`.
  - `modules/shader_compat.lua` — parcheo dinámico en tiempo de ejecución sobre `love.graphics.newShader` para OpenGL ES 3.0 (49/49 shaders compatibles).
  - `modules/touch_controls.lua` — controles táctiles translúcidos (cruceta 8 direcciones, stick derecho, botones tácticos + botón rápido `AA` de Aim Assist) con ocultación automática al detectar mando físico.
  - `modules/bytecode_diag.lua` — diagnóstico de entorno y bytecode LuaJIT.
- **`patches/`:**
  - `love-android-embed.patch` — `app/build.gradle` (`com.juanmote.intravenous`, `0.2.0`) y `GameActivity.java` (SAF con reempaquetado `STORED` sin compresión, `nativePauseAudio`/`nativeResumeAudio` en `onPause`/`onResume`, `ACTION_OPEN_LAUNCHER`, `forceIvExit`).
  - `love-core-android-saf.patch` — `Audio.cpp` (`alcDevicePauseSOFT`/`alcDeviceResumeSOFT` en Android), `android.cpp`/`android.h` y `wrap_Filesystem.cpp` (`_ivMountExternal`, `_ivGetStorageDirs`, `_ivPickGameFile`, `_ivShouldOpenLauncher`, `_ivForceExit`).
  - `embed-AndroidManifest.xml` — manifiesto embed con Adaptive Icons (`@mipmap/ic_launcher`) y Android App Shortcuts (`@xml/shortcuts`).
  - `embed-res/` — Adaptive Icons centrados a sangre completa (`mipmap-anydpi-v26/`, `mipmap-mdpi`..`xxxhdpi/`, `values/ic_launcher_background.xml`) y `xml/shortcuts.xml` (*"Opciones del Launcher"*).
- **`scripts/`:**
  - `build_luajit.sh` — compila LuaJIT v2.1 (`ROLLING`, GC64/FR2) en estático (`-fPIC`) para `arm64-v8a`, `armeabi-v7a` y `x86_64`.
  - `build_apk.sh` — aplica automáticamente `patches/` + `patches/embed-res/`, empaqueta `launcher/` en `game.love` y compila el APK (`embed`/`normal`, `debug`/`release`).

---

## 2. Novedades de `v0.2.0`

- **Arranque directo (0 s) y carga más rápida:**
  - Eliminada la pantalla splash de 1,35 s y el doble montaje del ZIP (`"iv"` -> `""`); ahora monta directamente en `""` en un solo paso y arranca el juego al instante.
  - Al importar `intravenous.exe`, `GameActivity.java` reempaqueta automáticamente el payload como **ZIP sin compresión (`STORED`, nivel 0)** en un solo paso de streaming (+16,8 MB totales, ~3 %), eliminando la descompresión `zlib` de 1.860 archivos en cada arranque. *(Si ya tenías instalado el ZIP de v0.1.0, basta con abrir Opciones del Launcher -> "Change / Re-optimize intravenous.exe" una sola vez para regenerarlo en formato `STORED`).*
- **Acceso a Opciones del Launcher sin estorbar:**
  - **Android App Shortcut**: mantén pulsado el icono de Intravenous en tu lanzador/escritorio Android -> **"Opciones del Launcher"**.
- **Suspensión y minimizado reales (sin música de fondo):**
  - Implementado `alcDevicePauseSOFT` / `alcDeviceResumeSOFT` en OpenAL-soft (`Audio.cpp`) invocado desde `GameActivity.onPause()` / `onResume()`, reforzado en Lua con `love.focus` / `love.visible` (pausa fuentes de audio y congela `love.update` mientras está en segundo plano).
- **Cierre completo al salir del juego:**
  - Hook de `love.quit` que deja guardar al juego, detiene el audio e invoca `forceIvExit()` (`finishAndRemoveTask()` + cierre limpio del proceso) para que ningún hilo secundario (`pathfinder`, `radiosity`, `music`) deje la app colgada.
- **Icono Adaptive Icon centrado sin márgenes blancos:**
  - `mipmap-anydpi-v26/ic_launcher.xml` y `ic_launcher_round.xml` con fondo oscuro `#14181E` y foreground centrado a sangre completa en todas las densidades (`mdpi` a `xxxhdpi`).
- **Asistente de apuntado / Auto-Apuntado (`OFF` / `SOFT` / `LOCK`):**
  - Nuevo módulo `launcher/modules/aim_assist.lua` usando `playerActor.losList` (solo enemigos vivos, conscientes y en línea de visión; nunca apunta a través de paredes).
  - Funciona con mando físico y controles táctiles.
  - Conmutable en caliente con **`L3 + R3`** en mando, botón táctil **`AA`** (esquina superior izquierda) o desde *Opciones del Launcher*.
- **Build 100 % reproducible:** `scripts/build_apk.sh` aplica automáticamente todos los parches y recursos.

---

## 3. Próximos pasos sugeridos

- Validar `v0.2.0` en dispositivo real (Odin 3, Retroid Pocket Classic / 476H / RG Rotate y móvil táctil).
- Ajustar parámetros finos de Aim Assist (cono/fuerza en `SOFT`/`LOCK`) según sensaciones reales en partida.
- Generar APK Release firmado y limpiar la rama temporal `test-builds/v0.0.1-test` cuando se publique la Release oficial en GitHub.
