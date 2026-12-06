# Horizore for macOS and Windows

One core, two apps that look exactly alike. Only the buttons differ: the Mac app keeps the liquid glass
buttons of the current Horizore, the Windows app uses Windows-style buttons.

```
Horizore2OSes/
  Core/      C++17 library shared by both apps (this is where all the behaviour lives)
  Mac/       the macOS app (SwiftUI, liquid glass buttons, Metal): open Mac/Horizore.xcodeproj
  Windows/   the Windows app (Win32, Direct3D 11, Windows-style buttons): written, not yet built on a PC
  Supabase/  the update server, shared by both apps
```

## What is shared

Everything that decides what Horizore does and looks like lives in `Core/`, so both apps cannot drift
apart:

| Core part | What it does |
|---|---|
| `wormhole` | throat profile r(l) for the four shapes, the pit in the ground, presets |
| `objects` | cubes, spheres and cylinders; the rule that an object only passes if it is no wider than the tunnel |
| `camera` | walking, orbiting, light-bending projection, picking, the move gizmo |
| `model` | the settings, how far the tunnel has grown (Reach), layout of the three views |
| `project` | `.whsf` project files (JSON) and "has anything changed since it was saved" |
| `version` | `major.minor.fix` comparison and release notes → list of commits for the update window |
| `c_api` | the same things as plain C functions, for Swift and for Windows code |

The ray-tracing shader gets its inputs from the core too (`hz_render_inputs`): the apps only hand them
to the GPU. The Mac app keeps the Metal shader it has today; the Windows app uses the same algorithm
ported to HLSL by `Windows/tools/port_shader.py`, fed with the same numbers.

## Building and testing the core

```sh
cd Core
./build.sh          # builds with the system compiler and runs the tests (no CMake needed)
```

or, with CMake (also what Windows uses):

```sh
cmake -S Core -B build && cmake --build build --config Release && ctest --test-dir build -C Release
```

The tests (779 checks) include numbers printed by the original Swift code (throat profile for every
shape, the pit at every Reach, objects pushed into a narrow tunnel, camera projection, walking, orbiting,
version comparison, and the exact shader inputs for 24 wormhole settings). They pass, so the core computes exactly what the Mac app computes.

## Status

| Milestone | State |
|---|---|
| 1. Core in C++ with tests that match the Swift app | ✅ done (779 tests) |
| 2. Mac app on the core: own `.xcodeproj`, same look, liquid glass buttons, Supabase updates | ✅ done: open `Mac/Horizore.xcodeproj` and press ⌘R |
| 3. Windows app: window, views, Direct3D renderer, Windows-style buttons | ✍️ written (`Windows/`), waiting for its first build on Windows |
| 4. Windows build and installer on GitHub Actions, updates through Supabase | not started (CI already builds and tests the core with MSVC) |
