import SwiftUI

@main
struct HorizoreApp: App {
    /// Owns the model so it can offer to save the project when the app quits
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    private var model: AppModel { appDelegate.model }

    var body: some Scene {
        WindowGroup {
            TunnelContentView(model: model)
        }
        .commands {
            HorizoreCommands(model: model, scene: model.scene, updates: model.updates)
        }

        Settings {
            HorizoreSettingsView(model: model, updates: model.updates)
        }
    }
}

/// Extra menus in the menu bar: objects, camera, wormhole settings and the layout of the minimaps.
struct HorizoreCommands: Commands {
    @ObservedObject var model: AppModel
    /// Observed too, so menu items enable and disable with the selection and update checks
    @ObservedObject var scene: ObjectStore
    @ObservedObject var updates: UpdateChecker

    private var hasSelection: Bool { model.scene.selectedID != nil }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") {
                Task { await model.updates.check(userInitiated: true) }
            }
            .disabled(model.updates.isChecking)
        }

        CommandGroup(replacing: .help) {
            Button("Horizore Help") { model.showHelp = true }
                .keyboardShortcut("?", modifiers: .command)
        }

        CommandMenu("Object") {
            Button("Add Cube") { model.scene.add(.cube) }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(!model.scene.canAdd)
            Button("Add Sphere") { model.scene.add(.sphere) }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(!model.scene.canAdd)
            Button("Add Cylinder") { model.scene.add(.cylinder) }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(!model.scene.canAdd)

            Divider()

            Button("Select Next") { selectNext() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(model.scene.objects.isEmpty)
            Button("Deselect") { model.scene.select(nil) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(!hasSelection)

            Divider()

            Button("Send Through Wormhole") { model.scene.sendSelectedThroughWormhole() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!hasSelection)
            Button("Return to Start") { model.scene.resetSelected() }
                .disabled(!hasSelection)
            Button("Duplicate") { model.scene.duplicateSelected() }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(!hasSelection || !model.scene.canAdd)
            Button("Make Bigger") { model.scene.resizeSelected(by: 0.2) }
                .keyboardShortcut("=", modifiers: [.command, .option])
                .disabled(!hasSelection)
            Button("Make Smaller") { model.scene.resizeSelected(by: -0.2) }
                .keyboardShortcut("-", modifiers: [.command, .option])
                .disabled(!hasSelection)

            Divider()

            Button("Delete Selected") { model.scene.removeSelected() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!hasSelection)
            Button("Delete All Objects") { model.scene.removeAll() }
                .disabled(model.scene.objects.isEmpty)
        }

        CommandMenu("Camera") {
            Button("Reset View") { model.currentCamera.reset() }
                .keyboardShortcut("r", modifiers: .command)
            Button("Face the Wormhole") { model.currentCamera.orbit(dx: 0, dy: 0) }
                .keyboardShortcut("f", modifiers: [.command, .option])
            Button("Turn Around") { model.currentCamera.turnAround() }
                .keyboardShortcut("t", modifiers: [.command, .option])

            Divider()

            Button("Go to World A") { model.currentCamera.jump(toOtherWorld: false) }
                .keyboardShortcut("a", modifiers: [.command, .option])
            Button("Go to World B") { model.currentCamera.jump(toOtherWorld: true) }
                .keyboardShortcut("b", modifiers: [.command, .option])
        }

        CommandMenu("Wormhole") {
            Picker("Shape", selection: $model.wormholeShape) {
                ForEach(WormholeShape.allCases) { shape in
                    Text(shape.rawValue).tag(shape)
                }
            }

            Menu("Presets") {
                ForEach(WormholePreset.allCases) { preset in
                    Button(preset.rawValue) { model.applyPreset(preset) }
                }
            }

            Divider()

            Button("Wider Throat") { model.tunnelRadius = min(model.tunnelRadius + 0.25, 4) }
                .keyboardShortcut("]", modifiers: [.command, .option])
            Button("Narrower Throat") { model.tunnelRadius = max(model.tunnelRadius - 0.25, 0.5) }
                .keyboardShortcut("[", modifiers: [.command, .option])
            Button("Longer Tunnel") { model.tunnelLength = min(model.tunnelLength + 2, 30) }
                .keyboardShortcut("]", modifiers: [.command, .control])
            Button("Shorter Tunnel") { model.tunnelLength = max(model.tunnelLength - 2, 0) }
                .keyboardShortcut("[", modifiers: [.command, .control])
            Button("Sharper") { model.tunnelSharpness = min(model.tunnelSharpness + 0.1, 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Gentler") { model.tunnelSharpness = max(model.tunnelSharpness - 0.1, 0) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
        }

        // Layout of the minimaps goes into the standard View menu
        CommandGroup(after: .toolbar) {
            Divider()
            Picker("Minimap Layout", selection: $model.minimapLayout) {
                ForEach(MinimapLayout.allCases) { layout in
                    Text(layout.rawValue).tag(layout)
                }
            }
            Menu("Enlarge Minimap") {
                Button("Minimap 1: POV1") { model.enlargeMinimap(0) }
                Button("Minimap 2: POV2") { model.enlargeMinimap(2) }
                Button("Preview: Embedding") { model.enlargeMinimap(1) }
            }
            Button("Default Arrangement") { model.resetArrangement() }
        }

        // Horizore projects (.whsf)
        CommandGroup(after: .newItem) {
            Button("Open…") { model.openProjectFromPanel() }
                .keyboardShortcut("o", modifiers: .command)
        }
        CommandGroup(before: .saveItem) {
            Button("Save") { model.saveProjectFromMenu() }
                .keyboardShortcut("s", modifiers: .command)
            Button("Save As…") { model.saveProjectAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Divider()
        }

        // Where the auto-saved settings are, to open them in a database tool such as DBeaver
        CommandGroup(after: .saveItem) {
            Button("Show Settings Database in Finder") {
                model.saveSettings()
                NSWorkspace.shared.activateFileViewerSelecting([SettingsDatabase.shared.fileURL])
            }
            Button("Copy Settings Database Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(SettingsDatabase.shared.fileURL.path, forType: .string)
            }
        }
    }

    /// Selects the object after the current one in the list (wrapping around)
    private func selectNext() {
        let objects = model.scene.objects
        guard !objects.isEmpty else { return }
        if let current = objects.firstIndex(where: { $0.id == model.scene.selectedID }) {
            model.scene.select(objects[(current + 1) % objects.count].id)
        } else {
            model.scene.select(objects[0].id)
        }
    }
}
