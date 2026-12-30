@echo off
rem Собирает переносимую папку и zip для Windows:
rem   dist\SurviveGame-windows-<arch>\        - готовая папка
rem   dist\SurviveGame-windows-<arch>.zip     - архив
rem Собирать нужно на Windows (гемы с нативными расширениями под Windows
rem ставятся только там). Запуск: bin\package-release.bat
setlocal EnableDelayedExpansion
set "ROOT=%~dp0.."
cd /d "%ROOT%"
if "%RUBY%"=="" set "RUBY=ruby"
if "%CARGO%"=="" set "CARGO=cargo"

if "%PROCESSOR_ARCHITECTURE%"=="ARM64" (set "ARCH=arm64") else (set "ARCH=x86_64")
set "APPNAME=SurviveGame-windows-%ARCH%"
set "OUT=%ROOT%\dist"
set "STAGE=%OUT%\%APPNAME%"
set "ENGINE_NAME=survive_engine.dll"

for /f "delims=" %%i in ('"%RUBY%" -rrbconfig -e "print RbConfig::CONFIG['ruby_version']" 2^>nul') do set "RUBY_ABI=%%i"
if "%RUBY_ABI%"=="" (
  echo CRuby ^(ruby^) not found
  exit /b 1
)

set "ENGINE_SRC="
if exist "%ROOT%\vendor\windows-%ARCH%\%ENGINE_NAME%" set "ENGINE_SRC=%ROOT%\vendor\windows-%ARCH%\%ENGINE_NAME%"
if not defined ENGINE_SRC if exist "%ROOT%\rust_engine\target\release\%ENGINE_NAME%" set "ENGINE_SRC=%ROOT%\rust_engine\target\release\%ENGINE_NAME%"
if not defined ENGINE_SRC (
  echo Rust engine not found, building...
  call "%ROOT%\bin\build-rust-engine.bat"
  if exist "%ROOT%\rust_engine\target\release\%ENGINE_NAME%" set "ENGINE_SRC=%ROOT%\rust_engine\target\release\%ENGINE_NAME%"
)
if not defined ENGINE_SRC (
  echo Rust engine not found; build it first: bin\build-rust-engine.bat
  exit /b 1
)

if exist "%STAGE%" rmdir /s /q "%STAGE%"
mkdir "%STAGE%"
mkdir "%STAGE%\bin"
mkdir "%STAGE%\rust_engine"
mkdir "%STAGE%\vendor\windows-%ARCH%"
mkdir "%STAGE%\vendor\gems"

for %%D in (lib assets locales test) do (
  if exist "%ROOT%\%%D" xcopy "%ROOT%\%%D" "%STAGE%\%%D" /E /I /Q /Y >nul
)
for %%F in (README.md Gemfile Gemfile.lock Game.png Survive.png Survive-menu.png Survive-small.png) do (
  if exist "%ROOT%\%%F" copy /Y "%ROOT%\%%F" "%STAGE%\" >nul
)
for %%F in ("%ROOT%\README.*.md") do copy /Y "%%~fF" "%STAGE%\" >nul
for %%F in (run run.bat build-rust-engine build-rust-engine.bat check-locales build-vendor build-vendor.bat build-windows-launcher.bat launcher-windows.c build-macos-app build-macos-icon) do (
  if exist "%ROOT%\bin\%%F" copy /Y "%ROOT%\bin\%%F" "%STAGE%\bin\" >nul
)
for %%D in (src native shaders) do (
  if exist "%ROOT%\rust_engine\%%D" xcopy "%ROOT%\rust_engine\%%D" "%STAGE%\rust_engine\%%D" /E /I /Q /Y >nul
)
for %%F in (Cargo.toml Cargo.lock build.rs) do (
  if exist "%ROOT%\rust_engine\%%F" copy /Y "%ROOT%\rust_engine\%%F" "%STAGE%\rust_engine\" >nul
)
copy /Y "%ENGINE_SRC%" "%STAGE%\vendor\windows-%ARCH%\%ENGINE_NAME%" >nul

