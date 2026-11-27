# Intravenous — Android Port (`v1.1.0`)

Port no oficial de **Intravenous** (Steam) para Android con arquitectura **motor + launcher independiente** (`com.juanmote.intravenous`).

> **Aviso legal:** Este repositorio y los APKs publicados **no contienen ningún archivo con copyright** de Intravenous (ni código del juego, ni gráficos, ni audio, ni mapas). El usuario debe aportar su propia copia legal de `intravenous.exe` de Steam.

---

## Características principales (`v1.1.0`)

- **Arranque rápido optimizado + barra de carga en vivo:** montaje directo sin escaneo (`fast-path`), caché persistente de estrategia de los **49 shaders** (`shader_strategy_cache.txt`, 0 reintentos fallidos en GPU) y desempaquetado directo a carpeta (`game_unpacked/`) para carga instantánea sin parsear el índice ZIP de 525 MB.
- **Importación rápida y soporte MicroSD (Android SAF):** selecciona tu `intravenous.exe` (o `.zip`) con el selector nativo de Android; soporta almacenamiento interno (máxima velocidad) y MicroSD.
- **Compatibilidad gráfica completa (OpenGL ES 3.0):** parcheo dinámico de los **49/49 shaders** del juego, fallback automático de formatos de canvas (`rg11b10f → rgba16f → rgba8 → normal`) y pantalla completa nativa sin bordes en relaciones **16:9, 4:3 y 1:1**.
- **Filtros de imagen y perfiles de color nativos (`Opciones → General`, debajo de *Brillo*):**
  - **6 Filtros:** `Nítido`, `Nítido suavizado`, `Suave`, `Scanlines`, `CRT` y `CRT curvo`.
  - **6 Perfiles de color:** `Original`, `Tele antigua`, `Vivos`, `Nocturna`, `Sepia` y `Pantalla verde`.
  - Implementados en un shader GLSL ES 3.0 de un solo pase con vista previa instantánea y coste cero en `Nítido` + `Original`.
- **Menú de Trucos nativo (`Menú principal → Trucos`, debajo de *Opciones*):**
  - 4 opciones marcables con persistencia y navegación táctil/mando: **`Invulnerable`**, **`Munición infinita`**, **`Desbloquear armas`** y **`Desbloquear niveles`** (no destructivas sobre tus partidas guardadas).
- **Asistente de apuntado / Auto-Apuntado nativo:**
  - Integrado directamente dentro del menú del juego en **`Opciones → Mando → Asistente de apuntado`** (también conmutable en partida con **`L3 + R3`** o el botón táctil `AA`).
  - Tres modos: **`Desactivado`**, **`Suave`** (magnetismo progresivo) y **`Auto-Apuntado`** (fijado automático 360° sobre enemigos visibles).
  - Usa el raycast nativo del juego (`runGenericRaycast`) para verificar línea de visión real: **nunca apunta ni dispara a través de paredes**.
  - Funciona en todos los modos de mando (Cursor, Aim Snap y Twin-Stick) y controles táctiles.
- **Traducción completa a los 8 idiomas del juego:** todas las opciones in-game añadidas (Trucos, Filtro, Colores, Asistente de apuntado y Créditos) se muestran automáticamente en el idioma elegido en Intravenous (`English`, `Español`, `Русский`, `Português (Brasil)`, `Deutsch`, `Türkçe`, `简体中文`, `한국어`).
- **Vibración háptica real en Android:** enruta la vibración del juego al motor háptico del dispositivo/consola mediante `VibrationEffect` con control de intensidad, respetando la opción *Vibración* del menú del juego.
- **Soporte para Mods Locales:** instala mods en formato `.zip` con un toque desde *Opciones del Launcher* (`Import Local Mod (.zip)`) y actívalos en el menú nativo de Mods del juego.
- **Exportar e Importar partidas (`.zip`):** copia de seguridad y restauración completa de tus partidas guardadas mediante Android SAF desde *Opciones del Launcher*.
- **Controles táctiles virtuales translúcidos:** cruceta 8 direcciones, stick derecho y botones tácticos que se **ocultan automáticamente** al detectar un mando físico.
- **Android App Shortcut:** mantén pulsado el icono de la app en el launcher de Android y selecciona ***"Opciones del Launcher"*** para entrar directamente al menú de configuración (cambiar `.exe`, exportar/importar partidas, instalar mods, HUD de depuración, etc.).
- **Suspensión y cierre limpios:** pausa real de OpenAL (`alcDevicePauseSOFT`/`ResumeSOFT`) al suspender/minimizar y cierre limpio del proceso al pulsar *Salir*.

