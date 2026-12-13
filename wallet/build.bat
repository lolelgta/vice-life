@echo off
rem Vice Life wallet: builds build\Release\vicelife_wallet.asi, walletlink_test.exe and plugin_smoke.exe, then runs both.
rem   build.bat          configure (when needed), build Release, run walletlink_test and plugin_smoke (no game involved)
rem   build.bat clean    delete the build folder first
rem Needs Visual Studio 2022 (Build Tools are enough) and CMake, and a VISE source checkout (read only): set VISE_SRC to its
rem root first, for example: set VISE_SRC=C:\src\VISE
rem Installing is not done here: copy build\Release\vicelife_wallet.asi to <game bin>\plugins yourself.
setlocal
cd /d "%~dp0"
set "CMAKE=C:\Program Files\CMake\bin\cmake.exe"
if not exist "%CMAKE%" set "CMAKE=cmake"
if /i "%~1"=="clean" if exist build rmdir /s /q build
if defined VISE_SRC (
    "%CMAKE%" -S . -B build -G "Visual Studio 17 2022" -A x64 "-DVISE_SRC=%VISE_SRC%"
) else (
    "%CMAKE%" -S . -B build -G "Visual Studio 17 2022" -A x64
)
if errorlevel 1 goto fail
"%CMAKE%" --build build --config Release -- /m /nologo /v:minimal
if errorlevel 1 goto fail
echo.
build\Release\walletlink_test.exe
if errorlevel 1 (echo walletlink_test FAILED & exit /b 1)
echo.
build\Release\plugin_smoke.exe
if errorlevel 1 (echo plugin_smoke FAILED & exit /b 1)
echo.
echo Built build\Release\vicelife_wallet.asi
exit /b 0
:fail
echo Build stopped.
exit /b 1
