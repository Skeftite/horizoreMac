import SwiftUI
import Combine
import simd

// The objects that can be pushed through the wormhole. Everything that decides what happens to them
// (the width rule, falling through the mouth, the floor, the pit) lives in the shared C++ core
// (Horizore2OSes/Core); these types only show what the core says and pass actions to it.

/// Handle to the shared core. One per window; the objects, cameras and settings all live inside it.
final class CoreHandle {
    let pointer: OpaquePointer

    init() {
        pointer = hz_model_new()
    }

    deinit {
        hz_model_free(pointer)
    }
}

/// Reads a C string out of a fixed-size char array that C hands to Swift as a tuple
func coreString<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { raw in
        String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
    }
}

/// Runs a core function that writes text into a buffer (call it once for the length, once for the text)
func coreText(_ fill: (UnsafeMutablePointer<CChar>?, Int32) -> Int32) -> String {
    let needed = Int(fill(nil, 0))
    guard needed > 0 else { return "" }
    var buffer = [CChar](repeating: 0, count: needed + 1)
    _ = fill(&buffer, Int32(buffer.count))
    return String(cString: buffer)
}

enum ObjectKind: String, CaseIterable, Identifiable {
    case cube = "Cube"
    case sphere = "Sphere"
    case cylinder = "Cylinder"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .cube: return "cube"
        case .sphere: return "circle"
        case .cylinder: return "cylinder"
        }
    }

    /// The number the core uses for this kind
    var coreCode: Int32 {
        switch self {
        case .cube: return 0
        case .sphere: return 1
        case .cylinder: return 2
        }
    }
}

/// The pit in each world's ground under the wormhole, and where the wormhole's centre is (see
/// TunnelPit in the core)
struct TunnelPit: Equatable {
    /// How far the pit's tip is below the ground (0 = flat ground)
    var depth = 0.0
    /// Radius of the pit's base
    var spread = 3.75
    /// 0 is a round puddle, 1 a funnel with a pointed tip
    var pointedness = 1.0
    /// How much darker the pit's floor is (0...1)
    var shade = 0.0
    /// How far the wormhole's centre is below its usual place
    var drop = 0.0

    /// The wormhole's centre, in world coordinates
    var center: SIMD3<Double> { SIMD3(0, -drop, 0) }
}

struct SceneObject: Identifiable {
    let id: UUID
    var kind: ObjectKind
    var name: String
    var inOtherWorld = false
    /// Position in the coordinates of the world it is in (x right, y up, z toward the viewer at the
    /// start), measured from the wormhole's usual centre, 2 above the ground over the pit
    var position: SIMD3<Double>
    /// Half edge of the cube, radius of the sphere, radius and half height of the cylinder
    var size = 1.0

    /// Half extents of the bounding box
    var halfExtents: SIMD3<Double> {
        switch kind {
        case .cube: return SIMD3(repeating: size)
        case .sphere: return SIMD3(repeating: size)
        case .cylinder: return SIMD3(size * 0.7, size, size * 0.7)
        }
    }
}

/// The objects in both worlds plus the current selection. Shared by the controls panel, the POV
/// views (rendering, picking, gizmo) and the Preview (markers).
final class ObjectStore: ObservableObject {
    static let maxObjects = 8
    /// Floor height relative to the wormhole's usual centre (must match GROUND in the shader)
    static let floorLevel = -2.0

    private let core: CoreHandle
    @Published private(set) var objects: [SceneObject] = []
    @Published private(set) var selectedID: UUID?
    /// Bumped whenever something worth announcing happens (an object falls through, is too big...)
    @Published private(set) var eventCount = 0
    private(set) var lastEvent = ""
    /// The core numbers objects with its own ids; the views use a UUID for each of them
    private var uuids: [String: UUID] = [:]

    init(core: CoreHandle) {
        self.core = core
    }

    /// Narrowest open radius of the tunnel; an object whose centre gets closer than this falls in
    var throat: Double { hz_open_radius(core.pointer) }
    /// Whether the tunnel reaches the other world
    var connected: Bool { hz_tunnel_connected(core.pointer) != 0 }
    /// The pit in the ground and where the wormhole's centre is right now
    var pit: TunnelPit {
        var values = [Double](repeating: 0, count: 5)
        hz_pit(core.pointer, &values)
        return TunnelPit(depth: values[0], spread: values[1], pointedness: values[2], shade: values[3], drop: values[4])
    }

