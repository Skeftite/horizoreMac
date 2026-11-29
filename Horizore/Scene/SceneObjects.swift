import SwiftUI
import Combine
import simd

// MARK: - Objects that can be pushed through the wormhole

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

    /// Index understood by the POV shader
    var shaderCode: Float {
        switch self {
        case .cube: return 0
        case .sphere: return 1
        case .cylinder: return 2
        }
    }
}

/// The pit in each world's ground under the wormhole, and where the wormhole's centre is. While the
/// tunnel grows the pit deepens and the centre sits at its tip; once connected, the opening appears
/// there and rises to its usual place (eye level, 2 above the ground) while the pit fills in.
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

    /// How far the ground is pushed down at a horizontal position (x, z). Matches `pitDepth` in the
    /// POV shader.
    func depth(atX x: Double, z: Double) -> Double {
        guard depth > 1e-4 else { return 0 }
        let k = 2 - pointedness
        return depth * exp(-pow((x * x + z * z).squareRoot() / spread, k))
    }
}

struct SceneObject: Identifiable {
    let id = UUID()
    var kind: ObjectKind
    var name: String
    var inOtherWorld = false
    /// Position in the coordinates of the world it is in (x right, y up, z toward the viewer at the
    /// start), measured from the wormhole's usual centre, 2 above the ground over the pit. The centre
    /// itself is lower while the tunnel is still opening (see `TunnelPit`).
    var position: SIMD3<Double>
    /// Half edge of the cube, radius of the sphere, radius and half height of the cylinder
    var size = 1.0

    /// Half extents of the bounding box, used for picking and for keeping objects above the floor
    var halfExtents: SIMD3<Double> {
        switch kind {
        case .cube: return SIMD3(repeating: size)
        case .sphere: return SIMD3(repeating: size)
        case .cylinder: return SIMD3(size * 0.7, size, size * 0.7)
        }
    }
}

/// The objects in both worlds plus the current selection. Shared by the controls panel, the POV
/// minimap (rendering, picking, gizmo) and the embedding minimap (markers).
final class ObjectStore: ObservableObject {
    static let maxObjects = 8
    /// Floor height relative to the wormhole's usual centre (must match GROUND in the shader)
    static let floorLevel = -2.0

    @Published var objects: [SceneObject] = []
    @Published var selectedID: UUID?
    /// Throat radius from the controls; an object whose centre gets closer than this falls in
    @Published var throat = 1.5
    /// Whether the tunnel reaches the other world (reach slider at 100). If not, the mouth is a closed
    /// pit and objects pushed into it bounce back out in their own world.
    @Published var connected = true
    /// The pit in the ground and where the wormhole's centre is right now
    @Published var pit = TunnelPit()

    /// Lowest an object of this kind can sit at a horizontal position: on the ground, or in the pit
    private func floor(for object: SceneObject, at p: SIMD3<Double>) -> Double {
        Self.floorLevel - pit.depth(atX: p.x, z: p.z) + object.halfExtents.y
    }

    /// Bumped whenever an object falls through the wormhole, so the window can announce it
    @Published var eventCount = 0
    /// Direction (from the wormhole centre) through which the last object crossed
    var lastCrossDirection = SIMD3<Double>(1, 0, 0)
    @Published var lastEvent = ""

    private var spawnCount = 0

    var selected: SceneObject? {
        objects.first { $0.id == selectedID }
    }

    var canAdd: Bool { objects.count < Self.maxObjects }

    /// Creates an object in world A, beside the wormhole mouth at the same height.
    func add(_ kind: ObjectKind) {
        guard canAdd else { return }
        spawnCount += 1
        let offsets: [Double] = [0, 3, -3]
        let y = offsets[(spawnCount - 1) % offsets.count]
        let object = SceneObject(
            kind: kind,
            name: "\(kind.rawValue) \(spawnCount)",
            position: SIMD3(4.5, y, 0)
        )
        objects.append(object)
        selectedID = object.id
    }

    func removeSelected() {
        guard let id = selectedID else { return }
        objects.removeAll { $0.id == id }
        selectedID = nil
    }

    func remove(_ id: UUID) {
        objects.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
    }

    func select(_ id: UUID?) {
        selectedID = id
    }

