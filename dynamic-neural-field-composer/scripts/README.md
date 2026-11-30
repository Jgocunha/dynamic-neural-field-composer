# Scripts

These scripts automate the three phases of working with the project: setting up dependencies, building, and installing. All scripts are designed to be run from the **project root** (one level above this folder), and all paths are derived from the script's own location so they work regardless of your current directory.

The three `.bat` scripts (`setup.bat`, `build.bat`, `install.bat`) pause with "Press any key to continue . . ." before their window closes, so a double-clicked script's output — including any error — stays readable instead of vanishing the instant it finishes. This is skipped automatically when the `CI` environment variable is set (GitHub Actions sets it on every run), so automated invocations never block waiting on a keypress.

---

## Setup (run once on a fresh machine)

These scripts make sure vcpkg is available. The libraries themselves are declared in [`vcpkg.json`](../vcpkg.json) and installed by CMake on the first build. See [Getting Started](../wiki/Getting%20Started.md) for what you need to install manually before running these.

### `setup.sh` — Linux and macOS

```bash
chmod +x scripts/setup.sh
./scripts/setup.sh
```

What it does:
1. If `VCPKG_ROOT` is not set, clones vcpkg to `$HOME/vcpkg`, bootstraps it, and prints the line to add to your shell profile to persist the variable
2. Fetches the full history if the vcpkg in `VCPKG_ROOT` is a shallow clone, then checks that it is at the commit pinned as `builtin-baseline` in `vcpkg.json` or newer, and stops with the command to update it if not

Idempotent — safe to re-run; already-completed steps are skipped.

### `setup.bat` — Windows

```bat
scripts\setup.bat
```

What it does:
1. If `VCPKG_ROOT` is not set, clones vcpkg to `C:\tools\vcpkg`, bootstraps it, and persists `VCPKG_ROOT` permanently via `setx`
2. Fetches the full history if the vcpkg in `VCPKG_ROOT` is a shallow clone, then checks that it is at the commit pinned as `builtin-baseline` in `vcpkg.json` or newer, and stops with the command to update it if not

Idempotent — safe to re-run; already-completed steps are skipped.

---

## Build (run after setup)

These scripts configure and build the project with CMake. They require setup to have been run first (i.e., `VCPKG_ROOT` must be set). The first configure of each build tree installs every dependency from `vcpkg.json` into `<build tree>/vcpkg_installed/`, which takes a while; later builds reuse it.

### `build.sh` — Linux

```bash
chmod +x scripts/build.sh
./scripts/build.sh
```

Configures and builds in Release mode. Output lands in `build/linux-release/`.

### `build_macos.sh` — macOS

```bash
chmod +x scripts/build_macos.sh
./scripts/build_macos.sh
```

Auto-detects CPU architecture (`arm64` or `x64`). Configures and builds in Release mode. Output lands in `build/macos-release/`.

### `build.bat` — Windows

```bat
scripts\build.bat
```

Configures and builds both Release and Debug configurations with Ninja and the MSVC toolchain. Output lands in `build\x64-release\` and `build\x64-debug\`. Pass `release` or `debug` as the first argument to build only that configuration; with no argument it builds both.

The compiler comes from [`vs-env.bat`](vs-env.bat), which lists the Visual Studio installs that have the C++ x64 tools and uses, first match wins:

1. `VS_INSTALL_PATH` (or `VCPKG_VISUAL_STUDIO_PATH`), an installation folder: `set "VS_INSTALL_PATH=C:\Program Files\Microsoft Visual Studio\2022\Community"`
2. `VS_VERSION`, a major version: `set VS_VERSION=17` for Visual Studio 2022, `18` for Visual Studio 2026
3. the x64 developer prompt the script was started from
4. the install an existing `build\x64-release\` or `build\x64-debug\` was configured with
5. the newest install

It also sets `VCPKG_VISUAL_STUDIO_PATH`, so vcpkg builds the dependencies with the same install. Without that, vcpkg uses the newest Visual Studio on the machine, and a project built by an older one fails to link them (`unresolved external symbol __std_...`).

A build tree keeps the install it was configured with, since reusing it with another fails with `STL1001: Unexpected compiler version`. Selecting a different one stops with the tree to delete.

The library is installed to `C:\Program Files\dynamic-neural-field-composer` unless `DNF_COMPOSER_INSTALL_PREFIX` names another folder.

---

## Install (run after build)

These scripts install the compiled library, headers, and CMake config files to a local system prefix so downstream CMake projects can find the library via `find_package`.

### `install.sh` — Linux and macOS

```bash
./scripts/install.sh
```

Detects the OS and runs `cmake --install` on `build/linux-release/` (Linux) or `build/macos-release/` (macOS). Will prompt for sudo if not already running as root.

### `install.bat` — Windows

```bat
scripts\install.bat
```

Installs both Release and Debug configurations from `build\x64-release\` and `build\x64-debug\` with `cmake --install`, to the prefix `build.bat` configured (`C:\Program Files\dynamic-neural-field-composer` by default). Pass `release` or `debug` to install only that configuration -- matches whichever configuration(s) `build.bat` was given. It stops before asking for anything if a selected tree has not been built.

When it cannot write to the install folder (or to `DESTDIR`, if set) -- as with the default under Program Files -- and is not running as administrator, it asks for elevation through UAC, runs the install in the elevated window, and waits for it, so its exit code is the install's: non-zero if the install failed or the UAC prompt was declined. Under `CI` it does not prompt and fails instead.
