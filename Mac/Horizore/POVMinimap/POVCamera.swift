import SwiftUI
import Combine
import AppKit

// First-person camera of a POV view. Walking, orbiting, the light-bending projection, picking and the
// move gizmo are all done by the shared C++ core (Horizore2OSes/Core); this class asks the core and
// publishes the few values the views show (distance, world, crossings).

extension POVKey {
    /// The number the core uses for this key
    var coreCode: Int32 {
        switch self {
        case .forward: return Int32(HZ_KEY_FORWARD)
        case .back: return Int32(HZ_KEY_BACK)
        case .left: return Int32(HZ_KEY_LEFT)
        case .right: return Int32(HZ_KEY_RIGHT)
        case .up: return Int32(HZ_KEY_UP)
        case .down: return Int32(HZ_KEY_DOWN)
        }
    }
}

/// The three axes of the move gizmo. Named like Blender: Z is up, X is the red floor line and Y the
/// green one (which runs along the scene's z direction).
enum GizmoAxis: CaseIterable {
    case x, y, z

    var label: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .z: return "Z"
        }
    }

    var color: Color {
        switch self {
        case .x: return Color(red: 0.86, green: 0.22, blue: 0.28)
        case .y: return Color(red: 0.55, green: 0.80, blue: 0.22)
        case .z: return Color(red: 0.24, green: 0.55, blue: 0.95)
        }
    }
}

final class POVCamera: ObservableObject {
    static let fov = 60.0 * Double.pi / 180

    private let core: CoreHandle
    /// 0 = POV1 (starts in world A), 1 = POV2 (starts in world B)
    private let index: Int32

    @Published private(set) var distance = 12.0
    @Published private(set) var inOtherWorld = false
    /// How many times the camera has gone through the wormhole
    @Published private(set) var crossings = 0
    weak var view: NSView?
    /// Receives the camera's progress between the worlds for the Preview
    var explorer: ExplorerState?

    init(core: CoreHandle, index: Int32) {
        self.core = core
        self.index = index
        syncFromCore()
    }

    private var state: HZCameraState {
        var s = HZCameraState()
        hz_camera_get(core.pointer, index, &s)
        return s
    }

    var avatarIsBlack: Bool { state.avatarIsBlack != 0 }
    /// Signed distance from the throat: negative in the other world
    var signedDistance: Double { state.signedDistance }

    /// Copies the core's camera into what the views observe (only what changed, so views redraw only
    /// when they need to)
    func syncFromCore() {
        let s = state
        if distance != s.distance { distance = s.distance }
        let other = s.inOtherWorld != 0
        if inOtherWorld != other { inOtherWorld = other }
        if crossings != Int(s.crossings) { crossings = Int(s.crossings) }
        if let explorer {
            if explorer.signedDistance != s.signedDistance { explorer.signedDistance = s.signedDistance }
            if explorer.azimuth != s.azimuth { explorer.azimuth = s.azimuth }
        }
    }

    /// Reports the position to the Preview
    func publish() { syncFromCore() }

    func reset() {
        hz_camera_reset(core.pointer, index)
        syncFromCore()
    }

    /// Puts the camera at its start position in the chosen world, looking at the wormhole
    func jump(toOtherWorld other: Bool) {
        hz_camera_jump(core.pointer, index, other ? 1 : 0)
        syncFromCore()
    }

    /// Turns the view 180° in place
    func turnAround() {
        hz_camera_turn_around(core.pointer, index)
    }

    /// Right-drag: turn the head in place
    func look(dx: Double, dy: Double) {
        hz_camera_look(core.pointer, index, dx, dy)
    }

    /// Left-drag: swing the camera around the wormhole while looking at it
    func orbit(dx: Double, dy: Double) {
        hz_camera_orbit(core.pointer, index, dx, dy)
        syncFromCore()
    }

    func press(_ key: POVKey, down: Bool) {
        hz_camera_key(core.pointer, index, key.coreCode, down ? 1 : 0)
    }

    func releaseKeys() {
        hz_camera_release_keys(core.pointer, index)
    }

    /// The object under a pixel, if any, in either world (the core follows the light like the shader)
    func pick(at point: CGPoint, size: CGSize, objects: ObjectStore) -> UUID? {
        let i = Int(hz_camera_pick(core.pointer, index, Double(point.x), Double(point.y), Double(size.width), Double(size.height)))
        return i >= 0 && i < objects.objects.count ? objects.objects[i].id : nil
    }

    /// Screen segments of the three gizmo arrows of the selected object
    func gizmoSegments(for object: SceneObject, size: CGSize) -> [(axis: GizmoAxis, from: CGPoint, to: CGPoint)] {
        var out = [Double](repeating: 0, count: 15)
        let n = Int(hz_camera_gizmo(core.pointer, index, Double(size.width), Double(size.height), &out))
        return (0..<n).map { i in
            let o = i * 5
            return (GizmoAxis.allCases[Int(out[o])], CGPoint(x: out[o + 1], y: out[o + 2]), CGPoint(x: out[o + 3], y: out[o + 4]))
        }
    }

    /// Starts dragging a gizmo arrow of the selected object if the point is on one
    func beginGizmoDrag(at point: CGPoint, size: CGSize) -> Bool {
        hz_camera_gizmo_begin(core.pointer, index, Double(point.x), Double(point.y), Double(size.width), Double(size.height)) != 0
    }

    /// Moves the dragged object by a mouse movement (points, y down). The object keeps following the
    /// drag after it falls through the wormhole.
    func dragGizmo(mouseDelta: CGPoint, size: CGSize, objects: ObjectStore) {
        hz_camera_gizmo_drag(core.pointer, index, Double(mouseDelta.x), Double(mouseDelta.y), Double(size.width), Double(size.height))
        objects.refresh()
    }

    func endGizmoDrag() {
        hz_camera_gizmo_end(core.pointer, index)
    }

    /// Walks the camera for `dt` seconds with the keys held and fills in what the shader needs to draw
    /// this frame
    func renderInputs(dt: Double, width: Int, height: Int, uniforms: inout HZUniforms, objects: inout [HZGPUObject]) {
        objects.withUnsafeMutableBufferPointer { buffer in
            hz_render_inputs(core.pointer, index, dt, Int32(width), Int32(height), &uniforms, buffer.baseAddress)
        }
        syncFromCore()
    }

    /// Lets the Metal view receive key presses
    func focus() {
        guard let view, view.window?.firstResponder !== view else { return }
        view.window?.makeFirstResponder(view)
    }
}
