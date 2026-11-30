@echo off
:: Wrap the whole script as a subroutine so every exit /b below returns here instead
:: of closing the window outright -- a double-clicked .bat otherwise closes its console
:: the instant it hits exit /b, taking any error message with it before it can be read.
:: Skipped when CI is set (GitHub Actions sets it automatically for every run) so
:: automated invocations never block waiting on a keypress, and after handing the install
:: to an elevated window, which pauses itself.
set "INSTALL_SELF=%~f0"
set "INSTALL_NO_PAUSE="
call :main %*
set "EXITCODE=%ERRORLEVEL%"
if not defined CI if not defined INSTALL_NO_PAUSE (
    echo.
    pause
)
exit /b %EXITCODE%

:main
setlocal EnableDelayedExpansion
set "SCRIPT_DIR=%~dp0"
for %%P in ("%SCRIPT_DIR%..") do set "PROJECT_ROOT=%%~fP"

:: Which configuration(s) to install. No argument (or "all") installs both, matching this
:: script's original behaviour. "release" or "debug" installs only that one -- matches
:: scripts\build.bat, which supports building just one configuration; installing "all"
:: after a single-configuration build would fail on the tree that was never built.
set "CONFIG=%~1"
if not defined CONFIG set "CONFIG=all"
if /i not "%CONFIG%"=="all" if /i not "%CONFIG%"=="release" if /i not "%CONFIG%"=="debug" (
    echo ERROR: unknown install configuration "%CONFIG%" ^(expected "release", "debug", or no argument for both^).
    exit /b 1
)
set "TREES="
if /i not "%CONFIG%"=="debug" set "TREES=!TREES! x64-release"
if /i not "%CONFIG%"=="release" set "TREES=!TREES! x64-debug"

:: Check the builds exist before asking for administrator rights.
for %%T in (%TREES%) do (
    if not exist "%PROJECT_ROOT%\build\%%T\CMakeCache.txt" (
        echo ERROR: build\%%T has not been built. Run scripts\build.bat %~1 first.
        exit /b 1
    )
)

:: Administrator rights are only needed when an install folder cannot be written, as with
:: the default under Program Files; a prefix (or DESTDIR) of your own installs directly.
fltmc >nul 2>&1
if not errorlevel 1 goto :install
for %%T in (%TREES%) do (
    call :check_writable "%PROJECT_ROOT%\build\%%T"
    if errorlevel 1 goto :elevate
)

:install
for %%T in (%TREES%) do (
    call :install_tree "%PROJECT_ROOT%\build\%%T"
    if errorlevel 1 exit /b 1
)
exit /b 0

:: Succeeds when this process can write where the tree installs: DESTDIR when it is set,
:: else the tree's CMAKE_INSTALL_PREFIX, created first if missing.
:check_writable
set "TREE=%~1"
set "TARGET="
for /f "usebackq tokens=1,* delims==" %%A in (`findstr /b /c:"CMAKE_INSTALL_PREFIX:" "!TREE!\CMakeCache.txt"`) do set "TARGET=%%B"
if defined DESTDIR set "TARGET=!DESTDIR!"
if not defined TARGET exit /b 1
set "TARGET=!TARGET:/=\!"
if not exist "!TARGET!\" mkdir "!TARGET!" >nul 2>&1
set "PROBE=!TARGET!\.install-write-test-%RANDOM%"
(type nul >"!PROBE!") >nul 2>&1 || exit /b 1
del "!PROBE!" >nul 2>&1
exit /b 0

:: Installs one tree with the cmake that configured it, which is not necessarily the one
:: on PATH: build.bat runs inside a Visual Studio environment whose cmake comes first.
:install_tree
set "TREE=%~1"
set "TREE_CMAKE="
set "TREE_PREFIX="
for /f "usebackq tokens=1,* delims==" %%A in (`findstr /b /c:"CMAKE_COMMAND:" "!TREE!\CMakeCache.txt"`) do set "TREE_CMAKE=%%B"
for /f "usebackq tokens=1,* delims==" %%A in (`findstr /b /c:"CMAKE_INSTALL_PREFIX:" "!TREE!\CMakeCache.txt"`) do set "TREE_PREFIX=%%B"
if not defined TREE_CMAKE set "TREE_CMAKE=cmake"
if not exist "!TREE_CMAKE!" set "TREE_CMAKE=cmake"
echo Installing !TREE! to !TREE_PREFIX!...
"!TREE_CMAKE!" --install "!TREE!"
if errorlevel 1 (
    echo ERROR: installing !TREE! failed.
    exit /b 1
)
exit /b 0

:: Runs this script again in an elevated window and waits for it, so the exit code is the
:: install's. Under CI there is nobody to answer the UAC prompt, so it stops instead.
:elevate
if defined CI (
    echo ERROR: installing needs administrator rights.
    exit /b 1
)
echo Requesting administrative privileges...
set "INSTALL_ARGS=%*"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$q = [char]34; $cmdArgs = '/c ' + $q + $q + $env:INSTALL_SELF + $q + ' ' + $env:INSTALL_ARGS + $q; try { $p = Start-Process -FilePath $env:ComSpec -ArgumentList $cmdArgs -Verb RunAs -Wait -PassThru } catch { Write-Host 'ERROR: administrative privileges were not granted.'; exit 1 }; exit $p.ExitCode"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo ERROR: the elevated install exited with code %RC%.
endlocal & set "INSTALL_NO_PAUSE=1" & exit /b %RC%