rem Full Windows application launcher: SurviveGame.exe next to bin\run.bat.
set "LAUNCHER=%STAGE%\SurviveGame.exe"
if exist "%ROOT%\vendor\windows-%ARCH%\SurviveGame.exe" copy /Y "%ROOT%\vendor\windows-%ARCH%\SurviveGame.exe" "%LAUNCHER%" >nul
if not exist "%LAUNCHER%" if exist "%ROOT%\bin\launcher-windows.c" (
  where gcc >nul 2>nul
  if not errorlevel 1 gcc -O2 -s -mwindows -o "%LAUNCHER%" "%ROOT%\bin\launcher-windows.c" >nul 2>nul
)
if not exist "%LAUNCHER%" if exist "%ROOT%\bin\launcher-windows.c" (
  where cl >nul 2>nul
  if not errorlevel 1 cl /nologo /O2 /Fe:"%LAUNCHER%" "%ROOT%\bin\launcher-windows.c" user32.lib /link /SUBSYSTEM:WINDOWS >nul 2>nul
)
if not exist "%LAUNCHER%" echo SurviveGame.exe launcher is missing; the package can still start via bin\run.bat

set "GEMS_SRC="
if defined BUNDLE_PATH if exist "%BUNDLE_PATH%\gems" set "GEMS_SRC=%BUNDLE_PATH%"
if not defined GEMS_SRC if exist "%ROOT%\vendor\gems\gems" set "GEMS_SRC=%ROOT%\vendor\gems"
if not defined GEMS_SRC if exist "%ROOT%\vendor\gems\ruby\%RUBY_ABI%\gems" set "GEMS_SRC=%ROOT%\vendor\gems\ruby\%RUBY_ABI%"
if not defined GEMS_SRC if exist "%USERPROFILE%\.gem\ruby\%RUBY_ABI%\gems" set "GEMS_SRC=%USERPROFILE%\.gem\ruby\%RUBY_ABI%"

if defined GEMS_SRC (
  xcopy "%GEMS_SRC%" "%STAGE%\vendor\gems" /E /I /Q /Y >nul
) else (
  echo Ruby gems bundle not found, installing with Bundler into package...
  where bundle >nul 2>nul
  if errorlevel 1 (
    echo Bundler not found. Run: gem install bundler ^&^& bundle install
    exit /b 1
  )
  set "BUNDLE_PATH=%STAGE%\vendor\gems"
  call bundle install
  if errorlevel 1 (
    echo Could not install Ruby gems
    exit /b 1
  )
)
if not exist "%STAGE%\vendor\gems\gems" (
  if exist "%STAGE%\vendor\gems\ruby\%RUBY_ABI%\gems" (
    xcopy "%STAGE%\vendor\gems\ruby\%RUBY_ABI%" "%STAGE%\vendor\gems" /E /I /Q /Y >nul
    rmdir /s /q "%STAGE%\vendor\gems\ruby"
  )
)
if not exist "%STAGE%\vendor\gems\gems" (
  echo Ruby gems bundle has unexpected layout: %STAGE%\vendor\gems
  exit /b 1
)
if exist "%STAGE%\vendor\gems\cache" rmdir /s /q "%STAGE%\vendor\gems\cache"
if exist "%STAGE%\vendor\gems\doc" rmdir /s /q "%STAGE%\vendor\gems\doc"
if exist "%STAGE%\vendor\gems\build_info" rmdir /s /q "%STAGE%\vendor\gems\build_info"
del /s /q "%STAGE%\vendor\gems\mkmf.log" >nul 2>nul
del /s /q "%STAGE%\vendor\gems\gem_make.out" >nul 2>nul

if exist "%OUT%\%APPNAME%.zip" del /q "%OUT%\%APPNAME%.zip"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path '%STAGE%' -DestinationPath '%OUT%\%APPNAME%.zip' -Force"
if errorlevel 1 (
  echo Could not create zip archive
  exit /b 1
)
echo Portable package ready:
echo   folder: %STAGE%
echo   zip: %OUT%\%APPNAME%.zip
endlocal
