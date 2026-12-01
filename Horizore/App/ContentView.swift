import SwiftUI
import Combine
import UniformTypeIdentifiers

enum WormholeShape: String, CaseIterable, Identifiable {
    case hourglass = "Hourglass"
    case flaredFunnel = "Flared Funnel"
    case exponential = "Exponential"
    case cylindrical = "Cylindrical"

    var id: String { rawValue }
}

enum WormholeViewMode: String, CaseIterable, Identifiable {
    case orbit = "Orbit View"
    case mouth = "Mouth View"

    var id: String { rawValue }
}

enum ShapeType: String, CaseIterable {
    case sphere, box, torus, pyramid
}

/// Tunnel wall radius at `u` (0 = the throat, 1 = where it meets the sheet). Sharpness is how
/// abruptly the tube turns into the sheet: at 0 it widens gradually all the way (very smooth), at 1
/// it stays a narrow tube and flares out only right at the sheet, meeting it at a corner (very sharp).
func calculateWormholeRadius(u: Double, minR: Double, maxR: Double, sharpness: Double, shape: WormholeShape) -> Double {
    let clampedU = min(max(u, 0.0), 1.0)
    let s = min(max(sharpness, 0), 1)
    switch shape {
    case .hourglass:
        return minR + (maxR - minR) * pow(clampedU, 2 + 10 * s)
    case .flaredFunnel:
        return minR + (maxR - minR) * pow(clampedU, 1.2 + 8 * s)
    case .exponential:
        let k = 1.5 + 8.0 * s
        let denom = exp(k) - 1.0
        let val = (exp(k * clampedU) - 1.0) / max(0.001, denom)
        return minR + (maxR - minR) * val
    case .cylindrical:
        let flareStart = 0.3 + 0.62 * s
        if clampedU < flareStart {
            return minR
        } else {
            let rel = (clampedU - flareStart) / (1.0 - flareStart)
            return minR + (maxR - minR) * pow(rel, 2)
        }
    }
}

/// Where the observer (the robot) is on its way between the two worlds. Written by the POV
/// minimap, read by the embedding minimap.
final class ExplorerState: ObservableObject {
    /// Proper distance from the throat: positive in world A, negative in world B
    @Published var signedDistance = 12.0
    /// Angle around the tunnel axis
    @Published var azimuth = 0.0
}

extension Notification.Name {
    static let dropShape = Notification.Name("DropShapeNotification")
    static let clearScene = Notification.Name("ClearSceneNotification")
}

enum MinimapID: String, CaseIterable, Identifiable {
    case pov1, preview, pov2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pov1: return "Minimap 1: POV1"
        case .preview: return "Preview: Embedding"
        case .pov2: return "Minimap 2: POV2"
        }
    }

    var subtitle: String {
        switch self {
        case .pov1: return "How we see the wormhole"
        case .preview: return "Above & under vertical tunnel"
        case .pov2: return "Starts in the other world"
        }
    }

    var color: Color {
        switch self {
        case .pov1: return .cyan
        case .preview: return .orange
        case .pov2: return .green
        }
    }
}

enum MinimapLayout: String, CaseIterable, Identifiable {
    case focus = "Main + side"
    case sideBySide = "Side by side"
    case stacked = "Stacked"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .focus: return "rectangle.split.2x2"
        case .sideBySide: return "rectangle.split.3x1"
        case .stacked: return "rectangle.split.1x2"
        }
    }
}

/// Where the three minimaps and the two dividers go (frames 0-2 are the minimaps in slot order, 3 and 4
/// the dividers). The window places them in one ZStack for every mode, so switching modes never
/// rebuilds the minimaps. (Plain frames rather than SwiftUI's Layout, which needs macOS 13.)
enum MinimapGridLayout {
    static let handle: CGFloat = 12

    /// Whether divider `index` (0 or 1) is a vertical bar, i.e. separates things left from right
    static func isVerticalBar(_ index: Int, mode: MinimapLayout) -> Bool {
        switch mode {
        case .sideBySide: return true
        case .stacked: return false
        case .focus: return index == 0
        }
    }

