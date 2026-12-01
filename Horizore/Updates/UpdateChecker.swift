import SwiftUI
import Combine
import AppKit

/// Where Horizore looks for new versions: a Supabase project with a public, read-only `releases`
/// table (see Supabase/schema.sql and Supabase/PUBLISHING.md). Paste the project's URL and its anon
/// (publishable) key here. Never put the service-role / secret key in the app.
enum UpdateConfig {
    static let supabaseURL = "https://aybcyfywjmxyydefturv.supabase.co"
    static let anonKey = "sb_publishable_ijdpDFeiUpkejJ77UphCjg_ir9sIPsF"

    static var isConfigured: Bool {
        !supabaseURL.contains("YOUR-PROJECT-REF") && !anonKey.contains("YOUR-ANON-KEY")
    }

    /// Legacy anon keys are JWTs (they start with "eyJ"); new publishable keys ("sb_publishable_…") are not
    static var keyIsJWT: Bool { anonKey.hasPrefix("eyJ") }
}

/// A major.minor.fix version, compared number by number (so 1.10.0 is newer than 1.9.0)
struct AppVersion: Comparable, CustomStringConvertible {
    let parts: [Int]

    init?(_ string: String) {
        let numbers = string.trimmingCharacters(in: .whitespaces).split(separator: ".").map { Int($0) }
        guard (1...3).contains(numbers.count), !numbers.contains(nil) else { return nil }
        parts = numbers.compactMap { $0 } + Array(repeating: 0, count: 3 - numbers.count)
    }

    /// The version of the running app (MARKETING_VERSION)
    static var current: AppVersion {
        let string = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return string.flatMap(AppVersion.init) ?? AppVersion("0.0.0")!
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }

    var description: String { parts.map(String.init).joined(separator: ".") }
}

/// One row of the `releases` table
struct Release: Decodable, Identifiable {
    let version: String
    /// The commits in this version, typed in the dashboard, one per line
    let notes: String
    /// Link to the installer (.pkg) in the "releases" storage bucket
    let downloadURL: URL
    let minMacOS: String?
    let publishedAt: String?

    var id: String { version }

    enum CodingKeys: String, CodingKey {
        case version, notes
        case downloadURL = "download_url"
        case minMacOS = "min_macos"
        case publishedAt = "published_at"
    }

    var appVersion: AppVersion? { AppVersion(version) }

    /// One entry per non-empty line of the notes, without a leading "-", "*" or "•". An HTML line
    /// break ("<br>", "<br/>", "<br />") typed in the dashboard counts as a new line too.
    var commits: [String] {
        let lines = notes.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        return lines.split(whereSeparator: \.isNewline).compactMap { line in
            var text = line.trimmingCharacters(in: .whitespaces)
            if let first = text.first, "-*•".contains(first) {
                text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            return text.isEmpty ? nil : text
        }
    }

    /// The day it was published, e.g. "2026-11-29"
    var publishedDay: String? { publishedAt.map { String($0.prefix(10)) } }

    /// Whether this Mac's macOS is new enough for it
    var runsOnThisMac: Bool {
        guard let minimum = minMacOS.flatMap(AppVersion.init) else { return true }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return AppVersion("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)").map { $0 >= minimum } ?? true
    }
}

/// A short message for an alert (results of a check the user asked for, or of a download)
struct UpdateMessage: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

/// Checks Supabase for a newer version, downloads its installer and starts it. The window shows
/// `available` as a sheet and `message` as an alert.
///
/// New versions are noticed three ways: at launch, instantly through Supabase Realtime while the app
/// is open (when a release is published), and every 30 minutes as a fallback in case the live
/// connection is down.
final class UpdateChecker: ObservableObject {
    /// A newer release to offer (shown as the update window)
    @Published var available: Release?
    @Published var message: UpdateMessage?
    @Published private(set) var isChecking = false
    @Published private(set) var isDownloading = false
    /// The installer of `available`, once it has been downloaded
    @Published private(set) var downloadedInstaller: URL?
    /// Result of the last check, in a few words (shown in Settings ▸ Updates & Version)
    @Published private(set) var lastResult: String?
    @Published private(set) var lastChecked: Date?

    /// Called right before the installer opens, so the app can save its settings
    var prepareForInstall: (() -> Void)?

    private let listener = ReleaseListener()
    private var pollTask: Task<Void, Never>?

    private static let skippedKey = "skippedUpdateVersion"
    static let checkAtLaunchKey = "checkForUpdatesAtLaunch"
    private static let pollSeconds = 30.0 * 60

    enum UpdateError: LocalizedError {
        case server(Int)

        var errorDescription: String? {
            switch self {
            case .server(let code): return "The update server answered with error \(code)."
            }
        }
    }

    // MARK: Automatic checks

