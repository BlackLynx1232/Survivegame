@echo off
rem Builds the Rust engine for Windows and puts survive_engine.dll
rem into vendor\windows-<arch>\ for launchers and packaging.
setlocal
set "ROOT=%~dp0.."
call "%ROOT%\bin\build-rust-engine.bat"
if errorlevel 1 exit /b 1
endlocal