    /// Frames of minimap slots 0-2, then divider 0 and divider 1 (origin top-left)
    static func frames(mode: MinimapLayout, weights: [CGFloat], mainShare: CGFloat, sideSplit: CGFloat, size: CGSize) -> [CGRect] {
        let h = handle
        switch mode {
        case .sideBySide, .stacked:
            let horizontal = mode == .sideBySide
            let minimum: CGFloat = horizontal ? 180 : 130
            let axis = horizontal ? size.width : size.height
            let usable = max(axis - 2 * h, minimum * 3)
            let lengths = panelLengths(weights: weights, usable: usable, minimum: minimum)

            var panels: [CGRect] = []
            var bars: [CGRect] = []
            var position: CGFloat = 0
            for i in 0..<3 {
                panels.append(horizontal
                    ? CGRect(x: position, y: 0, width: lengths[i], height: size.height)
                    : CGRect(x: 0, y: position, width: size.width, height: lengths[i]))
                position += lengths[i]
                if i < 2 {
                    bars.append(horizontal
                        ? CGRect(x: position, y: 0, width: h, height: size.height)
                        : CGRect(x: 0, y: position, width: size.width, height: h))
                    position += h
                }
            }
            return panels + bars

        case .focus:
            // One large minimap on the left, the other two stacked on the right
            let minMain: CGFloat = 320
            let minSide: CGFloat = 220
            let usableWidth = max(size.width - h, minMain + minSide)
            let mainWidth = min(max(usableWidth * mainShare, minMain), usableWidth - minSide)
            let sideWidth = usableWidth - mainWidth
            let availableHeight = max(size.height - h, 260)
            let topHeight = min(max(availableHeight * sideSplit, 130), availableHeight - 130)
            let bottomHeight = availableHeight - topHeight
            return [
                CGRect(x: 0, y: 0, width: mainWidth, height: size.height),
                CGRect(x: mainWidth + h, y: 0, width: sideWidth, height: topHeight),
                CGRect(x: mainWidth + h, y: topHeight + h, width: sideWidth, height: bottomHeight),
                CGRect(x: mainWidth, y: 0, width: h, height: size.height),
                CGRect(x: mainWidth + h, y: topHeight, width: sideWidth, height: h)
            ]
        }
    }

    /// Lengths of the three panels along the layout axis
    static func panelLengths(weights: [CGFloat], usable: CGFloat, minimum: CGFloat) -> [CGFloat] {
        let total = max(weights.reduce(0, +), 0.001)
        var lengths = weights.map { max($0 / total * usable, minimum) }
        let sum = lengths.reduce(0, +)
        lengths = lengths.map { $0 * usable / sum }
        return lengths
    }
}

/// State shared between the window and the menu bar commands. The objects inside it (scene, cameras,
/// observers, updates) publish their own changes; views observe the ones they show.
final class AppModel: ObservableObject {
    @Published var wormholeShape: WormholeShape = .hourglass { didSet { scheduleSave() } }
    let explorer = ExplorerState()
    /// Position of the observer of Minimap 2 (POV2)
    let secondExplorer = ExplorerState()
    let scene = ObjectStore()
    /// Camera of Minimap 1 (POV1)
    let povCamera = POVCamera()
    /// Camera of Minimap 2 (POV2), independent of the first one; it starts in the other world
    let secondCamera: POVCamera = {
        let camera = POVCamera()
        camera.homeInOtherWorld = true
        camera.avatarIsBlack = true
        camera.jump(toOtherWorld: true)
        return camera
    }()
    /// The POV camera the pointer was last over: menus and the toolbar act on it
    @Published var activeCamera: POVCamera?

    /// What menus and the toolbar should steer
    var currentCamera: POVCamera { activeCamera ?? povCamera }
    @Published var minimapLayout: MinimapLayout = .focus { didSet { scheduleSave() } }
    /// Relative sizes of the three minimaps (normalised when used)
    @Published var weights: [CGFloat] = AppModel.defaultWeights

    static let defaultWeights: [CGFloat] = [0.4, 0.3, 0.3]
    static let defaultMainShare: CGFloat = 0.6
    static let defaultSideSplit: CGFloat = 0.5

    /// "Main + side" mode: share of the width for the large minimap, and of the height for the upper small one
    @Published var focusMainShare: CGFloat = AppModel.defaultMainShare
    @Published var focusSideSplit: CGFloat = AppModel.defaultSideSplit

    /// The default arrangement: Minimap 1 large on the left, the Preview and Minimap 2 stacked on the right
    func resetArrangement() {
        order = MinimapID.allCases
        weights = Self.defaultWeights
        focusMainShare = Self.defaultMainShare
        focusSideSplit = Self.defaultSideSplit
        minimapLayout = .focus
    }

    /// Which minimap is in which slot; changed by dragging a minimap onto another one
    @Published var order: [MinimapID] = MinimapID.allCases

    /// Swaps two minimaps. Each one keeps the size it had.
    func swapMinimaps(_ first: MinimapID, _ second: MinimapID) {
        guard first != second,
              let a = order.firstIndex(of: first),
              let b = order.firstIndex(of: second) else { return }
        order.swapAt(a, b)
        weights.swapAt(a, b)
    }

    /// Looks for new versions on the update server (Supabase)
    let updates = UpdateChecker()

    /// The .whsf file that is open (shown in the window title, used by File ▸ Save), if any
    @Published var projectURL: URL?
    /// The project's contents when it was last opened or saved (or when the app started), to know
    /// whether quitting should ask to save. See `hasUnsavedChanges`.
    var savedProjectSnapshot: Data?

    // Friendly extras: the help guide and short announcements
    @Published var showHelp = false
    @Published var toast: String?
    private var toastTask: Task<Void, Never>?

