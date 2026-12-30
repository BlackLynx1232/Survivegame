# vendor/windows-arm64

Готовая сборка для Windows ARM64:

- `SurviveGame.exe` — лаунчер приложения (ARM64 PE, GUI; запускает `bin\run.bat`).
  Исходник: `bin/launcher-windows.c`.
- `survive_engine.dll` — Rust-движок для Windows ARM64. Собирается на Windows
  ARM64 (или кросс-сборкой) командой `bin\build-vendor.bat`; готовый файл
  кладётся в этот каталог.
