import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// A Horizore project file (.whsf). Declared in Info.plist (UTExportedTypeDeclarations), with
    /// Horizore as its owner (CFBundleDocumentTypes), so Finder opens these files in Horizore.
    static let horizoreProject = UTType(exportedAs: "io.github.skeftite.horizore.project", conformingTo: .json)
}

/// A saved Horizore project (.whsf): the wormhole settings, the Preview's colour, the layout and the
/// objects in both worlds, as readable JSON.
struct HorizoreProject: Codable {
    struct Object: Codable {
        var kind: String
        var name: String
        var inOtherWorld: Bool
        var position: [Double]
        var size: Double
    }

    var format = 1
    var appVersion: String
    var savedAt: Date
    var shape: String
    var sharpness: Double
    var length: Double
    var radius: Double
    var reach: Double
    var spaceColor: String
    var minimapLayout: String
    var objects: [Object]

    static let fileExtension = "whsf"
    /// The newest file format this version can read
    static let currentFormat = 1

    enum OpenError: LocalizedError {
        case newerFormat(appVersion: String)

        var errorDescription: String? {
            switch self {
            case .newerFormat(let version):
                return "This project was saved by a newer Horizore (\(version)). Update Horizore to open it."
            }
        }
    }
}

extension AppModel {
    /// The current state as a project file
    var project: HorizoreProject {
        HorizoreProject(
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
            savedAt: Date(),
            shape: wormholeShape.rawValue,
            sharpness: tunnelSharpness,
            length: tunnelLength,
            radius: tunnelRadius,
            reach: tunnelReach,
            spaceColor: Self.hex(spaceColor),
            minimapLayout: minimapLayout.rawValue,
            objects: scene.objects.map {
                HorizoreProject.Object(
                    kind: $0.kind.rawValue,
                    name: $0.name,
                    inOtherWorld: $0.inOtherWorld,
                    position: [$0.position.x, $0.position.y, $0.position.z],
                    size: $0.size
                )
            }
        )
    }

    /// The project as pretty-printed JSON
    private func projectData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(project)
    }

    /// Writes the project to a file and makes it the open project
    func writeProject(to file: URL) throws {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        try projectData().write(to: file, options: .atomic)
        projectURL = file
        NSDocumentController.shared.noteNewRecentDocumentURL(file)
    }

    /// Used by the quit prompt: saves to the open project, or else into the save folder as
    /// "Horizore Project <date>.whsf" (asking for the folder first if none has been chosen yet).
    /// Returns the file, or nil if the user cancelled.
    func saveProject() throws -> URL? {
        if let file = projectURL {
            try writeProject(to: file)
            return file
        }
        guard let folder = ProjectSaveLocation.folder ?? ProjectSaveLocation.chooseFolder() else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let file = folder.appendingPathComponent("Horizore Project \(formatter.string(from: Date()))")
            .appendingPathExtension(HorizoreProject.fileExtension)

        // The app is sandboxed: a folder the user picked earlier must be opened through its bookmark
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        try writeProject(to: file)
        return file
    }

    /// File ▸ Save: saves to the open project, or asks where to save it the first time
    func saveProjectFromMenu() {
        if let file = projectURL {
            Self.report { try writeProject(to: file) }
        } else {
            saveProjectAs()
        }
    }

    /// File ▸ Save As…: asks for a name and place, then saves there
    func saveProjectAs() {
        let panel = NSSavePanel()
        panel.title = "Save Horizore Project"
        panel.allowedContentTypes = [.horizoreProject]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = projectURL?.lastPathComponent ?? "Horizore Project.\(HorizoreProject.fileExtension)"
        panel.directoryURL = projectURL?.deletingLastPathComponent() ?? ProjectSaveLocation.folder
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Self.report { try writeProject(to: file) }
    }

    /// File ▸ Open…: picks a .whsf file and opens it
    func openProjectFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Horizore Project"
        panel.allowedContentTypes = [.horizoreProject]
        panel.allowsMultipleSelection = false
        panel.directoryURL = projectURL?.deletingLastPathComponent() ?? ProjectSaveLocation.folder
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Self.report { try openProject(at: file) }
    }

    /// Loads a .whsf file: the wormhole settings, colour, layout and objects replace the current ones
    func openProject(at file: URL) throws {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: file)
        // Read the format number on its own first: a file from a newer Horizore may not fit this
        // version's structure, and deserves a clear message instead of a decoding error
        struct FormatProbe: Decodable {
            var format: Int?
            var appVersion: String?
        }
        if let probe = try? JSONDecoder().decode(FormatProbe.self, from: data),
           let format = probe.format, format > HorizoreProject.currentFormat {
            throw HorizoreProject.OpenError.newerFormat(appVersion: probe.appVersion ?? "a newer version")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let loaded = try decoder.decode(HorizoreProject.self, from: data)
        apply(loaded)
        projectURL = file
        NSDocumentController.shared.noteNewRecentDocumentURL(file)
        showToast("Opened \(file.deletingPathExtension().lastPathComponent)")
    }

    /// Puts a loaded project's values in place, keeping each within the range its control allows
    private func apply(_ project: HorizoreProject) {
        if let shape = WormholeShape(rawValue: project.shape) { wormholeShape = shape }
        tunnelSharpness = min(max(project.sharpness, 0), 1)
        tunnelLength = min(max(project.length, 0), 30)
        tunnelRadius = min(max(project.radius, 0.5), 4)
        tunnelReach = min(max(project.reach, 0), 100)
        if let color = Self.color(hex: project.spaceColor) { spaceColor = color }
        if let layout = MinimapLayout(rawValue: project.minimapLayout) { minimapLayout = layout }
        scene.load(project.objects.prefix(ObjectStore.maxObjects).compactMap { saved in
            guard let kind = ObjectKind(rawValue: saved.kind), saved.position.count == 3 else { return nil }
            return SceneObject(
                kind: kind,
                name: saved.name,
                inOtherWorld: saved.inOtherWorld,
                position: SIMD3(saved.position[0], saved.position[1], saved.position[2]),
                size: min(max(saved.size, 0.3), 2.5)
            )
        })
    }

    /// Runs a file operation and shows any error in an alert
    private static func report(_ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// The folder projects are saved to. The app is sandboxed, so it can only write where the user has
/// picked a folder; that choice is remembered as a security-scoped bookmark.
enum ProjectSaveLocation {
    private static let bookmarkKey = "projectSaveFolderBookmark"

    /// The chosen folder, or nil if none has been chosen (or it no longer exists)
    static var folder: URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale { remember(url) }
        return url
    }

    /// Lets the user pick the save folder and remembers it. Returns nil if they cancel.
    @discardableResult
    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose where to save Horizore projects"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        remember(url)
        return url
    }

    /// Forgets the folder, so the next save asks again
    static func reset() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    private static func remember(_ url: URL) {
        if let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: bookmarkKey)
        }
    }
}