    @MainActor
    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { toast = nil }
        }
    }

    func resetOrder() {
        resetArrangement()
    }

    // Wormhole settings (the sliders), here so the menu bar can change them too
    @Published var tunnelSharpness: Double = 0.5 { didSet { scheduleSave() } }
    @Published var tunnelLength: Double = 10 { didSet { scheduleSave() } }
    @Published var tunnelRadius: Double = 1.5 { didSet { scheduleSave() } }
    /// How far the tunnel has grown, 0...100. Up to `connectReach` the two closed peaks grow toward
    /// each other (nothing can pass); there they meet as a narrow neck, which then widens until it
    /// has the full Radius at 100, like the reference video.
    @Published var tunnelReach: Double = 100 { didSet { scheduleSave() } }

    /// Colour of the space around the two sheets in the Preview
    @Published var spaceColor = PreviewMinimapView.defaultSpaceColor { didSet { scheduleSave() } }

    // MARK: Auto-save
    // The settings are saved to a SQLite file (see SettingsDatabase) half a second after the last
    // change, so dragging a slider writes once, and once more when the app quits.

    private var saveTask: Task<Void, Never>?

    init() {
        let saved = SettingsDatabase.shared.load()
        if let v = saved["shape"].flatMap(WormholeShape.init(rawValue:)) { wormholeShape = v }
        if let v = saved["sharpness"].flatMap(Double.init) { tunnelSharpness = min(max(v, 0), 1) }
        if let v = saved["length"].flatMap(Double.init) { tunnelLength = min(max(v, 0), 30) }
        if let v = saved["radius"].flatMap(Double.init) { tunnelRadius = min(max(v, 0.5), 4) }
        if let v = saved["reach"].flatMap(Double.init) { tunnelReach = min(max(v, 0), 100) }
        if let v = saved["spaceColor"].flatMap(Self.color(hex:)) { spaceColor = v }
        if let v = saved["minimapLayout"].flatMap(MinimapLayout.init(rawValue:)) { minimapLayout = v }

        // An update saves the settings before its installer replaces the app. (They are also saved
        // when the app quits: see AppDelegate.applicationWillTerminate.)
        updates.prepareForInstall = { [weak self] in self?.saveSettings() }

        // Nothing has been changed yet
        markProjectSaved()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveSettings()
        }
    }

    /// Writes the current settings to the database now
    func saveSettings() {
        saveTask?.cancel()
        SettingsDatabase.shared.save([
            "shape": wormholeShape.rawValue,
            "sharpness": String(tunnelSharpness),
            "length": String(tunnelLength),
            "radius": String(tunnelRadius),
            "reach": String(tunnelReach),
            "spaceColor": Self.hex(spaceColor),
            "minimapLayout": minimapLayout.rawValue,
        ])
    }

    /// "#RRGGBB" in sRGB, easy to read in DBeaver
    static func hex(_ color: Color) -> String {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return "#DCDEDC" }
        func byte(_ c: CGFloat) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    static func color(hex: String) -> Color? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        return Color(.sRGB,
                     red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }

    /// Reach at which the two peaks meet and the worlds connect
    static let connectReach = 50.0

    var tunnelConnected: Bool { tunnelReach >= Self.connectReach }

    /// How far the closed peaks have grown, 0...100 (100 = they meet). The minimaps take this as
    /// their `reach`, so they are connected exactly when it is 100.
    var peakReach: Double { min(max(tunnelReach, 0) / Self.connectReach * 100, 100) }

    /// How far the connected throat has opened, 0 (just met) ... 1 (full Radius)
    var tunnelOpening: Double {
        guard tunnelConnected else { return 0 }
        return min((tunnelReach - Self.connectReach) / (100 - Self.connectReach), 1)
    }

    /// Throat radius that is actually open: a narrow neck when the peaks first meet, growing to
    /// the Radius setting at 100%. Before they meet the closed pits keep the full Radius.
    var openRadius: Double {
        tunnelConnected ? tunnelRadius * (0.15 + 0.85 * tunnelOpening) : tunnelRadius
    }

    /// The pit in each world's ground and where the wormhole's centre is. While the peaks grow the
    /// pit deepens from a soft puddle into a pointed funnel, with the centre at its tip. When they
    /// meet, the opening appears in the pit and quickly floats up to eye level as it widens, while
    /// the pit fills back in. Like the reference video, the open ball never touches the ground: a
    /// ball sunk in the ground (or seen from above) shows the other world's floor, our own sky bent
    /// around under it and the grass beside it smeared into swirls.
    var tunnelPit: TunnelPit {
        let fullDepth = tunnelRadius * 2.4
        let groundBelowCenter = -ObjectStore.floorLevel
        // Same width as the mouth in the Preview: wide when smooth, narrow when sharp
        var pit = TunnelPit(spread: tunnelRadius * (1.5 + 2 * (1 - tunnelSharpness)))
        if tunnelConnected {
            let o = tunnelOpening
            let eased = o * o * (3 - 2 * o)
            pit.depth = fullDepth * (1 - eased)
            pit.pointedness = 1
            pit.shade = 0.35 * (1 - eased)
            // Lowest the centre may sit: the ball (with the bent light around it, about twice the
            // open radius) must clear the pit's funnel walls, which slope at about depth / spread
            let slope = pit.depth / pit.spread
            let clearance = 2 * openRadius * (1 + slope * slope).squareRoot()
            let lowest = max(groundBelowCenter + pit.depth - clearance, 0)
            // At eye level by 40% of the opening, so most of the range looks like the video
            let r = min(o / 0.4, 1)
            pit.drop = lowest * (1 - r * r * (3 - 2 * r))
        } else {
            let grown = peakReach / 100
            pit.depth = fullDepth * (0.03 + 0.97 * grown)
            pit.pointedness = grown
            pit.shade = 0.35 * (0.4 + 0.6 * grown)
            pit.drop = groundBelowCenter + pit.depth
        }
        return pit
    }

    func applyPreset(_ preset: WormholePreset) {
        wormholeShape = preset.shape
        tunnelSharpness = preset.sharpness
        tunnelLength = preset.length
        tunnelRadius = preset.radius
    }

    /// Makes one minimap the large one: moves it to the main slot and switches to "Main + side"
    func enlargeMinimap(_ index: Int) {
        let id = MinimapID.allCases[index]
        if let from = order.firstIndex(of: id), from != 0 {
            order.swapAt(from, 0)
            weights.swapAt(from, 0)
        }
        minimapLayout = .focus
        focusMainShare = 0.75
    }
}

