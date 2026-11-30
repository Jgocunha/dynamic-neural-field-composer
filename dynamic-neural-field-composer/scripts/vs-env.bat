@echo off
:: vs-env.bat -- load an MSVC x64 build environment for the build scripts.
::
::   call vs-env.bat [build-tree ...]
::
:: The project and every vcpkg port have to be compiled by the same Visual Studio. vcpkg
:: on its own picks the newest install on the machine, so on a machine with two of them a
:: project built by the older one fails to link the ports (unresolved __std_* symbols).
:: This script picks one install, loads its x64 tools, and sets VCPKG_VISUAL_STUDIO_PATH
:: so vcpkg builds the ports with that same install.
::
:: The install is, first match wins:
::   1. VS_INSTALL_PATH (or VCPKG_VISUAL_STUDIO_PATH): an installation folder, e.g.
::        set "VS_INSTALL_PATH=C:\Program Files\Microsoft Visual Studio\2022\Community"
::   2. VS_VERSION: a major version, 17 for VS 2022 or 18 for VS 2026; the newest install of it
::   3. the x64 developer prompt the script was started from
::   4. the install that configured the build trees passed as arguments
::   5. the newest Visual Studio with the C++ x64 tools
:: A build tree can only be reused with the install that configured it, so asking for a
:: different one stops with the tree to delete.
::
:: Sets VSINSTALL and returns 0, or prints why and returns 1.

setlocal EnableDelayedExpansion
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" (
    echo ERROR: Visual Studio was not found. Install Visual Studio 2022 or newer, or its Build
    echo   Tools, with the "Desktop development with C++" workload.
    exit /b 1
)
set "REQUIRES=-products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64"

:: -sort lists the newest version first, so the first install whose major version is
:: VS_VERSION is the newest one of that version.
echo Visual Studio installs with the C++ x64 tools:
set "COUNT=0"
set "LISTED_PATH="
set "LISTED_VERSION="
set "VERSION_MATCH="
for /f "usebackq tokens=1,* delims=: " %%A in (`"!VSWHERE!" %REQUIRES% -sort -format text`) do (
    if "%%A"=="installationPath" set "LISTED_PATH=%%B"
    if "%%A"=="installationVersion" set "LISTED_VERSION=%%B"
    if "%%A"=="displayName" (
        set /a COUNT+=1
        echo   %%B ^(!LISTED_VERSION!^): !LISTED_PATH!
        if not defined VERSION_MATCH for /f "tokens=1 delims=." %%M in ("!LISTED_VERSION!") do (
            if "%%M"=="!VS_VERSION!" set "VERSION_MATCH=!LISTED_PATH!"
        )
    )
)
:: vswhere leaves out Preview installs, so an empty list only stops the script below, when
:: nothing selects an install explicitly.
if "%COUNT%"=="0" echo   none

set "CHOSEN="
set "SOURCE="
set "LOADED="
if defined VS_INSTALL_PATH (
    set "CHOSEN=!VS_INSTALL_PATH!"
    set "SOURCE=VS_INSTALL_PATH"
) else if defined VCPKG_VISUAL_STUDIO_PATH (
    set "CHOSEN=!VCPKG_VISUAL_STUDIO_PATH!"
    set "SOURCE=VCPKG_VISUAL_STUDIO_PATH"
) else if defined VS_VERSION (
    set "CHOSEN=!VERSION_MATCH!"
    if not defined CHOSEN (
        echo ERROR: VS_VERSION=!VS_VERSION! but no Visual Studio !VS_VERSION! with the C++ x64 tools is installed.
        exit /b 1
    )
    set "SOURCE=VS_VERSION=!VS_VERSION!"
) else if defined VSINSTALLDIR if /i "!VSCMD_ARG_TGT_ARCH!"=="x64" (
    set "CHOSEN=!VSINSTALLDIR!"
    set "SOURCE=the developer prompt"
    set "LOADED=1"
)
if defined CHOSEN if "!CHOSEN:~-1!"=="\" set "CHOSEN=!CHOSEN:~0,-1!"
if defined CHOSEN if not exist "!CHOSEN!\VC\Auxiliary\Build\vcvars64.bat" (
    echo ERROR: "!CHOSEN!" ^(from !SOURCE!^) is not a Visual Studio install with the C++ x64 tools.
    exit /b 1
)

:: The install an existing tree was configured with is the folder above VC\Tools\MSVC in
:: its cached compiler path, or, for a Visual Studio-generator tree, its generator instance.
set "PINNED="
set "PINNED_TREE="
set "FAILED="
for %%T in (%*) do call :read_tree "%%~T"
if defined FAILED exit /b 1

