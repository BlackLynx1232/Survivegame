@echo off
rem Builds SurviveGame.exe (Windows GUI launcher) from bin\launcher-windows.c
rem and stores it in vendor\windows-<arch>\SurviveGame.exe.
setlocal
set "ROOT=%~dp0.."
if "%PROCESSOR_ARCHITECTURE%"=="ARM64" (set "ARCH=arm64") else (set "ARCH=x86_64")
set "VENDOR_DIR=%ROOT%\vendor\windows-%ARCH%"
if not exist "%VENDOR_DIR%" mkdir "%VENDOR_DIR%"
set "OUT=%VENDOR_DIR%\SurviveGame.exe"
set "SRC=%ROOT%\bin\launcher-windows.c"
if not exist "%SRC%" (
  echo launcher source not found: %SRC%
  exit /b 1
)
if exist "%OUT%" del /q "%OUT%"
where gcc >nul 2>nul
if not errorlevel 1 (
  gcc -O2 -s -mwindows -o "%OUT%" "%SRC%"
  if exist "%OUT%" goto done
)
where cl >nul 2>nul
if not errorlevel 1 (
  cl /nologo /O2 /Fe:"%OUT%" "%SRC%" user32.lib /link /SUBSYSTEM:WINDOWS
  if exist "%OUT%" goto done
)
echo No C compiler found ^(install gcc/MinGW or Visual Studio Build Tools^).
echo You can use the prebuilt vendor\windows-%ARCH%\SurviveGame.exe instead.
exit /b 1
:done
echo Windows launcher built: %OUT%
endlocal