/// Asks before quitting whether to save the project
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationWillTerminate(_ notification: Notification) {
        // Last save of the settings (shape, sliders, colour, layout) before the app closes
        model.saveSettings()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let alert = NSAlert()
        alert.messageText = "Do you want to quit Horizore?"
        alert.informativeText = model.projectURL.map { "Save your changes to \($0.lastPathComponent) before quitting?" }
            ?? "You can save this project as a .whsf file before quitting."
        alert.addButton(withTitle: "Save .whsf")
        let dontSave = alert.addButton(withTitle: "Don't Save")
        dontSave.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            do {
                // Cancelling the folder picker cancels the quit too
                return try model.saveProject() == nil ? .terminateCancel : .terminateNow
            } catch {
                let failure = NSAlert(error: error)
                failure.messageText = "The project could not be saved."
                failure.runModal()
                return .terminateCancel
            }
        case .alertSecondButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }
}

/// The app's Settings window (Horizore ▸ Settings…)
struct HorizoreSettingsView: View {
    @State private var folder = ProjectSaveLocation.folder
    @AppStorage(UpdateChecker.checkAtLaunchKey) private var checkForUpdatesAtLaunch = true

    var body: some View {
        Form {
            Section("Projects") {
                LabeledRow("Save .whsf files to") {
                    Text(folder?.path ?? "Not chosen yet (asked on first save)")
                        .foregroundColor(folder == nil ? .secondary : .primary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                HStack {
                    Button("Change…") {
                        if let url = ProjectSaveLocation.chooseFolder() { folder = url }
                    }
                    Button("Show in Finder") {
                        if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    }
                    .disabled(folder == nil)
                    Button("Reset") {
                        ProjectSaveLocation.reset()
                        folder = nil
                    }
                    .disabled(folder == nil)
                }
            }

            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $checkForUpdatesAtLaunch)
                Text("When Horizore opens, the moment a new version is published, and every 30 minutes. Takes effect the next time Horizore opens. You can always check yourself with Horizore ▸ Check for Updates…")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .groupedFormStyle()
        .frame(width: 480)
    }
}