    var selected: SceneObject? { objects.first { $0.id == selectedID } }
    var canAdd: Bool { hz_object_can_add(core.pointer) != 0 }

    /// Re-reads everything from the core. Called after every action, and when the settings change
    /// (the throat and the pit are part of what the views show).
    func refresh() {
        var fresh: [SceneObject] = []
        for index in 0..<Int(hz_object_count(core.pointer)) {
            var o = HZObject()
            guard hz_object_get(core.pointer, Int32(index), &o) != 0 else { continue }
            let key = coreString(o.id)
            let id = uuids[key] ?? UUID()
            uuids[key] = id
            fresh.append(SceneObject(
                id: id, kind: ObjectKind.allCases[Int(o.kind)], name: coreString(o.name),
                inOtherWorld: o.inOtherWorld != 0, position: SIMD3(o.x, o.y, o.z), size: o.size
            ))
        }
        objects = fresh
        let selectedIndex = Int(hz_object_selected_index(core.pointer))
        let newSelection = selectedIndex >= 0 && selectedIndex < fresh.count ? fresh[selectedIndex].id : nil
        if selectedID != newSelection { selectedID = newSelection }
        let events = Int(hz_scene_event_count(core.pointer))
        if events != eventCount {
            lastEvent = String(cString: hz_scene_last_event(core.pointer))
            eventCount = events
        }
        objectWillChange.send()
    }

    private func index(of id: UUID) -> Int32? {
        objects.firstIndex { $0.id == id }.map { Int32($0) }
    }

    /// Creates an object in world A, beside the wormhole mouth at the same height
    func add(_ kind: ObjectKind) {
        hz_object_add(core.pointer, kind.coreCode)
        refresh()
    }

    func removeSelected() {
        hz_object_remove(core.pointer, hz_object_selected_index(core.pointer))
        refresh()
    }

    func remove(_ id: UUID) {
        guard let i = index(of: id) else { return }
        hz_object_remove(core.pointer, i)
        refresh()
    }

    func removeAll() {
        hz_object_remove_all(core.pointer)
        refresh()
    }

    func select(_ id: UUID?) {
        hz_object_select(core.pointer, id.flatMap(index(of:)) ?? -1)
        refresh()
    }

    /// Copies the selected object, a little to the side, and selects the copy
    func duplicateSelected() {
        hz_object_duplicate_selected(core.pointer)
        refresh()
    }

    /// Puts the selected object back where new objects start, in world A
    func resetSelected() {
        hz_object_reset_selected(core.pointer)
        refresh()
    }

    /// Pushes the selected object into the mouth along the line to the centre
    func sendSelectedThroughWormhole() {
        hz_object_send_selected_through(core.pointer)
        refresh()
    }

    func resizeSelected(by amount: Double) {
        hz_object_resize_selected(core.pointer, amount)
        refresh()
    }

    func setSize(_ id: UUID, _ size: Double) {
        guard let i = index(of: id) else { return }
        hz_object_set_size(core.pointer, i, size)
        refresh()
    }

    /// Puts an object at an exact position (typed in the controls). True if it fell through.
    @discardableResult
    func setPosition(_ id: UUID, _ position: SIMD3<Double>) -> Bool {
        guard let i = index(of: id) else { return false }
        let crossed = hz_object_set_position(core.pointer, i, position.x, position.y, position.z) != 0
        refresh()
        return crossed
    }

    /// Moves an object by `delta`. True if it fell through the wormhole.
    @discardableResult
    func translate(_ id: UUID, by delta: SIMD3<Double>) -> Bool {
        guard let i = index(of: id) else { return false }
        let crossed = hz_object_translate(core.pointer, i, delta.x, delta.y, delta.z) != 0
        refresh()
        return crossed
    }

    /// Width of the tunnel at its narrowest, and of an object (for the "fits through" line)
    var tunnelWidth: Double { hz_tunnel_width(core.pointer) }
    func width(of id: UUID) -> Double {
        index(of: id).map { hz_object_width(core.pointer, $0) } ?? 0
    }
}
