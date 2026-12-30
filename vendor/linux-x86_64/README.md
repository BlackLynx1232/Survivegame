# vendor/linux-x86_64

Готовая сборка для Linux x86_64:

- `survive_engine.so` — Rust-движок (magnus). Пересобирается командой
  `bash bin/build-vendor` (нужны Rust, CRuby 3.3 с заголовками, `libclang` и
  компилятор C); она же обновляет этот файл.
- `bash bin/package-release` собирает
  `dist/SurviveGame-linux-x86_64/` с исполняемым файлом `SurviveGame`
  (запускает `bin/run`) и архивами `.tar.gz` / `.zip`.
