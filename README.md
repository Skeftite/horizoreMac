# Horizore

A macOS app that simulates a traversable wormhole between two worlds, a forest (world A) and a desert
(world B), and lets you walk through it, push objects through it and watch the light bend around it.
Inspired by TechHômNay's YouTube Short *"Nếu Bước Qua Một Lỗ Sâu Không Gian, Bạn Sẽ Đến Một Thế Giới Khác?"*.

## Features

- **Three views**, side by side, stacked, or one large and two small (drag a view onto another to swap them):
  - **Minimap 1 · POV1:** what you see standing in world A. The wormhole is ray traced on the GPU,
    so light really bends around the throat: the other world shows through the opening, your own world
    wraps around its edge, and inside a long tunnel you can see your own back.
  - **Minimap 2 · POV2:** a second observer who starts in world B, controlled the same way.
  - **Preview:** the classic embedding diagram of the two worlds as sheets joined by a tunnel, with
    markers for both observers and every object.
- **Shape the wormhole:** throat profile (hourglass, flared funnel, exponential, cylindrical),
  Sharpness, Length (down to 0, where the worlds meet directly), Radius and Reach.
- **Reach** grows the tunnel: up to 50% two closed pits grow toward each other; at 50% they meet as a
  narrow opening that widens and floats up to eye level by 100%.
- **Objects:** add cubes, spheres and cylinders, move them with the arrows in Minimap 1 or the panel on
  the left, and push them through. An object only fits if it is no wider than the tunnel at its
  narrowest point.
- **Projects (.whsf):** File ▸ Open, Save and Save As, or double-click a `.whsf` file in Finder.
  Projects are readable JSON with the wormhole settings, Space Colour, layout and objects. Quitting
  offers to save; the default folder is set in Horizore ▸ Settings.
- **Automatic updates** from a Supabase server: when a new version is published, running copies show
  it within seconds, with the list of commits. **Download** fetches the installer (`.pkg`) and
  **Install and Quit** saves the settings and runs it.
- **Settings window (⌘,)** with General, Appearance (light / dark), Updates & Version and Source Code tabs.
- **Settings are remembered** in a SQLite file. File ▸ Show Settings Database in Finder opens it, for
  example in DBeaver.

## Requirements

- macOS 12 Monterey or later (up to macOS 27 Golden Gate), on Apple silicon or Intel Macs
- Xcode 27 or later, to build

## Building

1. Open `Mac/Horizore.xcodeproj` in Xcode.
2. Choose the **Horizore** scheme and **My Mac**.
3. Press **⌘R**.

The shared C++ core (`Core/`) is compiled into the app by the project. To build and test only the core:
`Core/build.sh` (or CMake: `cmake -S Core -B build && cmake --build build && ctest --test-dir build`).

## Opening a downloaded copy

Horizore is not signed with an Apple Developer ID or notarized by Apple, so the first time you open a
downloaded `Horizore.app` (or its installer, `Horizore-x.y.z.pkg`) macOS blocks it with
*"Apple could not verify … is free of malware"*. To allow it:

1. Open it. When the warning appears, click **Done** (not Move to Trash).
2. Open **System Settings ▸ Privacy & Security** and scroll down to **Security**.
3. Next to *"… was blocked to protect your Mac"*, click **Open Anyway**, then confirm with your
   password or Touch ID.
4. Click **Open** in the dialog that follows. From then on it opens normally.

Building it yourself in Xcode (above) does not show this warning.

## Controls

| Action | How |
|---|---|
| Walk forward / back | W / S |
| Step left / right | A / D |
| Fly up / down | E / Q |
| Orbit around the wormhole | Left-drag in Minimap 1 or 2 |
| Look around | Right-drag |
| Back to the start | Double-click, or ⌘R from the Camera menu |
| Select an object | Click it in Minimap 1 |
| Move an object | Drag its coloured arrows |
| Send the selected object through | ⌘↩ |
| Orbit the Preview | Drag; double-click resets |
| Open / save a project | ⌘O / ⌘S (Save As… ⇧⌘S) |
| Check for updates | Horizore ▸ Check for Updates… |
| Help | ⌘? |

## Project layout

```
Core/        C++17 core shared with the Windows app: tunnel and pit, objects and the width rule, cameras and
             light-bending projection, .whsf files, versions. Plain C interface in include/horizore/c_api.h.
Mac/         the macOS app (SwiftUI, liquid glass buttons, Metal). Open Mac/Horizore.xcodeproj.
  Horizore/
    App/             HorizoreApp, ContentView, SettingsView, ProjectFile, HelpView...
    POVMinimap/      POVMinimapView (views 1 and 2, Metal shader), POVCamera
    PreviewMinimap/  PreviewMinimapView (the embedding diagram)
    Scene/           SceneObjects: thin Swift wrappers over the core
    Updates/         UpdateChecker (Supabase)
    Bridging/        makes the core's C interface visible to Swift
Supabase/    the update server: schema.sql, realtime.sql, make-pkg.sh, PUBLISHING.md
```

The Windows app lives in its own repository, [HorizoreWindows](https://github.com/Skeftite/HorizoreWindows), and
uses the same core.

## Updates

Horizore checks for new versions on a Supabase project: when it opens, live while it is open (Supabase
Realtime) and every 30 minutes. Turn this off in **Horizore ▸ Settings ▸ Updates**, or check any time
with **Horizore ▸ Check for Updates…**. Settings are kept across updates.

The project URL and public (publishable) key are in `UpdateConfig` in `Mac/Horizore/Updates/UpdateChecker.swift`.
To set up a server or publish a release, follow [Supabase/PUBLISHING.md](Supabase/PUBLISHING.md).
The secret / service-role key never goes in the app or the repo.

## Versioning

`major.minor.fix`: a big update raises the first number, a small or medium update the second, a bug
fix the third (lower numbers reset to 0). See [CHANGELOG.md](CHANGELOG.md).

## Credits

Idea and visual reference: TechHômNay on YouTube.
