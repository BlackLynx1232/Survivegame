# vendor/windows-x86_64

Готовая сборка для Windows x86_64:

- `SurviveGame.exe` — лаунчер приложения (GUI, запускает `bin\run.bat` рядом с
  собой и возвращает код выхода игры). Исходник: `bin/launcher-windows.c`.
- `survive_engine.dll` — Rust-движок для Windows x86_64 (Ruby 3.3, x64-mingw-ucrt),
  кросс-собранный на Linux (Rust target `x86_64-pc-windows-gnu` + MinGW-w64 UCRT
  + заголовки/импорт-библиотека RubyInstaller 3.3.14). На Windows Ruby грузит
  расширения с `DLEXT=.so`, поэтому `bin/package-release-windows` кладёт рядом
  копию `survive_engine.so` (тот же PE DLL); `lib/survive_engine.rb` умеет
  создать её сам при первом запуске.

Пересборка на Windows (нужны CRuby 3.3 x64, Rust, VS Build Tools, `libclang`):

```bat
bin\build-vendor.bat          rem положит survive_engine.dll в этот каталог
bin\package-release.bat       rem соберёт dist\SurviveGame-windows-x86_64\SurviveGame.exe
```

Кросс-сборка движка и пакета на Linux и запуск через Wine:

```sh
bash bin/build-rust-engine-windows  # пересборка vendor/windows-x86_64/survive_engine.dll (MinGW-w64 UCRT)
bash bin/package-release-windows   # dist/SurviveGame-windows-x86_64 + .zip (с портативным Ruby и гемами)
bash bin/run-wine                  # запуск dist/SurviveGame-windows-x86_64/SurviveGame.exe через Wine
```
