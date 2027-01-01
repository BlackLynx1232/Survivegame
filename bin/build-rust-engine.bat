@echo off
rem Сборка Rust-движка для Windows.
setlocal
set "ROOT=%~dp0.."
if "%RUBY%"=="" set "RUBY=ruby"
if "%CARGO%"=="" set "CARGO=cargo"
where %CARGO% >nul 2>nul
if errorlevel 1 (
  echo cargo not found: install Rust toolchain ^(https://rustup.rs^)
  echo or put a prebuilt engine into vendor\windows-x86_64\survive_engine.dll
  exit /b 1
)
where cl >nul 2>nul
if errorlevel 1 (
  echo C/C++ compiler ^(cl.exe^) not found in PATH.
  echo Install Visual Studio Build Tools with the "Desktop development with C++" workload,
  echo or put a prebuilt DLL into vendor\windows-x86_64\survive_engine.dll
)
if "%LIBCLANG_PATH%"=="" (
  if exist "%ProgramFiles%\LLVM\bin\libclang.dll" set "LIBCLANG_PATH=%ProgramFiles%\LLVM\bin"
  if "%LIBCLANG_PATH%"=="" if exist "%ProgramFiles(x86)%\LLVM\bin\libclang.dll" set "LIBCLANG_PATH=%ProgramFiles(x86)%\LLVM\bin"
)
call "%CARGO%" build --release --manifest-path "%ROOT%\rust_engine\Cargo.toml"
if errorlevel 1 (
  echo Rust engine build failed. Check that the C++ build tools are installed.
  exit /b 1
)
set "TARGET=%ROOT%\rust_engine\target\release"
if not exist "%TARGET%\survive_engine.dll" (
  if exist "%TARGET%\libsurvive_engine.dll" copy /Y "%TARGET%\libsurvive_engine.dll" "%TARGET%\survive_engine.dll" >nul
)
if not exist "%TARGET%\survive_engine.dll" (
  echo Built Rust library was not found: %TARGET%\survive_engine.dll
  exit /b 1
)
echo Rust engine built: %TARGET%\survive_engine.dll

rem Put the fresh build into vendor\windows-<arch>\ for launchers and packaging.
if "%PROCESSOR_ARCHITECTURE%"=="ARM64" (set "VENDOR_ARCH=arm64") else (set "VENDOR_ARCH=x86_64")
set "VENDOR_DIR=%ROOT%\vendor\windows-%VENDOR_ARCH%"
if not exist "%VENDOR_DIR%" mkdir "%VENDOR_DIR%"
copy /Y "%TARGET%\survive_engine.dll" "%VENDOR_DIR%\survive_engine.dll" >nul
echo Vendor engine updated: %VENDOR_DIR%
endlocal
