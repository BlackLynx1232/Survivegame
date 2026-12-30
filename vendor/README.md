# vendor/

Готовые сборки движка и лаунчеров для каждой платформы. Лаунчеры и упаковка
берут файлы отсюда, поэтому игру можно запускать и собирать без Rust-тулчейна.

| Каталог | Что содержит | Как получить |
| --- | --- | --- |
| `linux-x86_64/` | `survive_engine.so` | `bash bin/build-vendor` (Linux x86_64) |
| `windows-x86_64/` | `survive_engine.dll`, `SurviveGame.exe` | `bin\build-vendor.bat` (Windows x86_64) |
| `windows-arm64/` | `survive_engine.dll`, `SurviveGame.exe` | `bin\build-vendor.bat` (Windows ARM64) |
| `macos-x86_64/` | `survive_engine.dylib`, `survive_engine.bundle` | `bash bin/build-vendor` (macOS Intel) |
| `macos-arm64/` | `survive_engine.dylib`, `survive_engine.bundle` | `bash bin/build-vendor` (macOS Apple Silicon) |

Движок — нативная библиотека Ruby (magnus), поэтому его нельзя собрать
кроссплатформенно: на каждой ОС нужны свои заголовки CRuby и системный
компилятор. Лаунчеры же готовы заранее: `SurviveGame.exe` (Windows GUI,
`bin/launcher-windows.c`) и `SurviveGame.app` (macOS-бандл, собирается
скриптом `bin/build-macos-app`).

Сборка всех платформ автоматически выполняется в CI:
`.github/workflows/vendor.yml` (артефакты `vendor/<os>-<arch>/` и готовые
приложения в `dist/`).