    /// Copies the selected object, a little to the side, and selects the copy.
    func duplicateSelected() {
        guard canAdd, let original = selected else { return }
        spawnCount += 1
        var copy = original
        copy = SceneObject(
            kind: original.kind,
            name: "\(original.kind.rawValue) \(spawnCount)",
            inOtherWorld: original.inOtherWorld,
            position: original.position + SIMD3(0, 0, original.size * 2.6),
            size: original.size
        )
        objects.append(copy)
        selectedID = copy.id
        // Same rules as any other move (keeps it above the floor and out of the throat)
        setPosition(copy.id, copy.position)
    }

    /// Puts the selected object back where new objects start, in world A.
    func resetSelected() {
        guard let object = selected, let index = objects.firstIndex(where: { $0.id == object.id }) else { return }
        objects[index].inOtherWorld = false
        objects[index].position = SIMD3(4.5, 0, 0)
    }

    /// Pushes the selected object into the mouth along the line to the centre, so it comes out in the other world.
    func sendSelectedThroughWormhole() {
        guard let object = selected else { return }
        let offset = object.position - pit.center
        let length = simd_length(offset)
        let direction = length > 1e-6 ? offset / length : SIMD3(1, 0, 0)
        setPosition(object.id, pit.center + direction * (throat * 0.5))
    }

    func resizeSelected(by amount: Double) {
        guard let object = selected else { return }
        setSize(object.id, min(max(object.size + amount, 0.3), 2.5))
    }

    func removeAll() {
        objects.removeAll()
        selectedID = nil
    }

    /// Replaces all objects with ones loaded from a project file
    func load(_ loaded: [SceneObject]) {
        objects = loaded
        selectedID = nil
        // New objects continue the numbering after the loaded ones
        spawnCount = loaded.count
    }

    /// Moves an object by `delta` (a drag along a gizmo axis). Returns true when it fell through the
    /// wormhole and now lives in the other world.
    @discardableResult
    func translate(_ id: UUID, by delta: SIMD3<Double>) -> Bool {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return false }
        return place(index: index, at: objects[index].position + delta)
    }

    /// Puts an object at an exact position (typed in the controls).
    @discardableResult
    func setPosition(_ id: UUID, _ position: SIMD3<Double>) -> Bool {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return false }
        return place(index: index, at: position)
    }

    func setSize(_ id: UUID, _ size: Double) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        objects[index].size = size
        // Keep the object above the floor after growing
        objects[index].position.y = max(objects[index].position.y, floor(for: objects[index], at: objects[index].position))
    }

    private func place(index: Int, at target: SIMD3<Double>) -> Bool {
        var p = target
        // Distances and directions are measured from the wormhole's current centre
        let center = pit.center
        let r = simd_length(p - center)
        let old = objects[index].position - center
        let direction = r > 1e-6 ? (p - center) / r : (simd_length(old) > 1e-6 ? simd_normalize(old) : SIMD3(1, 0, 0))
        var crossed = false
        // How far the object reaches sideways from its centre. It fits through only if its width (twice
        // that) is at most the tunnel's width at its narrowest point (twice the open throat radius).
        let extent = max(objects[index].halfExtents.x, objects[index].halfExtents.z)
        if extent > throat && r < throat + extent {
            // Too big for the opening: it stops against the mouth instead of passing through (or
            // overlapping it). Announce it once, not on every step of the drag.
            p = center + direction * (throat + extent)
            if simd_length(old) > throat + extent + 1e-3 {
                eventCount += 1
                lastEvent = "\(objects[index].name) is \(String(format: "%.1f", 2 * extent)) wide, but the tunnel is only \(String(format: "%.1f", 2 * throat)) wide at its narrowest. Make it smaller or widen the Radius."
            }
        } else if r < throat && !connected {
            // The tunnel does not reach the other world: back out of the mouth, same world
            p = center + direction * (2 * throat - r)
            eventCount += 1
            lastEvent = "\(objects[index].name) bounced back: the tunnel does not reach world \(objects[index].inOtherWorld ? "A" : "B") yet"
        } else if r < throat {
            // Inside the mouth: the object goes through and comes out of the other world's mouth,
            // continuing outward in the same direction. It comes out with its whole body clear of the
            // mouth, so a small drag back does not send it straight through again (that flickered).
            p = center + direction * max(2 * throat - r, throat + extent)
            lastCrossDirection = direction
            objects[index].inOtherWorld.toggle()
            crossed = true
            eventCount += 1
            lastEvent = "\(objects[index].name) went through the wormhole into world \(objects[index].inOtherWorld ? "B" : "A")"
        }
        p.y = max(p.y, floor(for: objects[index], at: p))
        objects[index].position = p
        return crossed
    }
}
