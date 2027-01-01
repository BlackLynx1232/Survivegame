@echo off
rem Запуск игры для Windows.
setlocal EnableExtensions EnableDelayedExpansion
set "ROOT=%~dp0.."
cd /d "%ROOT%"
if "%RUBY%"=="" if exist "%ROOT%\runtime\ruby\bin\ruby.exe" set "RUBY=%ROOT%\runtime\ruby\bin\ruby.exe"
if "%RUBY%"=="" set "RUBY=ruby"
if "%PROCESSOR_ARCHITECTURE%"=="ARM64" (set "ARCH=arm64") else (set "ARCH=x86_64")
set "ENGINE=%ROOT%\rust_engine\target\release\survive_engine.dll"
if not exist "%ENGINE%" (
  if exist "%ROOT%\vendor\windows-%ARCH%\survive_engine.dll" (
    if not exist "%ROOT%\rust_engine\target\release" mkdir "%ROOT%\rust_engine\target\release"
    copy /Y "%ROOT%\vendor\windows-%ARCH%\survive_engine.dll" "%ENGINE%" >nul
    if exist "%ROOT%\vendor\windows-%ARCH%\survive_engine.so" copy /Y "%ROOT%\vendor\windows-%ARCH%\survive_engine.so" "%ROOT%\rust_engine\target\release\survive_engine.so" >nul
    echo Using prebuilt Rust engine: vendor\windows-%ARCH%\survive_engine.dll
  ) else (
    echo Rust engine is not built, building automatically...
    call "%ROOT%\bin\build-rust-engine.bat"
  )
)
if not exist "%ENGINE%" (
  echo Rust engine is not built and could not be built.
  echo Install Visual Studio Build Tools with the "Desktop development with C++" workload,
  echo or put a prebuilt DLL into vendor\windows-%ARCH%\survive_engine.dll.
  exit /b 1
)
set "PGEMS="
if exist "%ROOT%\vendor\gems\gems" set "PGEMS=%ROOT%\vendor\gems"
if not defined PGEMS (
  for /f "delims=" %%i in ('"%RUBY%" -rrbconfig -e "print RbConfig::CONFIG['ruby_version']" 2^>nul') do set "RUBY_ABI=%%i"
  if exist "%ROOT%\vendor\gems\ruby\!RUBY_ABI!\gems" set "PGEMS=%ROOT%\vendor\gems\ruby\!RUBY_ABI!"
)
if defined PGEMS (
  set "GEM_HOME=%PGEMS%"
  set "GEM_PATH=%PGEMS%"
  set "BUNDLE_PATH=%PGEMS%"
  "%RUBY%" lib\main.rb
  exit /b
)
"%RUBY%" lib\main.rb
endlocal