---

## Instalación y primeros pasos

1. Descarga el último APK (`intravenous-android-v1.1.0.apk`) desde la sección [**Releases**](https://github.com/Juanmote/intravenous/releases).
2. Copia el archivo `intravenous.exe` de tu instalación legal de Steam al almacenamiento interno o MicroSD de tu dispositivo Android.
3. Abre **Intravenous**, pulsa **`SELECT intravenous.exe / .zip`** y selecciona tu archivo.
4. Una vez optimizado, el juego arrancará automáticamente. En futuros inicios entrará directo al juego (puedes volver al menú en cualquier momento manteniendo pulsado el icono de la app → *Opciones del Launcher*).

---

## Dispositivos objetivo

- Consolas Android con mando físico (Odin 3, Retroid Pocket, Anbernic, etc. — pantallas 16:9, 4:3 y 1:1).
- Teléfonos y tablets Android (con controles táctiles integrados o mando Bluetooth/USB).

---

## Requisitos técnicos verificados

- **Motor:** LÖVE 11.4 (`love-android` tag `11.4`)
- **LuaJIT:** `LuaJIT 2.1.ROLLING` (GC64/FR2, bytecode `1B 4C 4A 02 08`, compilado para `arm64-v8a`, `armeabi-v7a` y `x86_64`)
- **Empaquetado Steam:** ejecutable fusionado con ZIP desde offset `70656`.

---

## Estructura del repositorio

- `love-android/` — Submódulo de [love2d/love-android](https://github.com/love2d/love-android) fijado en el tag `11.4`.
- `launcher/` — Código Lua del launcher y capas de compatibilidad (`main.lua`, `conf.lua` y `modules/`):
  - `i18n.lua` — Localización completa en los 8 idiomas de Intravenous para todas las opciones in-game añadidas.
  - `game_extras.lua` — Créditos (`- Ported by Juanmote -`) y menú nativo de Trucos debajo de Opciones.
  - `post_fx.lua` — Shader GLSL ES 3.0 con 6 filtros y 6 perfiles de color integrado en `Opciones → General` debajo de Brillo.
  - `exe_mounter.lua` — Detección de almacenamiento (MicroSD) y montaje directo en raíz.
  - `aim_assist.lua` — Asistente de apuntado / Auto-Apuntado con hook en `handleJoyCamera` + raycast LOS + opción nativa en menú.
  - `android_compat.lua` — Fullscreen nativo, fallbacks de canvas, vibración háptica Android, soporte de Mods Locales y shims FFI/`love.thread`.
  - `shader_compat.lua` — Parcheo dinámico de shaders GLSL para OpenGL ES 3.0 con caché de estrategias.
  - `steam_stub.lua` — Stub Win32/Steam FFI.
  - `touch_controls.lua` — Controles táctiles translúcidos con autodetección de mando físico.
  - `bytecode_diag.lua` — Diagnóstico de entorno y bytecode LuaJIT.
- `patches/` — Parches reproducibles para `love-android`, `love` core (SAF, OpenAL pause/resume, vibración háptica, Mods/Saves ZIP), Adaptive Icons y App Shortcuts.
- `scripts/` — `build_luajit.sh` y `build_apk.sh` para compilación 100 % reproducible.
- `.github/workflows/build-apk.yml` — Workflow de GitHub Actions para compilar y firmar Releases automáticamente.

---

## Compilación local

```bash
git submodule update --init --recursive
./scripts/build_luajit.sh
./scripts/build_apk.sh embed release   # APK Release (assembleEmbedNoRecordRelease)
./scripts/build_apk.sh embed debug     # APK Debug   (assembleEmbedNoRecordDebug)
```
