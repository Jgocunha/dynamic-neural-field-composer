@echo off
:: Wrap the whole script as a subroutine so every exit /b below returns here instead
:: of closing the window outright -- a double-clicked .bat otherwise closes its console
:: the instant it hits exit /b, taking any error message with it before it can be read.
:: Skipped when CI is set (GitHub Actions sets it automatically for every run) so
:: automated invocations never block waiting on a keypress.
call :main %*
set "EXITCODE=%ERRORLEVEL%"
if not defined CI (
    echo.
    pause
)
exit /b %EXITCODE%

:main
setlocal EnableDelayedExpansion

set SCRIPT_DIR=%~dp0
set PROJECT_ROOT=%SCRIPT_DIR%..

:: Check if the environment variable is set. setup.bat persists VCPKG_ROOT with setx,
:: which only reaches shells opened afterwards, so the very first build in the same
:: terminal as setup would otherwise fail here. Fall back to the location setup.bat
:: installs vcpkg to, but only if it actually holds a vcpkg.exe.
IF NOT DEFINED VCPKG_ROOT (
    if exist "C:\tools\vcpkg\vcpkg.exe" (
        set "VCPKG_ROOT=C:\tools\vcpkg"
        echo VCPKG_ROOT is not set; falling back to setup.bat's default install at C:\tools\vcpkg.
    ) else (
        echo ERROR: The environment variable VCPKG_ROOT is not set.
        echo Run scripts\setup.bat first to install all dependencies automatically.
        exit /b 1
    )
)

:: Which configuration(s) to build. No argument (or "all") builds both Release and
:: Debug, matching this script's original behaviour, so existing callers and the wiki
:: instructions keep working unchanged. "release" or "debug" builds only that one.
set "CONFIG=%~1"
if not defined CONFIG set "CONFIG=all"
if /i not "%CONFIG%"=="all" if /i not "%CONFIG%"=="release" if /i not "%CONFIG%"=="debug" (
    echo ERROR: unknown build configuration "%CONFIG%" ^(expected "release", "debug", or no argument for both^).
    exit /b 1
)

:: Pick the Visual Studio, load its x64 tools and point vcpkg at the same install, so the
:: project and its vcpkg ports are compiled by one toolset (see vs-env.bat for how it is
:: chosen: VS_INSTALL_PATH, VS_VERSION, a developer prompt, or the newest install). A tree
:: that already exists keeps the install it was configured with -- reusing it with another
:: one fails with "STL1001: Unexpected compiler version" -- so only the tree(s) selected by
:: CONFIG are passed in.
set "TREES="
if /i not "%CONFIG%"=="debug" set TREES=!TREES! "%PROJECT_ROOT%\build\x64-release"
if /i not "%CONFIG%"=="release" set TREES=!TREES! "%PROJECT_ROOT%\build\x64-debug"
call "%SCRIPT_DIR%vs-env.bat" %TREES%
if errorlevel 1 exit /b 1

:: Install into the 64-bit Program Files. CMake picks the default prefix before it knows
:: the target is 64-bit, so with Ninja it would otherwise be "Program Files (x86)".
:: DNF_COMPOSER_INSTALL_PREFIX overrides it.
if not defined DNF_COMPOSER_INSTALL_PREFIX (
    if defined ProgramW6432 (
        set "DNF_COMPOSER_INSTALL_PREFIX=!ProgramW6432!\dynamic-neural-field-composer"
    ) else (
        set "DNF_COMPOSER_INSTALL_PREFIX=!ProgramFiles!\dynamic-neural-field-composer"
    )
)

if /i not "%CONFIG%"=="debug" (
    REM Run CMake (Release)
    cmake -G Ninja -S "%PROJECT_ROOT%" -B "%PROJECT_ROOT%\build\x64-release" ^
        -DCMAKE_TOOLCHAIN_FILE="!VCPKG_ROOT!/scripts/buildsystems/vcpkg.cmake" ^
        -DCMAKE_INSTALL_PREFIX="!DNF_COMPOSER_INSTALL_PREFIX!" ^
        -DCMAKE_BUILD_TYPE=Release
    if errorlevel 1 exit /b 1

    REM Build Release
    cmake --build "%PROJECT_ROOT%\build\x64-release" --parallel
    if errorlevel 1 exit /b 1
)

if /i not "%CONFIG%"=="release" (
    REM Run CMake Debug. CMAKE_MSVC_DEBUG_INFORMATION_FORMAT switches MSVC debug info from
    REM the default /Zi to /Z7, which sccache (see ci.yml) can cache -- /Zi cannot, since
    REM its PDB is written incrementally and shared across translation units. This project
    REM declares CMake 3.20 as its minimum; the variable is only honored on CMake 3.25+, so
    REM on older CMake it is silently ignored and Debug keeps the default /Zi -- harmless,
    REM just without the sccache benefit.
    cmake -G Ninja -S "%PROJECT_ROOT%" -B "%PROJECT_ROOT%\build\x64-debug" ^
        -DCMAKE_TOOLCHAIN_FILE="!VCPKG_ROOT!/scripts/buildsystems/vcpkg.cmake" ^
        -DCMAKE_INSTALL_PREFIX="!DNF_COMPOSER_INSTALL_PREFIX!" ^
        -DCMAKE_BUILD_TYPE=Debug ^
        -DCMAKE_MSVC_DEBUG_INFORMATION_FORMAT=Embedded
    if errorlevel 1 exit /b 1

    REM Build Debug
    cmake --build "%PROJECT_ROOT%\build\x64-debug" --parallel
    if errorlevel 1 exit /b 1
)

exit /b 0