enum WormholePreset: String, CaseIterable, Identifiable {
    case standard = "Standard"
    case narrowLong = "Narrow and long"
    case wideShort = "Wide and short"
    case sharpFunnel = "Sharp funnel"

    var id: String { rawValue }

    var shape: WormholeShape {
        switch self {
        case .standard, .wideShort: return .hourglass
        case .narrowLong: return .cylindrical
        case .sharpFunnel: return .flaredFunnel
        }
    }

    var sharpness: Double {
        switch self {
        case .standard: return 0.5
        case .narrowLong: return 0.3
        case .wideShort: return 0.7
        case .sharpFunnel: return 1.0
        }
    }

    var length: Double {
        switch self {
        case .standard: return 10
        case .narrowLong: return 26
        case .wideShort: return 5
        case .sharpFunnel: return 12
        }
    }

    var radius: Double {
        switch self {
        case .standard: return 1.5
        case .narrowLong: return 0.7
        case .wideShort: return 3.2
        case .sharpFunnel: return 1.8
        }
    }
}

struct TunnelContentView: View {
    @ObservedObject var model: AppModel
    // The objects inside the model that this window shows, observed so it redraws when they change
    @ObservedObject private var scene: ObjectStore
    @ObservedObject private var povCamera: POVCamera
    @ObservedObject private var secondCamera: POVCamera
    @ObservedObject private var updates: UpdateChecker

    init(model: AppModel) {
        self.model = model
        _scene = ObservedObject(wrappedValue: model.scene)
        _povCamera = ObservedObject(wrappedValue: model.povCamera)
        _secondCamera = ObservedObject(wrappedValue: model.secondCamera)
        _updates = ObservedObject(wrappedValue: model.updates)
    }
    /// Minimap currently highlighted as a drop target while another one is dragged over it
    @State private var dropTarget: MinimapID?
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false

    // Shortcuts to the shared model (these are class instances, so nothing is copied)
    private var explorer: ExplorerState { model.explorer }
    private var secondExplorer: ExplorerState { model.secondExplorer }
    private var tunnelSharpness: Double { model.tunnelSharpness }
    private var tunnelLength: Double { model.tunnelLength }
    private var tunnelRadius: Double { model.tunnelRadius }
    private var tunnelReach: Double { model.tunnelReach }
    private var openRadius: Double { model.openRadius }
    private var activeCamera: POVCamera { model.currentCamera }
    private var wormholeShape: WormholeShape { model.wormholeShape }
    private var minimapLayout: MinimapLayout { model.minimapLayout }
    private var weights: [CGFloat] {
        get { model.weights }
        nonmutating set { model.weights = newValue }
    }