    /// Checks now, then listens for new releases (Realtime) and checks every 30 minutes
    func startAutomaticChecks() {
        guard UpdateConfig.isConfigured, pollTask == nil else { return }
        listener.onChange = { [weak self] in
            Task { await self?.check(userInitiated: false) }
        }
        listener.start()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check(userInitiated: false)
                try? await Task.sleep(nanoseconds: UInt64(Self.pollSeconds * 1_000_000_000))
            }
        }
    }

    // MARK: Checking

    /// Looks for a newer published version. A check the user asked for always reports its result
    /// (as an alert, unless `showsAlert` is false because the caller shows `lastResult` itself); the
    /// automatic ones only speak up when there is something new (and not skipped).
    func check(userInitiated: Bool, showsAlert: Bool = true) async {
        guard !isChecking else { return }
        let alerts = userInitiated && showsAlert
        guard UpdateConfig.isConfigured else {
            lastResult = "Updates aren't set up yet."
            if alerts {
                message = UpdateMessage(
                    title: "Updates aren't set up yet",
                    text: "Add your Supabase project URL and anon key to UpdateConfig in UpdateChecker.swift. See Supabase/PUBLISHING.md."
                )
            }
            return
        }

        isChecking = true
        defer { isChecking = false }
        do {
            let releases = try await fetchReleases()
            let current = AppVersion.current
            let newest = releases
                .compactMap { release in release.appVersion.map { (release, $0) } }
                .max { $0.1 < $1.1 }
            lastChecked = Date()
            if let (release, version) = newest, version > current {
                lastResult = "Horizore \(release.version) is available."
                if userInitiated || UserDefaults.standard.string(forKey: Self.skippedKey) != release.version {
                    // Keep a finished download if it is still the same version
                    if available?.version != release.version { downloadedInstaller = nil }
                    available = release
                }
            } else {
                lastResult = "You're up to date."
                if alerts {
                    message = UpdateMessage(title: "You're up to date", text: "Horizore \(current) is the newest version.")
                }
            }
        } catch {
            lastChecked = Date()
            lastResult = "Couldn't check: \(error.localizedDescription)"
            if alerts {
                message = UpdateMessage(title: "Couldn't check for updates", text: error.localizedDescription)
            }
        }
    }

    /// Published releases from the `releases` table (Supabase's REST API, read with the anon key)
    private func fetchReleases() async throws -> [Release] {
        guard var components = URLComponents(string: UpdateConfig.supabaseURL + "/rest/v1/releases") else {
            throw URLError(.badURL)
        }
        components.queryItems = [
            URLQueryItem(name: "select", value: "version,notes,download_url,min_macos,published_at"),
            URLQueryItem(name: "published", value: "eq.true")
        ]
        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(UpdateConfig.anonKey, forHTTPHeaderField: "apikey")
        // JWT anon keys also go in Authorization; new publishable keys must not
        if UpdateConfig.keyIsJWT {
            request.setValue("Bearer \(UpdateConfig.anonKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateError.server(http.statusCode)
        }
        return try JSONDecoder().decode([Release].self, from: data)
    }

    // MARK: Downloading and installing

    /// Downloads the release's installer into the Downloads folder
    func download(_ release: Release) async {
        guard !isDownloading else { return }
        isDownloading = true
        defer { isDownloading = false }
        do {
            let (temporary, response) = try await URLSession.shared.download(from: release.downloadURL)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw UpdateError.server(http.statusCode)
            }

            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                .resolvingSymlinksInPath()
            let name = release.downloadURL.lastPathComponent.isEmpty
                ? "Horizore-\(release.version).pkg"
                : release.downloadURL.lastPathComponent
            let destination = Self.freeName(name, in: downloads)
            try FileManager.default.moveItem(at: temporary, to: destination)
            downloadedInstaller = destination
        } catch {
            message = UpdateMessage(title: "Couldn't download the update", text: error.localizedDescription)
        }
    }

    /// Saves the settings, opens the downloaded installer and quits, so the installer can replace the
    /// app. The settings live outside the app (preferences and the settings database), so the new
    /// version starts with them. The quit prompt still offers to save the current project.
    func installAndQuit() {
        guard let installer = downloadedInstaller else { return }
        prepareForInstall?()
        UserDefaults.standard.synchronize()
        guard NSWorkspace.shared.open(installer) else {
            message = UpdateMessage(
                title: "Couldn't open the installer",
                text: "Open \(installer.lastPathComponent) in your Downloads folder yourself."
            )
            NSWorkspace.shared.activateFileViewerSelecting([installer])
            return
        }
        available = nil
        NSApp.terminate(nil)
    }

    func showInstallerInFinder() {
        if let installer = downloadedInstaller {
            NSWorkspace.shared.activateFileViewerSelecting([installer])
        }
    }

    /// Don't offer this version again automatically (a manual check still shows it)
    func skip(_ release: Release) {
        UserDefaults.standard.set(release.version, forKey: Self.skippedKey)
        available = nil
    }

    /// "name.pkg", or "name 2.pkg", "name 3.pkg"… if that is taken
    private static func freeName(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }
}

