# Estado del Proyecto — Intravenous (Steam) para Android

> **Versión actual:** `v0.3.0` (rama `main`, `versionCode 3`)  
> **Arquitectura:** Motor + Launcher independiente (`com.juanmote.intravenous`). Cero archivos con copyright del juego en el repositorio ni en el APK; el usuario aporta su propio `intravenous.exe` de Steam.

---

## 1. Estructura del Repositorio (`Juanmote/intravenous`)

- **Submódulo `love-android`:** fijado en tag `11.4` (`git submodule update --init --recursive`).
- **`launcher/`:** código Lua del launcher y capas de compatibilidad:
  - `conf.lua` — configuración de LÖVE (`t.modules.physics = true`, `width = 0`, `height = 0`, `usedpiscale = false`).
  - `main.lua` — arranque directo en 0 s, selector SAF, exportar/importar partidas `.zip`, suspensión/reanudación (`love.focus`/`love.visible`), cierre completo (`love.quit` + `_ivForceExit`), gestión de errores y hooks de juego.
  - `modules/exe_mounter.lua` — detección de almacenamiento (prioriza MicroSD), montaje directo en raíz (`""`) en un solo paso sin doble montaje.
  - `modules/aim_assist.lua` — asistente de apuntado / auto-apuntado real (`OFF` / `Suave` / `Auto-Apuntado`) que magnetiza/fija directamente la retícula nativa (`camera:setMousePosition`) sobre enemigos vivos y conscientes en línea de visión (`playerActor.losList`), con rombo indicador táctico y **opción integrada de forma nativa dentro del menú del juego (`Opciones → Mando → Asistente de apuntado`)**.
  - `modules/steam_stub.lua` — shim Win32 `ffi.C.GetUserDefaultUILanguage()` (`0x040A`), `ffi.metatype` idempotente; deja ejecutar `game/steam_envinit.lua` y `game/steam.lua` de forma nativa.
  - `modules/android_compat.lua` — resolución fullscreen nativa (16:9, 4:3, 1:1), fallback de formatos de canvas (`rg11b10f -> rgba16f -> rgba8 -> normal`), polyfills de `love.filesystem.*CurrentDirectory`, inyección de las 17 definiciones `struct ImageData_Pixel_*` y shims en el hilo principal y en todos los `love.thread`.
  - `modules/shader_compat.lua` — parcheo dinámico en tiempo de ejecución sobre `love.graphics.newShader` para OpenGL ES 3.0 (49/49 shaders compatibles).
  - `modules/touch_controls.lua` — controles táctiles translúcidos (cruceta 8 direcciones, stick derecho, botones tácticos + botón rápido `AA` de Aim Assist) con ocultación automática al detectar mando físico.
  - `modules/bytecode_diag.lua` — diagnóstico de entorno y bytecode LuaJIT.
- **`patches/`:**
  - `love-android-embed.patch` — `app/build.gradle` (`com.juanmote.intravenous`, `0.3.0`) y `GameActivity.java` (SAF con reempaquetado `STORED` sin compresión, SAF Exportar/Importar partidas `.zip`, `nativePauseAudio`/`nativeResumeAudio` en `onPause`/`onResume`, `ACTION_OPEN_LAUNCHER`, `forceIvExit`).
  - `love-core-android-saf.patch` — `Audio.cpp` (`alcDevicePauseSOFT`/`alcDeviceResumeSOFT` en Android), `android.cpp`/`android.h` y `wrap_Filesystem.cpp` (`_ivMountExternal`, `_ivGetStorageDirs`, `_ivPickGameFile`, `_ivShouldOpenLauncher`, `_ivForceExit`, `_ivExportSaves`, `_ivImportSaves`, `_ivGetSaveTransferStatus`).
  - `embed-AndroidManifest.xml` — manifiesto embed con Adaptive Icons (`@mipmap/ic_launcher`) y Android App Shortcuts (`@xml/shortcuts`).
  - `embed-res/` — Adaptive Icons centrados a sangre completa (`mipmap-anydpi-v26/`, `mipmap-mdpi`..`xxxhdpi/`, `values/ic_launcher_background.xml`) y `xml/shortcuts.xml` (*"Opciones del Launcher"*).
- **`scripts/`:**
  - `build_luajit.sh` — compila LuaJIT v2.1 (`ROLLING`, GC64/FR2) en estático (`-fPIC`) para `arm64-v8a`, `armeabi-v7a` y `x86_64`.
  - `build_apk.sh` — aplica automáticamente `patches/` + `patches/embed-res/`, empaqueta `launcher/` en `game.love` y compila el APK (`embed`/`normal`, `debug`/`release`).

---

## 2. Historial de versiones

### `v0.3.0`
- **Aim Assist / Auto-Apuntado funcional (corregido tras desensamblar `player_state.lua`):**
  - En `v0.2.0` no actuaba porque Intravenous pasa `setCameraDirection(x, nil)` y `(nil, y)` por separado y apunta mediante `camera:setMousePosition(sx, sy)`.
  - Ahora `aim_assist.lua` corre justo tras `game_update(dt)` y guía directamente `camera:setMousePosition` hacia el enemigo vivo, consciente y en `playerActor.losList` (respetando paredes y funcionando en modo cursor por defecto, Aim Snap, Twin-Stick y controles táctiles), con un sutil indicador romboidal en pantalla sobre el objetivo fijado.
- **Opción nativa dentro del menú del juego:**
  - Inyectado un botón nativo **`Asistente de apuntado`** (`Desactivado` / `Suave` / `Auto-Apuntado`) directamente en **`Opciones → Mando`** (entre *Aim snap mode* y *Twin stick mode*), totalmente navegable con mando y táctil, sincronizado con `L3 + R3` y el botón táctil `AA`.
- **Exportar e Importar Partidas (SAF `.zip`):**
  - Añadidos **`Export Saves (Backup .zip)`** e **`Import Saves (Restore .zip)`** en *Opciones del Launcher* usando el selector nativo de Android (`ACTION_CREATE_DOCUMENT` / `ACTION_OPEN_DOCUMENT`), excluyendo automáticamente `intravenous_payload.zip` y temporales.

### `v0.2.0` (verificado en dispositivo real)
- Arranque directo en 0 s sin doble montaje + reempaquetado `STORED` sin compresión al importar.
- Android App Shortcut (*"Opciones del Launcher"* manteniendo pulsado el icono).
- Suspensión y minimizado reales con `alcDevicePauseSOFT`/`ResumeSOFT` + `love.focus`/`love.visible`.
- Cierre completo con `finishAndRemoveTask()` + salida limpia del proceso.
- Icono Android Adaptive Icon centrado sin márgenes blancos.
- Build 100 % reproducible en `scripts/build_apk.sh`.

---

## 3. Próximos pasos sugeridos

- Probar en dispositivo real el nuevo **Aim Assist** (tanto su comportamiento en combate en modos `Suave` y `Auto-Apuntado` como su opción dentro de `Opciones → Mando`) y el **Exportar/Importar partidas**.
- Generar APK Release firmado y limpiar las ramas temporales `test-builds/*` al publicar la Release oficial en GitHub.
