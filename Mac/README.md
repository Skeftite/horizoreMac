# Horizore for macOS

The Mac app of Horizore. Its look is the Horizore you know (SwiftUI, liquid glass buttons, Metal ray
tracing), but what it *does* is decided by the shared C++ core in [`../Core`](../Core): the tunnel and the
pit, the objects and the width rule, the cameras and the light-bending projection, `.whsf` files, version
comparison. The Swift code only draws that and passes input to it.

```
Horizore/
  App/             HorizoreApp, ContentView (window), SettingsView, ProjectFile (.whsf, quit prompt), HelpView...
  POVMinimap/      POVMinimapView (views 1 and 2, Metal shader), POVCamera (asks the core)
  PreviewMinimap/  PreviewMinimapView (the embedding diagram)
  Scene/           SceneObjects (CoreHandle, ObjectStore, TunnelPit: thin wrappers over the core)
  Updates/         UpdateChecker (Supabase: live notifications, download, install the .pkg)
  Bridging/        Horizore-Bridging-Header.h (makes the core's C interface visible to Swift)
Horizore.xcodeproj Open this and press ⌘R. The core's C++ files are compiled into the app.
```

## Run

1. Open `Mac/Horizore.xcodeproj` in Xcode (27 or later).
2. Choose the **Horizore** scheme and **My Mac**, press **⌘R**.

Requires macOS 12 Monterey or later; universal (Apple silicon and Intel).

## Updates (Supabase)

Same update system as before: the app checks the Supabase `releases` table when it opens, live while it
is open, and every 30 minutes; **Download** then **Install and Quit** runs the `.pkg`. The project URL and
public key are in `UpdateConfig` in `Horizore/Updates/UpdateChecker.swift`. To publish a version see
[`../Supabase/PUBLISHING.md`](../Supabase/PUBLISHING.md).

Same bundle identifier as the previous Horizore, so an update replaces the old app and keeps its settings.