/// Listens to Supabase Realtime for changes to the `releases` table, so a release is noticed within
/// seconds of being published. Speaks Realtime's websocket protocol directly (no extra package):
/// join a channel for postgres changes on public.releases, send a heartbeat every 25 seconds, and
/// reconnect with a growing delay if the connection drops. Row level security still applies, so
/// only published releases come through.
final class ReleaseListener {
    var onChange: (() -> Void)?
    private var loop: Task<Void, Never>?

    func start() {
        guard loop == nil, UpdateConfig.isConfigured else { return }
        loop = Task { [weak self] in
            var delay = 5.0
            while !Task.isCancelled {
                let connected = await self?.listenOnce() ?? false
                delay = connected ? 5 : min(delay * 2, 300)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    /// One connection, until it drops. Returns whether it got as far as receiving anything.
    private func listenOnce() async -> Bool {
        let host = UpdateConfig.supabaseURL
            .replacingOccurrences(of: "https://", with: "wss://")
            .replacingOccurrences(of: "http://", with: "ws://")
        guard var components = URLComponents(string: host + "/realtime/v1/websocket") else { return false }
        components.queryItems = [
            URLQueryItem(name: "apikey", value: UpdateConfig.anonKey),
            URLQueryItem(name: "vsn", value: "1.0.0")
        ]
        guard let url = components.url else { return false }

        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()
        defer { socket.cancel(with: .goingAway, reason: nil) }

        // Built in typed pieces: one big nested literal is slow for the compiler to type-check
        let changes: [String: String] = ["event": "*", "schema": "public", "table": "releases"]
        var config: [String: Any] = [:]
        config["broadcast"] = ["self": false] as [String: Bool]
        config["presence"] = ["key": ""] as [String: String]
        config["postgres_changes"] = [changes]
        var payload: [String: Any] = ["config": config]
        if UpdateConfig.keyIsJWT { payload["access_token"] = UpdateConfig.anonKey }
        let join: [String: Any] = [
            "topic": "realtime:horizore-releases",
            "event": "phx_join",
            "payload": payload,
            "ref": "1",
            "join_ref": "1"
        ]
        guard await send(join, on: socket) else { return false }

        // Keep the connection alive
        let heartbeat = Task { [weak self] in
            var ref = 2
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                let beat: [String: Any] = ["topic": "phoenix", "event": "heartbeat", "payload": [String: Any](), "ref": String(ref)]
                guard await self?.send(beat, on: socket) == true else { return }
                ref += 1
            }
        }
        defer { heartbeat.cancel() }

        var receivedAnything = false
        while !Task.isCancelled {
            guard let message = try? await socket.receive() else { break }
            receivedAnything = true
            guard case .string(let text) = message,
                  let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  let event = object["event"] as? String else { continue }
            // A release was added, changed (e.g. published) or removed
            if event == "postgres_changes" { onChange?() }
        }
        return receivedAnything
    }

    private func send(_ object: [String: Any], on socket: URLSessionWebSocketTask) async -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return false }
        do {
            try await socket.send(.string(text))
            return true
        } catch {
            return false
        }
    }
}

/// The window that offers a new version
struct UpdateView: View {
    let release: Release
    @ObservedObject var checker: UpdateChecker

    private func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("A new version of Horizore is available")
                        .font(.headline)
                    Text("Horizore \(release.version) is out. You have \(AppVersion.current.description).")
                        .foregroundColor(.secondary)
                    if let day = release.publishedDay {
                        Text("Released \(day)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Text("Commits")
                .font(.subheadline.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if release.commits.isEmpty {
                        Text("No commits listed.")
                            .foregroundColor(.secondary)
                    }
                    ForEach(Array(release.commits.enumerated()), id: \.offset) { _, commit in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "smallcircle.filled.circle")
                                .font(.system(size: 7))
                                .foregroundColor(.accentColor)
                            Text(attributed(commit))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(10)
            }
            .frame(height: 180)
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            if !release.runsOnThisMac, let minimum = release.minMacOS {
                Label("This version needs macOS \(minimum) or later.", systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }

            Text(checker.downloadedInstaller == nil
                 ? "Your settings are kept. Horizore isn't signed by Apple, so macOS may ask you to allow the installer in System Settings ▸ Privacy & Security ▸ Open Anyway."
                 : "Ready to install. Horizore saves your settings, opens the installer and quits. If macOS blocks the installer, allow it in System Settings ▸ Privacy & Security ▸ Open Anyway.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Skip This Version") { checker.skip(release) }
                Spacer()
                Button("Later") { checker.available = nil }
                    .keyboardShortcut(.cancelAction)
                if checker.downloadedInstaller != nil {
                    Button("Show in Finder") { checker.showInstallerInFinder() }
                    Button("Install and Quit") { checker.installAndQuit() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button {
                        Task { await checker.download(release) }
                    } label: {
                        if checker.isDownloading {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Download")
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(checker.isDownloading || !release.runsOnThisMac)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
