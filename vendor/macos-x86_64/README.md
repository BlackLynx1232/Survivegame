# vendor/macos-x86_64

Готовая сборка для macOS (Intel):

- `survive_engine.dylib` и `survive_engine.bundle` — Rust-движок. Собирается на
  macOS с Xcode Command Line Tools и заголовками CRuby 3.3:

```sh
bash bin/build-vendor        # положит .dylib и .bundle в этот каталог
bash bin/package-release     # соберёт dist/SurviveGame-macos-x86_64/SurviveGame.app
```

Приложение для macOS — полноценный бандл `SurviveGame.app` (Info.plist,
иконка `AppIcon.icns`, лаунчер `Contents/MacOS/SurviveGame`, файлы игры в
`Contents/Resources/app/`). Его собирает `bin/build-macos-app` (вызывается из
`bin/package-release`).