    var body: some View {
        HStack(spacing: 0) {
            // Inspector for the selected object: slides in on the left while something is selected
            if let selected = scene.selected {
                ScrollView {
                    objectInspector(selected)
                        .padding(14)
                }
                .frame(width: 250)
                .background(Color(NSColor.windowBackgroundColor).opacity(0.5))
                .transition(.move(edge: .leading).combined(with: .opacity))

                Divider()
            }

            // Main Stage: the minimaps, with draggable dividers to set how big each one is
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Telemetry Minimaps", systemImage: "macwindow.on.rectangle")
                        .font(.headline)
                    Spacer()
                    Picker("Layout", selection: $model.minimapLayout) {
                        ForEach(MinimapLayout.allCases) { layout in
                            Image(systemName: layout.symbol)
                                .help(layout.rawValue)
                                .tag(layout)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 130)
                }

                minimapArea

                statusBar
            }
            .padding(14)

            Divider()

            // Side Panel: Controls & Telemetry adjustments
            ScrollView {
                controls
                    .padding(14)
            }
            .frame(width: 310)
            .background(Color(NSColor.windowBackgroundColor).opacity(0.5))
        }
        .animation(.easeOut(duration: 0.2), value: scene.selectedID == nil)
        .navigationTitle(model.projectURL?.deletingPathExtension().lastPathComponent ?? "Horizore")
        // A .whsf file opened from Finder (double-click, or dropped on the Dock icon) loads into this
        // window instead of opening a new one
        .onOpenURL { url in
            guard url.isFileURL else { return }
            do {
                try model.openProject(at: url)
            } catch {
                NSAlert(error: error).runModal()
            }
        }
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        // The ideal size is the window's size when it first opens (defaultSize needs macOS 13)
        .frame(minWidth: 1000, idealWidth: 1150, minHeight: 620, idealHeight: 720)
        .toolbar {
            ToolbarItemGroup {
                Menu {
                    ForEach(ObjectKind.allCases) { kind in
                        Button {
                            scene.add(kind)
                        } label: {
                            Label(kind.rawValue, systemImage: kind.symbol)
                        }
                    }
                } label: {
                    Label("Add Object", systemImage: "plus.square")
                        .labelStyle(.titleAndIcon)
                }
                .help("Add an object")
                .disabled(!scene.canAdd)

                Button {
                    scene.sendSelectedThroughWormhole()
                } label: {
                    Label("Send Through", systemImage: "arrow.right.to.line")
                        .labelStyle(.titleAndIcon)
                }
                .help("Push the selected object through the wormhole")
                .disabled(scene.selectedID == nil)

                Button {
                    scene.removeSelected()
                } label: {
                    Label("Delete", systemImage: "trash")
                        .labelStyle(.titleAndIcon)
                }
                .help("Delete the selected object")
                .disabled(scene.selectedID == nil)
            }

            ToolbarItemGroup {
                Button {
                    model.showHelp = true
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                        .labelStyle(.titleAndIcon)
                }
                .help("How to use Horizore")
            }

            ToolbarItemGroup {
                Button {
                    activeCamera.reset()
                } label: {
                    Label("Reset View", systemImage: "arrow.counterclockwise")
                        .labelStyle(.titleAndIcon)
                }
                .help("Back to the start position")

                Button {
                    activeCamera.jump(toOtherWorld: !activeCamera.inOtherWorld)
                } label: {
                    Label("Switch World", systemImage: "arrow.left.arrow.right")
                        .labelStyle(.titleAndIcon)
                }
                .help("Jump to the start position in the other world")

                Button {
                    activeCamera.turnAround()
                } label: {
                    Label("Turn Around", systemImage: "arrow.uturn.left")
                        .labelStyle(.titleAndIcon)
                }
                .help("Turn the view 180°")
            }
        }
        .sheet(isPresented: $model.showHelp) {
            HelpView { model.showHelp = false }
        }
        // New version from the update server, and results of a check or download
        .sheet(item: $updates.available) { release in
            UpdateView(release: release, checker: model.updates)
        }
        .alert(
            model.updates.message?.title ?? "",
            isPresented: Binding(
                get: { model.updates.message != nil },
                set: { if !$0 { model.updates.message = nil } }
            ),
            presenting: model.updates.message
        ) { _ in
            Button("OK") {}
        } message: { message in
            Text(message.text)
        }
        .task {
            // At launch, live while open (Realtime) and every 30 minutes, unless turned off in Settings
            if UserDefaults.standard.object(forKey: UpdateChecker.checkAtLaunchKey) as? Bool ?? true {
                model.updates.startAutomaticChecks()
            }
        }
        .overlay(alignment: .bottom) { toastView }
        .onAppear {
            scene.throat = openRadius
            scene.connected = model.tunnelConnected
            scene.pit = model.tunnelPit
            if !hasSeenWelcome {
                hasSeenWelcome = true
                model.showHelp = true
            }
        }
        .onChange(of: scene.eventCount) { _ in model.showToast(scene.lastEvent) }
        .onChange(of: povCamera.crossings) { _ in
            model.showToast("Minimap 1: you travelled through the wormhole into world \(povCamera.inOtherWorld ? "B" : "A")")
        }
        .onChange(of: secondCamera.crossings) { _ in
            model.showToast("Minimap 2: you travelled through the wormhole into world \(secondCamera.inOtherWorld ? "B" : "A")")
        }
        .onChange(of: openRadius) { _ in scene.throat = openRadius }
        .onChange(of: model.tunnelPit) { _ in scene.pit = model.tunnelPit }
        .onChange(of: model.tunnelConnected) { _ in
            scene.connected = model.tunnelConnected
            model.showToast(model.tunnelConnected
                ? "The tunnel reached the other world: A and B are connected"
                : "The tunnel no longer reaches: A and B are cut off")
        }
    }

    /// One friendly line saying where you are and what to do next
    private var statusBar: some View {
        HStack(spacing: 10) {
            Text("v\(appVersion)")
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .help("Horizore version (major.minor.fix)")

            Divider().frame(height: 12)

            Label(
                "Minimap 1: world \(povCamera.inOtherWorld ? "B" : "A") · \(String(format: "%.1f", povCamera.distance)) from the throat",
                systemImage: "figure.walk"
            )
            .font(.caption.bold())
            .foregroundColor(povCamera.inOtherWorld ? .orange : .cyan)

            Divider().frame(height: 12)

            Text(statusTip)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.1)))
    }

    /// The app version (MARKETING_VERSION in the build settings), e.g. "1.1.2"
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private var statusTip: String {
        if let selected = scene.selected {
            return "\(selected.name) is in world \(selected.inOtherWorld ? "B" : "A"). Drag its arrows in Minimap 1, or use the panel on the left."
        }
        if scene.objects.isEmpty {
            return "Tip: add an object with the + button, then push it into the wormhole."
        }
        return "Click an object in Minimap 1 to select it. Press W to walk into the wormhole."
    }

    /// Short announcement that fades away, e.g. when something goes through the wormhole
    @ViewBuilder
    private var toastView: some View {
        if let text = model.toast {
            Label(text, systemImage: "sparkles")
                .font(.subheadline.bold())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .shadow(radius: 6)
                .padding(.bottom, 60)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// The minimaps and dividers in one container for every layout mode, so each minimap keeps its camera
    /// and view exactly as it was when the mode or the order changes.
    private var minimapArea: some View {
        GeometryReader { geo in
            let frames = MinimapGridLayout.frames(
                mode: model.minimapLayout, weights: model.weights,
                mainShare: model.focusMainShare, sideSplit: model.focusSideSplit, size: geo.size
            )

            ZStack(alignment: .topLeading) {
                ForEach(Array(model.order.enumerated()), id: \.element) { slot, id in
                    panel(for: id)
                        .frame(width: frames[slot].width, height: frames[slot].height)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.accentColor, lineWidth: 2)
                                .opacity(dropTarget == id ? 1 : 0)
                                .allowsHitTesting(false)
                        )
                        // Another minimap's header dropped here swaps the two
                        .onDrop(of: [.plainText], isTargeted: Binding(
                            get: { dropTarget == id },
                            set: { targeted in
                                if targeted { dropTarget = id } else if dropTarget == id { dropTarget = nil }
                            }
                        )) { providers in
                            guard let provider = providers.first else { return false }
                            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                                guard let name = object as? String, let dragged = MinimapID(rawValue: name) else { return }
                                Task { @MainActor in model.swapMinimaps(dragged, id) }
                            }
                            return true
                        }
                        // Last, so the highlight and the drop area move with the minimap
                        .offset(x: frames[slot].minX, y: frames[slot].minY)
                }

                ForEach(0..<2) { index in
                    splitHandle(index: index, frames: frames, size: geo.size)
                        .frame(width: frames[3 + index].width, height: frames[3 + index].height)
                        .offset(x: frames[3 + index].minX, y: frames[3 + index].minY)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .coordinateSpace(name: "minimapArea")
        }
    }

    /// Draggable divider. In the row and column modes it moves the boundary between two neighbours;
    /// in "Main + side" the first one resizes the large minimap, the second splits the right column.
    private func splitHandle(index: Int, frames: [CGRect], size: CGSize) -> some View {
        let mode = model.minimapLayout
        let vertical = MinimapGridLayout.isVerticalBar(index, mode: mode)
        let handle = MinimapGridLayout.handle
        return ZStack {
            Color.clear
            Capsule()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: vertical ? 3 : 36, height: vertical ? 36 : 3)
        }
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(coordinateSpace: .named("minimapArea"))
                .onChanged { value in
                    switch mode {
                    case .focus:
                        if index == 0 {
                            model.focusMainShare = min(max((value.location.x - handle / 2) / max(size.width - handle, 1), 0.25), 0.85)
                        } else {
                            model.focusSideSplit = min(max((value.location.y - handle / 2) / max(size.height - handle, 1), 0.15), 0.85)
                        }
                    case .sideBySide, .stacked:
                        let horizontal = mode == .sideBySide
                        let minimum: CGFloat = horizontal ? 180 : 130
                        let position = horizontal ? value.location.x : value.location.y
                        let lengths = frames.prefix(3).map { horizontal ? $0.width : $0.height }
                        let start = horizontal ? frames[index].minX : frames[index].minY
                        let pair = lengths[index] + lengths[index + 1]
                        var updated = lengths
                        updated[index] = min(max(position - handle / 2 - start, minimum), pair - minimum)
                        updated[index + 1] = pair - updated[index]
                        let total = updated.reduce(0, +)
                        model.weights = updated.map { $0 / total }
                    }
                }
        )
    }

    private func panel(for id: MinimapID) -> some View {
        switch id {
        case .pov1: return AnyView(pov1Panel)
        case .preview: return AnyView(previewPanel)
        case .pov2: return AnyView(pov2Panel)
        }
    }

    /// Title row of a minimap. Drag it onto another minimap to swap their places.
    private func minimapHeader(_ id: MinimapID) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(id.title)
                .font(.caption.bold())
                .foregroundColor(id.color)
            Spacer()
            Text(id.subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .contentShape(Rectangle())
        .help("Drag onto another minimap to swap places")
        .onDrag {
            NSItemProvider(object: id.rawValue as NSString)
        } preview: {
            Label(id.title, systemImage: "rectangle.on.rectangle")
                .padding(6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    // Minimap 1: POV1, the observer in world A
    private var pov1Panel: some View {
        VStack(alignment: .leading, spacing: 4) {
            minimapHeader(.pov1)

            POVMinimapView(
                sharpness: tunnelSharpness,
                length: tunnelLength,
                radius: openRadius,
                reach: model.peakReach,
                wormholeShape: wormholeShape,
                explorer: explorer,
                objects: scene,
                viewName: "POV1",
                camera: povCamera,
                onActivate: { model.activeCamera = povCamera }
            )
            .frame(maxHeight: .infinity)
        }
    }

    // Preview: the embedding diagram, 2 worlds above & under with a vertical tunnel
    private var previewPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            minimapHeader(.preview)

            PreviewMinimapView(
                sharpness: tunnelSharpness,
                length: tunnelLength,
                radius: tunnelRadius,
                reach: model.peakReach,
                opening: model.tunnelOpening,
                spaceColor: model.spaceColor,
                wormholeShape: wormholeShape,
                explorer: explorer,
                secondExplorer: secondExplorer,
                objects: scene
            )
            .frame(maxHeight: .infinity)
        }
    }

    // Minimap 2: POV2, the observer who starts in the other world
    private var pov2Panel: some View {
        VStack(alignment: .leading, spacing: 4) {
            minimapHeader(.pov2)

            POVMinimapView(
                sharpness: tunnelSharpness,
                length: tunnelLength,
                radius: openRadius,
                reach: model.peakReach,
                wormholeShape: wormholeShape,
                explorer: secondExplorer,
                objects: scene,
                viewName: "POV2",
                camera: secondCamera,
                onActivate: { model.activeCamera = secondCamera }
            )
            .frame(maxHeight: .infinity)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Wormhole Configuration")
                    .font(.headline)
                Spacer()
                Menu {
                    ForEach(WormholePreset.allCases) { preset in
                        Button(preset.rawValue) { model.applyPreset(preset) }
                    }
                } label: {
                    Label("Presets", systemImage: "wand.and.stars")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Try a ready-made wormhole")
            }

            VStack(spacing: 10) {
                HStack {
                    Text("Throat Shape Profile")
                        .font(.subheadline)
                    Spacer()
                    Picker("Shape Profile", selection: $model.wormholeShape) {
                        ForEach(WormholeShape.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.menu)
                }

                LabeledRow("Sharpness: \(String(format: "%.2f", tunnelSharpness))") {
                    Slider(value: $model.tunnelSharpness, in: 0...1)
                }
                .help("How abruptly the throat turns into the world around it. 0 is very smooth: a wide, gradual funnel. 1 is very sharp: a narrow tube that meets the ground at a corner.")
                LabeledRow("Length: \(String(format: "%.1f", tunnelLength))") {
                    Slider(value: $model.tunnelLength, in: 0...30)
                }
                .help("How long the tunnel between the two worlds is. The Preview shows it as the gap between the sheets. At 0 there is no tunnel at all: the two worlds meet directly and you see straight into the other one.")
                LabeledRow("Radius: \(String(format: "%.2f", tunnelRadius))") {
                    Slider(value: $model.tunnelRadius, in: 0.5...4)
                }
                .help("How wide the opening is. Objects closer than this to the centre fall through.")
                LabeledRow("Reach: \(Int(tunnelReach))% · \(model.tunnelConnected ? "connected" : "not connected")") {
                    Slider(value: $model.tunnelReach, in: 0...100, step: 1)
                }
                .help("How far the tunnel has grown. Up to 50 the two closed peaks grow toward each other and nothing can pass. At 50 they meet and connect A and B through a narrow neck, which widens to the full Radius at 100.")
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
                .help("Colour of the space around and between the two sheets in the Preview")
            }
            .padding()
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            objectsSection
        }
    }

    // MARK: Objects

    private var objectsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Objects")
                    .font(.headline)
                Spacer()
                Menu {
                    ForEach(ObjectKind.allCases) { kind in
                        Button {
                            scene.add(kind)
                        } label: {
                            Label(kind.rawValue, systemImage: kind.symbol)
                        }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(!scene.canAdd)
            }

            if scene.objects.isEmpty {
                Text("Add an object, then drag its arrows in Minimap 1 (or use the panel on the left) to push it into the wormhole. It comes out in the other world, shown in Minimap 2.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            VStack(spacing: 4) {
                ForEach(scene.objects) { object in
                    objectRow(object)
                }
            }

            if !scene.objects.isEmpty {
                Text("Select an object to edit it in the panel on the left.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func objectRow(_ object: SceneObject) -> some View {
        HStack(spacing: 8) {
            Image(systemName: object.kind.symbol)
                .frame(width: 16)
            Text(object.name)
                .font(.subheadline)
            Spacer()
            Text(object.inOtherWorld ? "B" : "A")
                .font(.caption.bold())
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.secondary.opacity(0.25)))
            Button(role: .destructive) {
                scene.remove(object.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(object.id == scene.selectedID ? Color.accentColor.opacity(0.25) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { scene.select(object.id) }
    }

    /// The panel on the left for the selected object: where it is, how big it is and what to do with
    /// it. Position and size stay in sync with the gizmo in Minimap 1.
    private func objectInspector(_ object: SceneObject) -> some View {
        // Width across (twice the sideways extent) against the tunnel's width at its narrowest
        let width = 2 * max(object.halfExtents.x, object.halfExtents.z)
        let tunnelWidth = 2 * openRadius
        let fits = width <= tunnelWidth

        return VStack(alignment: .leading, spacing: 14) {
            // Header: what is selected, in which world, and a button to close the panel
            HStack(spacing: 8) {
                Image(systemName: object.kind.symbol)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(object.name)
                        .font(.headline)
                    Text("In world \(object.inOtherWorld ? "B · desert" : "A · forest")")
                        .font(.caption)
                        .foregroundColor(object.inOtherWorld ? .orange : .green)
                }
                Spacer()
                Button {
                    scene.select(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Deselect (⇧⌘D)")
            }

            inspectorSection("Move", systemImage: "move.3d") {
                Text("Position from the wormhole centre. You can also drag the arrows in Minimap 1.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                coordinateField("X", color: GizmoAxis.x.color, value: object.position.x) { value in
                    move(to: { SIMD3(value, $0.position.y, $0.position.z) })
                }
                coordinateField("Y", color: GizmoAxis.y.color, value: object.position.z) { value in
                    move(to: { SIMD3($0.position.x, $0.position.y, value) })
                }
                coordinateField("Z", color: GizmoAxis.z.color, value: object.position.y) { value in
                    move(to: { SIMD3($0.position.x, value, $0.position.z) })
                }
                HStack {
                    Button {
                        scene.sendSelectedThroughWormhole()
                    } label: {
                        Label("Send Through", systemImage: "arrow.right.to.line")
                    }
                    .help("Push it into the wormhole (⌘↩)")
                    Button {
                        scene.resetSelected()
                    } label: {
                        Label("Back to Start", systemImage: "arrow.uturn.backward")
                    }
                    .help("Put it back where new objects start, in world A")
                }
                .controlSize(.small)
            }

            inspectorSection("Size", systemImage: "arrow.up.left.and.arrow.down.right") {
                LabeledRow("Size: \(String(format: "%.1f", object.size)) · \(String(format: "%.1f", width)) wide") {
                    Slider(
                        value: Binding(get: { object.size }, set: { scene.setSize(object.id, $0) }),
                        in: 0.3...2.5
                    )
                }
                HStack {
                    Button {
                        scene.resizeSelected(by: -0.2)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .help("Smaller (⌥⌘−)")
                    Button {
                        scene.resizeSelected(by: 0.2)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .help("Bigger (⌥⌘=)")
                    Spacer()
                }
                .controlSize(.small)
                Label(
                    fits
                        ? "Fits through: the tunnel is \(String(format: "%.1f", tunnelWidth)) wide at its narrowest"
                        : "Too big: the tunnel is only \(String(format: "%.1f", tunnelWidth)) wide at its narrowest",
                    systemImage: fits ? "checkmark.circle" : "exclamationmark.triangle"
                )
                .font(.caption2)
                .foregroundColor(fits ? .green : .orange)
                if !model.tunnelConnected {
                    Text("The tunnel is not connected yet, so it bounces back out of the mouth.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            inspectorSection("Object", systemImage: "cube") {
                HStack {
                    Button {
                        scene.duplicateSelected()
                    } label: {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                    .disabled(!scene.canAdd)
                    .help("Make a copy next to it (⌘D)")
                    Button(role: .destructive) {
                        scene.removeSelected()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .help("Delete it (⌘⌫)")
                }
                .controlSize(.small)
            }
        }
    }

    /// A titled, rounded group in the object inspector
    private func inspectorSection<Content: View>(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.bold())
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func coordinateField(_ label: String, color: Color, value: Double, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(label)
                .font(.subheadline.bold())
                .foregroundColor(color)
                .frame(width: 16)
            TextField(
                label,
                value: Binding(get: { value }, set: set),
                format: .number.precision(.fractionLength(2))
            )
            .textFieldStyle(.roundedBorder)
        }
    }

    /// Moves the selected object to a position computed from its current one
    private func move(to position: (SceneObject) -> SIMD3<Double>) {
        guard let object = scene.selected else { return }
        scene.setPosition(object.id, position(object))
    }
}

#Preview {
    TunnelContentView(model: AppModel())
}
