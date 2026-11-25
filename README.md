# Intravenous — Android Port (Engine + Launcher)

Port no oficial de **Intravenous** (Steam) para Android utilizando el enfoque **motor + launcher**.

> **Aviso legal:** Este repositorio y los APKs generados **no contienen ningún archivo con copyright** de Intravenous (ni código del juego, ni gráficos, ni audio, ni mapas). El usuario debe aportar su propia copia legal de `intravenous.exe` (Steam).

## Requisitos verificados del juego (Steam)
- **Motor:** LÖVE 11.4
- **LuaJIT:** `LuaJIT 2.1.ROLLING` (cabecera de bytecode `1B 4C 4A 02 08` — LuaJIT 2.1, GC64/FR2, little-endian, compatible con `arm64-v8a`)
- **Empaquetado:** `intravenous.exe` es un ejecutable fusionado con un archivo ZIP a partir del offset `70656`.

## Dispositivos objetivo
- Consolas Android con mando físico (Odin 3, Retroid Pocket Classic, 476H, RG Rotate — pantallas de 16:9 a 4:3 y 1:1).
- Teléfonos Android (controles táctiles virtuales que se ocultan automáticamente al detectar un mando físico).

## Estructura del repositorio
- `love-android/` — Submódulo de [love2d/love-android](https://github.com/love2d/love-android) fijado en el tag `11.4`.
- `scripts/build_luajit.sh` — Compila LuaJIT rama `v2.1` en modo estático (`arm64-v8a` API 21, `armeabi-v7a` API 16, `x86_64` API 21) e instala `libluajit.a` y las cabeceras en `love-android`.
- `scripts/build_apk.sh` — Compila el APK (`normal` o `embed`, `debug` o `release`) usando JDK 17 y Android SDK 31 / NDK 21.3.6528147.
- `launcher/` — Launcher LÖVE sin assets propietarios:
  - Selector y montador de `intravenous.exe` (con detección automática del offset ZIP).
  - Modo diagnóstico de bytecode LuaJIT 2.1 (verifica cabecera `1B 4C 4A 02 08` y prueba `loadstring` sobre el bytecode del juego).
  - Stub de Steam (`steam_api64` vía FFI y módulos `game/steam`).
  - Controles táctiles con autodetección de mando físico.

## Compilación local
```bash
git submodule update --init --recursive
./scripts/build_luajit.sh
./scripts/build_apk.sh normal debug   # APK base (assembleNormalNoRecordDebug)
./scripts/build_apk.sh embed debug    # APK con launcher integrado (assembleEmbedNoRecordDebug)
```
