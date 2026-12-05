# Changelog

Versions are `major.minor.fix`: big update → first number, small or medium update → second number,
bug fix → third number.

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

## 1.8.1

### Fixed
- Quitting only asks to save when the project changed since it was opened or saved (or since Horizore
  started). Moving the cameras doesn't count as a change.

## 1.8.0

### Added
- Settings window (⌘,) with tabs:
  - **General**: where .whsf projects are saved.
  - **Appearance**: System, Light or Dark look for the app, and the Preview's Space Colour.
  - **Updates & Version**: this version and build, the Mac it runs on, Check Now with the result shown
    in place, automatic checks on or off, and a link to what's new in each version.
  - **Source Code**: open the GitHub repository, download the source as a .zip, or copy the
    `git clone` command.

## 1.7.1

### Fixed
- Release notes typed with `<br>` between commits are shown as separate commits in the update window.

## 1.7.0

### Changed
- Runs on **macOS 12 Monterey through macOS 27 Golden Gate** (was macOS 27.2 and later only), on both
  Apple silicon and Intel Macs (universal app).
- The app's data now uses `ObservableObject` instead of Observation (macOS 14+), with only what the
  screen shows being published, so it stays as light on the CPU as before.
- Minimap layout, labelled sliders, the Settings form and dragging minimaps to swap them were rebuilt
  with APIs that exist on macOS 12.

## 1.6.0

### Added
- `.whsf` is now a real Horizore document type: double-click a project in Finder (or drop it on the
  Dock icon) to open it in Horizore.
- **File ▸ Open… (⌘O)**, **File ▸ Save (⌘S)** and **File ▸ Save As… (⇧⌘S)**. The window title shows
  the open project, and the quit prompt saves to it.
- Opening a project restores the wormhole settings, Space Colour, layout and objects. A project saved by
  a newer Horizore is refused with a clear message.

## 1.5.1

### Changed
- Connected to the Horizore update server (Supabase project URL and publishable key in `UpdateConfig`).

## 1.5.0

### Added
- Updates are installers (`.pkg`). **Download**, then **Install and Quit**: Horizore saves its settings,
  opens the installer and quits so it can be replaced. Settings are kept.
- Live update notifications through Supabase Realtime: running copies see a new release within seconds
  of it being published, with a fallback check every 30 minutes.
- The update window lists the release's commits (typed in the dashboard, one per line).
- `Supabase/make-pkg.sh` builds `Horizore-x.y.z.pkg` from an exported app; `Supabase/realtime.sql`.

## 1.4.0

### Added
- **Horizore ▸ Check for Updates…** and an automatic check at launch, using a Supabase `releases` table.
- Update window with the new version and its notes: Download, Later, Skip This Version.
- **Settings ▸ Updates** to turn automatic checks off.
- `Supabase/schema.sql` and `Supabase/PUBLISHING.md` to set up the server and publish releases.

## 1.3.0

### Changed
- Renamed the views: the small first-person view (was Minimap 3) is now **Minimap 2 · POV2**, the big
  one is **Minimap 1 · POV1**, and the embedding diagram (was Minimap 2) is now the **Preview**.
  Menus, help, tooltips and messages use the new names.

## 1.2.0

### Added
- Quit prompt: **Save .whsf**, **Don't Save** or **Cancel**. Projects are saved as readable JSON with
  the wormhole settings, Space Colour, layout and objects.
- Settings window (⌘,) to choose the folder projects are saved to.
- App icon.
- Object panel on the left when an object is selected: world, position, Send Through, Back to Start,
  size and width, whether it fits through the tunnel, Duplicate and Delete.
- Objects only pass through if they are no wider than the tunnel at its narrowest point; otherwise they
  stop at the opening with a message.

### Changed
- Between Reach 50% and 100% the opening floats clear of the ground and reaches eye level by about 70%,
  like the reference video.
- Much lower CPU use at rest: the Preview only redraws when something changes, and the 3D minimaps skip
  frames that would look the same.
- The Preview's sun rays follow the Space Colour, so a dark space stays dark.

### Fixed
- A cube pushed into a narrow tunnel no longer flickers between the two worlds or shows as a huge wall
  in the second POV view.

## 1.1.2

### Added
- Version number in the bottom-left corner of the window.
- Reach split in two: closed pits grow toward each other up to 50%, then the opening widens.
- Length can go down to 0 (the worlds meet directly).
- Space Colour picker for the embedding view.
- Settings auto-saved to a SQLite database, with File menu items to find it.

### Changed
- Sharpness reversed: 0% is a smooth, wide funnel, 100% a narrow tube meeting the ground at a corner.

### Fixed
- Dragging an object into the wormhole no longer flickers between the two worlds.
