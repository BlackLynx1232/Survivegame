# vendor/windows-x86_64

Готовая сборка для Windows x86_64:

- `SurviveGame.exe` — лаунчер приложения (GUI, запускает `bin\run.bat` рядом с
  собой и возвращает код выхода игры). Исходник: `bin/launcher-windows.c`.
- `survive_engine.dll` — Rust-движок. Собирается только на Windows (нужны CRuby
  3.3 x64 с заголовками, Rust, Visual Studio Build Tools с C++ и `libclang`):

```bat
bin\build-vendor.bat          rem положит survive_engine.dll в этот каталог
bin\package-release.bat       rem соберёт dist\SurviveGame-windows-x86_64\SurviveGame.exe
```

`SurviveGame.exe` можно пересобрать из исходника: `bin\build-windows-launcher.bat`
(или взять готовый из `.github/workflows/vendor.yml`).
