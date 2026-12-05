import SwiftUI
import AppKit

/// Where Horizore's source code lives
enum AppLinks {
    static let repository = URL(string: "https://github.com/Skeftite/horizoreMac")!
    static let sourceZip = URL(string: "https://github.com/Skeftite/horizoreMac/archive/refs/heads/main.zip")!
    static let changelog = URL(string: "https://github.com/Skeftite/horizoreMac/blob/main/CHANGELOG.md")!
    static let cloneCommand = "git clone https://github.com/Skeftite/horizoreMac.git"
}

/// Light or dark look for the whole app (the 3D minimaps keep their own colours)
enum AppTheme: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }
    static let storageKey = "appTheme"

    /// The theme chosen in Settings (System if never changed)
    static var saved: AppTheme {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppTheme.init(rawValue:)) ?? .system
    }

    /// Makes the whole app use this theme
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// The app's Settings window (Horizore ▸ Settings…, ⌘,), one tab per topic
struct HorizoreSettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updates: UpdateChecker

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettings(model: model)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            UpdateSettings(updates: updates)
                .tabItem { Label("Updates & Version", systemImage: "arrow.triangle.2.circlepath") }
            SourceCodeSettings()
                .tabItem { Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right") }
        }
        .frame(width: 520, height: 360)
    }
}

// MARK: - General

/// Where .whsf projects are saved
private struct GeneralSettings: View {
    @State private var folder = ProjectSaveLocation.folder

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
                Text("Used when you quit without an open project, and as the first place Open and Save As look.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .groupedFormStyle()
    }
}

// MARK: - Appearance

/// Light or dark app, and the colour of space in the Preview
private struct AppearanceSettings: View {
    @ObservedObject var model: AppModel
    @AppStorage(AppTheme.storageKey) private var theme = AppTheme.system

    var body: some View {
        Form {
            Section("App") {
                Picker("Appearance", selection: $theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.rawValue).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                Text("System follows the light or dark setting of your Mac.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Preview") {
                HStack {
                    ColorPicker("Space Colour", selection: $model.spaceColor, supportsOpacity: false)
                    Button {
                        model.spaceColor = PreviewMinimapView.defaultSpaceColor
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Back to the default light grey")
                }
                Text("The colour around and between the two worlds in the Preview. Also in the sidebar.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .groupedFormStyle()
        .onChange(of: theme) { newTheme in newTheme.apply() }
    }
}

// MARK: - Updates & Version

/// This version, and checking for newer ones
private struct UpdateSettings: View {
    @ObservedObject var updates: UpdateChecker
    @AppStorage(UpdateChecker.checkAtLaunchKey) private var checkAutomatically = true

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }
    private var chip: String {
        #if arch(arm64)
        return "Apple silicon"
        #else
        return "Intel"
        #endif
    }

    var body: some View {
        Form {
            Section("Version") {
                LabeledRow("Horizore") {
                    Text("\(version) (build \(build))").textSelection(.enabled)
                }
                LabeledRow("This Mac") {
                    Text("macOS \(ProcessInfo.processInfo.operatingSystemVersionString) · \(chip)")
                        .foregroundColor(.secondary)
                }
                Link("What's new in each version", destination: AppLinks.changelog)
            }

            Section("Updates") {
                HStack {
                    Button("Check Now") {
                        Task { await updates.check(userInitiated: true, showsAlert: false) }
                    }
                    .disabled(updates.isChecking)
                    if updates.isChecking {
                        ProgressView().controlSize(.small)
                    } else if let result = updates.lastResult {
                        Text(result)
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    if updates.available != nil {
                        Text("See the update window")
                            .font(.caption)
                            .foregroundColor(.accentColor)
                    }
                }
                if let checked = updates.lastChecked {
                    Text("Last checked \(checked.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Toggle("Check for updates automatically", isOn: $checkAutomatically)
                Text("When Horizore opens, the moment a new version is published, and every 30 minutes. Takes effect the next time Horizore opens.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .groupedFormStyle()
    }
}

// MARK: - Source Code

/// Links to the GitHub repository
private struct SourceCodeSettings: View {
    @State private var copied = false

    var body: some View {
        Form {
            Section("GitHub") {
                LabeledRow("Repository") {
                    Link("github.com/Skeftite/horizoreMac", destination: AppLinks.repository)
                }
                HStack {
                    Button {
                        NSWorkspace.shared.open(AppLinks.repository)
                    } label: {
                        Label("Open on GitHub", systemImage: "safari")
                    }
                    Button {
                        NSWorkspace.shared.open(AppLinks.sourceZip)
                    } label: {
                        Label("Download Source (.zip)", systemImage: "arrow.down.circle")
                    }
                }
                Text("The zip has the whole Xcode project; open Horizore.xcodeproj and press ⌘R to build it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section("Clone with git") {
                HStack {
                    Text(AppLinks.cloneCommand)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(AppLinks.cloneCommand, forType: .string)
                        copied = true
                    }
                }
            }
        }
        .groupedFormStyle()
    }
}
