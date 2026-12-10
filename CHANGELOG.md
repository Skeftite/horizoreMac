# Changelog

Versions are `major.minor.fix`: big update → first number, small or medium update → second number,
bug fix → third number. Earlier versions (1.x) are in the [HorizoreMac](https://github.com/Skeftite/horizoreMac)
history.

## 2.1.3 — Windows: objects no longer jump when they go through the wormhole

### Fixed
- An object that goes into the mouth no longer jumps out of the other mouth: it now comes out at the mirror image of where it was, so a part of it can still be inside the mouth while the rest is already outside.
- The part of an object that is inside the mouth is now drawn on the other side (before, the shader could not reach it, so it looked bitten off along the rim of the hole).

## 2.0.2 — Mac: objects no longer jump when they go through the wormhole

### Fixed
- An object that goes into the mouth no longer jumps out of the other mouth: it now comes out at the mirror image of where it was, so a part of it can still be inside the mouth while the rest is already outside.
- The part of an object that is inside the mouth is now drawn on the other side (before it looked bitten off along the rim of the hole).

## 2.1.2 — Windows: the .exe is built and published by GitHub Actions

### Changed
- GitHub Actions builds `Horizore-<version>.exe` (x64) and `Horizore-<version>-arm64.exe`; the version is read from `Windows/CMakeLists.txt`.
- After a push to `main`, the x64 `.exe` is uploaded to the Supabase `releases` bucket and added to `releases_windows` as published, so running copies are offered the update.
- `Windows/Supabase/supabase_config.h`: the connection to the update server (public key only).

## 2.1.1 — Windows: system light/dark mode, new controls, Settings, icon

### Added
- The Windows app follows the Windows light or dark setting (title bar, menus, panel, views' title strips,
  status bar), and switches live when the system setting or accent colour changes. Settings ▸ Appearance can
  also keep it light or dark.
- New rounded buttons and a new slider with a round thumb, drawn in the theme colours with the system accent
  colour and hover / pressed / focus states.
- Settings window (File ▸ Settings…, Ctrl+, or the Settings button in the panel) with General, Appearance,
  Updates & Version and Source Code, like the Mac app.
- Update notification: when Horizore opens and every 30 minutes (switch off in Settings ▸ General) it reads the
  Supabase `releases_windows` table, and if a newer version is published it tells you once and keeps a note in
  the status bar; Download opens the right file for this PC (x64 or arm64). Settings ▸ Updates & Version has
  Check Now.
- The program icon (the same artwork as the Mac app) on the .exe, the taskbar and the windows.
- Windows ARM64 builds keep coming from the same source (CI matrix of x64 and arm64).

## 2.0.1 — Mac: move gizmo no longer lags

### Fixed
- The X/Y/Z arrows of the move gizmo lagged behind the picture while dragging the camera. They are now
  drawn inside the Metal view's own render loop, in the same frame and with the same camera state as the
  picture, instead of by a separate SwiftUI canvas.

## 2.0.1 — Windows app (first Windows release)

### Added
- Native Windows on ARM (arm64) build, with exactly the same features as the Intel/AMD (x64) build: same source,
  built by a CI matrix of x64 and arm64 (`Windows/ci/windows.yml`). The ARM64 build is compiled but, because the
  build machine is x64, not run there.
- `Supabase/publish-release.sh`: adds a release row to Supabase and publishes it after checking the download link.
- `Windows/`: the Windows app on the shared core. Win32 window with the three views (POV1, Preview, POV2), a
  panel with the wormhole settings, objects and camera commands, menus and shortcuts, `.whsf` Open/Save with the
  unsaved-changes prompt, draggable dividers and swapping views.
- Direct3D 11 renderer for the POV views. Its HLSL shader is generated from the Mac app's Metal shader by
  `Windows/tools/port_shader.py`, and is fed by the same `hz_render_inputs` numbers.
- The move gizmo and labels are drawn in the same frame as the picture.
- CMake build with a test that compiles the shader, and a GitHub Actions workflow (`Windows/ci/windows.yml`).
- Not done yet: Supabase updates, the `.msi` installer, the Settings window. Not yet built on a real PC.

## 2.0.0 — macOS app on the shared core

### Changed
- What Horizore does now lives in a shared C++ core (`Core/`), used by the Mac app and by the coming
  Windows app, so both behave and look the same. The Mac app keeps its look, including the liquid glass
  buttons.
- Moved into the core: the throat profile of the four shapes, the pit in the ground at every Reach, the
  object rule (an object only fits through if no wider than the tunnel), walking, orbiting, the
  light-bending projection, picking, the move gizmo, `.whsf` files and the "unsaved changes" check, version
  comparison and release notes → commits.
- The core's results were checked against the 1.8.1 Swift code: 779 tests, including the exact shader
  inputs for 24 wormhole settings, walking and objects.
- Same bundle identifier and the same Supabase update system as 1.x: updating replaces the old app and
  keeps its settings.