if defined CHOSEN if defined PINNED if /i not "!CHOSEN!"=="!PINNED!" (
    echo ERROR: !PINNED_TREE! was configured with the Visual Studio at
    echo     !PINNED!
    echo   but !SOURCE! selects
    echo     !CHOSEN!
    echo   A build tree cannot change compilers. Delete !PINNED_TREE! to reconfigure it with
    echo   the new one, or select the install it was configured with.
    exit /b 1
)
if not defined CHOSEN if defined PINNED (
    set "CHOSEN=!PINNED!"
    set "SOURCE=the existing build tree"
)
if not defined CHOSEN (
    for /f "usebackq tokens=*" %%I in (`"!VSWHERE!" -latest %REQUIRES% -property installationPath`) do set "CHOSEN=%%I"
    set "SOURCE=the newest install"
)
if not defined CHOSEN (
    echo ERROR: no Visual Studio has the C++ x64 tools. Add the "Desktop development with C++"
    echo   workload in the Visual Studio Installer, or set VS_INSTALL_PATH to a Preview install.
    exit /b 1
)
if not exist "!CHOSEN!\VC\Auxiliary\Build\vcvars64.bat" (
    echo ERROR: "!CHOSEN!" ^(from !SOURCE!^) is not a Visual Studio install with the C++ x64 tools.
    exit /b 1
)
endlocal & set "VSINSTALL=%CHOSEN%" & set "VS_ENV_SOURCE=%SOURCE%" & set "VS_ENV_LOADED=%LOADED%"

echo Using the Visual Studio at %VSINSTALL% ^(from %VS_ENV_SOURCE%^).
if "%VS_ENV_LOADED%"=="1" goto :loaded
:: vcvars64.bat points VCPKG_ROOT at Visual Studio's bundled vcpkg, which has none of this
:: project's packages, so the caller's value is put back afterwards.
set "VS_ENV_VCPKG_ROOT=%VCPKG_ROOT%"
call "%VSINSTALL%\VC\Auxiliary\Build\vcvars64.bat"
:: No block here: %VSINSTALL% is often under "Program Files (x86)", and its ")" would end
:: a parenthesised block early.
if not errorlevel 1 goto :vcvars_loaded
echo ERROR: could not load the x64 tools of %VSINSTALL%.
exit /b 1
:vcvars_loaded
set "VCPKG_ROOT=%VS_ENV_VCPKG_ROOT%"
set "VS_ENV_VCPKG_ROOT="
:loaded
set "VS_ENV_SOURCE="
set "VS_ENV_LOADED="

:: vcpkg builds the ports with this install instead of the newest one.
set "VCPKG_VISUAL_STUDIO_PATH=%VSINSTALL%"

where ninja >nul 2>&1
if errorlevel 1 (
    echo ERROR: ninja was not found. Add the "C++ CMake tools for Windows" component to this
    echo   Visual Studio install, or put ninja.exe on PATH.
    exit /b 1
)
exit /b 0

:read_tree
:: The path is only used through !TREE!, so a ")" in it cannot end a block early.
set "TREE=%~f1"
if not exist "!TREE!\CMakeCache.txt" goto :eof
set "TREE_CL="
set "TREE_VS="
for /f "usebackq tokens=1,* delims==" %%A in (`findstr /b /c:"CMAKE_CXX_COMPILER:" "!TREE!\CMakeCache.txt"`) do set "TREE_CL=%%B"
if defined TREE_CL goto :read_tree_cl
:: The Visual Studio generator caches no CMAKE_CXX_COMPILER; it records the install itself
:: as CMAKE_GENERATOR_INSTANCE.
for /f "usebackq tokens=1,* delims==" %%A in (`findstr /b /c:"CMAKE_GENERATOR_INSTANCE:" "!TREE!\CMakeCache.txt"`) do set "TREE_VS=%%B"
if not defined TREE_VS goto :eof
set "TREE_VS=!TREE_VS:/=\!"
if "!TREE_VS:~-1!"=="\" set "TREE_VS=!TREE_VS:~0,-1!"
if not exist "!TREE_VS!\VC\Auxiliary\Build\vcvars64.bat" (
    echo ERROR: !TREE! was configured with the Visual Studio at !TREE_VS!,
    echo   which no longer has the C++ x64 tools. Delete !TREE! to reconfigure it.
    set "FAILED=1"
    goto :eof
)
goto :read_tree_pin
:read_tree_cl
set "TREE_CL=!TREE_CL:/=\!"
if not exist "!TREE_CL!" (
    echo ERROR: !TREE! was configured with !TREE_CL!,
    echo   which no longer exists, probably after a Visual Studio update. Delete !TREE! to
    echo   reconfigure it.
    set "FAILED=1"
    goto :eof
)
set "TREE_VS=!TREE_CL:\VC\Tools\MSVC\=|!"
for /f "tokens=1 delims=|" %%V in ("!TREE_VS!") do set "TREE_VS=%%V"
:read_tree_pin
if not defined PINNED (
    set "PINNED=!TREE_VS!"
    set "PINNED_TREE=!TREE!"
) else if /i not "!PINNED!"=="!TREE_VS!" (
    echo ERROR: !TREE! and !PINNED_TREE! were configured with different Visual Studio installs.
    echo   Delete one of them to reconfigure it.
    set "FAILED=1"
)
goto :eof
