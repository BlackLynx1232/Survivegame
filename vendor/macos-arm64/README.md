# vendor/macos-arm64

Готовая сборка для macOS (Apple Silicon):

- `survive_engine.dylib` и `survive_engine.bundle` — Rust-движок для arm64.
  Собирается на macOS с Xcode Command Line Tools и заголовками CRuby 3.3:

```sh
bash bin/build-vendor        # положит .dylib и .bundle в этот каталог
bash bin/package-release     # соберёт dist/SurviveGame-macos-arm64/SurviveGame.app
```

Приложение — бандл `SurviveGame.app` (собирается скриптом `bin/build-macos-app`).
