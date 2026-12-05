import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// A Horizore project file (.whsf). Declared in Info.plist (UTExportedTypeDeclarations), with
    /// Horizore as its owner (CFBundleDocumentTypes), so Finder opens these files in Horizore.
    static let horizoreProject = UTType(exportedAs: "io.github.skeftite.horizore.project", conformingTo: .json)
}

/// A Horizore project file (.whsf): the wormhole settings, the Preview's colour, the layout and the
/// objects in both worlds, as readable JSON. The shared core reads and writes the format
/// (Core/src/project.cpp), so a file opens the same on macOS and on Windows.
enum HorizoreProject {
    static let fileExtension = "whsf"
}

struct ProjectError: LocalizedError {
    let errorDescription: String?
}

extension AppModel {
    /// Whether the wormhole settings, colour, layout or objects changed since the project was last
    /// opened or saved (or since the app started). Moving the cameras doesn't count.
    var hasUnsavedChanges: Bool {
        hz_project_has_unsaved_changes(core.pointer) != 0
    }

    /// Remembers the current contents as saved
    func markProjectSaved() {
        hz_project_mark_saved(core.pointer)
    }

    /// The project as pretty-printed JSON, written by the core
    private func projectData() -> Data {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let savedAt = ISO8601DateFormatter().string(from: Date())
        let text = coreText { buffer, size in hz_project_to_json(core.pointer, version, savedAt, buffer, size) }
        return Data(text.utf8)
    }

    /// Writes the project to a file and makes it the open project
    func writeProject(to file: URL) throws {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        try projectData().write(to: file, options: .atomic)
        projectURL = file
        markProjectSaved()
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

    /// Loads a .whsf file: the wormhole settings, colour, layout and objects replace the current ones.
    /// The core checks the file (a newer format, wrong types, out-of-range values) and says what is
    /// wrong in words; nothing changes if it can't be read.
    func openProject(at file: URL) throws {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        var message = [CChar](repeating: 0, count: 512)
        guard hz_project_from_json(core.pointer, text, &message, Int32(message.count)) != 0 else {
            throw ProjectError(errorDescription: String(cString: message))
        }
        pullFromCore()
        projectURL = file
        markProjectSaved()
        NSDocumentController.shared.noteNewRecentDocumentURL(file)
        showToast("Opened \(file.deletingPathExtension().lastPathComponent)")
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Light, dark or system look, as chosen in Settings ▸ Appearance
        AppTheme.saved.apply()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Last save of the settings (shape, sliders, colour, layout) before the app closes
        model.saveSettings()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Nothing changed since the project was opened or saved: just quit
        guard model.hasUnsavedChanges else { return .terminateNow }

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
