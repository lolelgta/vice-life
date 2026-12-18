@echo off
rem Vice Life pointer: builds build\Release\vl_pointer.asi and its tests, then runs them (no game involved, no real hook).
rem   build.bat          configure (when needed), build Release, run pointer_test, plugin_smoke and the Luau reader test
rem   build.bat clean    delete the build folder first
rem Needs Visual Studio 2022 Build Tools (the generator below picks them, as the wallet's build.bat does) and CMake, and a
rem VISE source checkout (read only): set VISE_SRC to its root first, for example: set VISE_SRC=C:\src\VISE
rem Optional: set LUAU_SRC to a Luau source tree (the one VISE builds with) for the Luau reader test.
rem Installing is not done here: copy build\Release\vl_pointer.asi to <game bin>\plugins and luau\vl_pointer.luau to
rem <game bin>\scripts\lib\vicelife\ yourself. Never install vl_pointer_fakeplatform.asi (the test build).
setlocal
cd /d "%~dp0"
set "CMAKE=C:\Program Files\CMake\bin\cmake.exe"
if not exist "%CMAKE%" set "CMAKE=cmake"
if /i "%~1"=="clean" if exist build rmdir /s /q build
set "EXTRA="
if defined VISE_SRC set EXTRA=%EXTRA% "-DVISE_SRC=%VISE_SRC%"
if defined LUAU_SRC set EXTRA=%EXTRA% "-DLUAU_SRC=%LUAU_SRC%"
"%CMAKE%" -S . -B build -G "Visual Studio 17 2022" -A x64 %EXTRA%
if errorlevel 1 goto fail
"%CMAKE%" --build build --config Release -- /m /nologo /v:minimal
if errorlevel 1 goto fail
echo.
build\Release\pointer_test.exe
if errorlevel 1 (echo pointer_test FAILED & exit /b 1)
echo.
build\Release\plugin_smoke.exe
if errorlevel 1 (echo plugin_smoke FAILED & exit /b 1)
echo.
if exist build\Release\luau_run.exe (
  build\Release\luau_run.exe build\Release\plugin_smoke_fake\reader_test_run.luau
  if errorlevel 1 (echo reader_test FAILED & exit /b 1)
) else (
  echo luau_run.exe was not built: the Luau reader test is left out
)
echo.
echo Built build\Release\vl_pointer.asi
certutil -hashfile build\Release\vl_pointer.asi SHA256 | findstr /v ":"
for %%F in (build\Release\vl_pointer.asi) do echo %%~zF bytes
exit /b 0
:fail
echo Build stopped.
exit /b 1
