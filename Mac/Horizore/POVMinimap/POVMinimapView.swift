import SwiftUI
import Combine
import MetalKit
import simd

// MARK: - POV minimap: Minimap 1 (POV1) and Minimap 2 (POV2)
// A GPU ray-traced wormhole seen by a first-person camera. Every pixel shoots a light ray that is
// integrated through the wormhole geometry  ds² = dl² + r(l)² dΩ²  (r(l) comes from the shape /
// sharpness / length / radius controls). World A is a forest and world B a rocky desert.
//
// Controls: left-drag orbits the wormhole, right-drag looks around, W/S move forward/back,
// A/D strafe, E/Q fly up/down, double-click resets.
// Walk into the wormhole to arrive in the other world, then turn around to see it behind you.

enum POVKey {
    case forward, back, left, right, up, down

    init?(keyCode: UInt16) {
        switch keyCode {
        case 13: self = .forward   // W
        case 0: self = .left       // A
        case 1: self = .back       // S
        case 2: self = .right      // D
        case 14: self = .up        // E
        case 12: self = .down      // Q
        default: return nil
        }
    }
}

/// Move gizmo (three arrows) of the selected object, drawn on top of the Metal view. The renderer
/// updates it inside the same draw call that renders the picture, so the arrows never lag behind
/// the camera.
private final class POVGizmoView: NSView {
    var segments: [(axis: GizmoAxis, from: CGPoint, to: CGPoint)] = [] {
        didSet {
            guard !segments.isEmpty || !oldValue.isEmpty else { return }
            needsDisplay = true
            displayIfNeeded()
        }
    }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let origin = segments.first?.from else { return }
        for segment in segments {
            let color = NSColor(segment.axis.color)
            color.setStroke()
            color.setFill()

            let shaft = NSBezierPath()
            shaft.lineWidth = 2.5
            shaft.move(to: segment.from)
            shaft.line(to: segment.to)
            shaft.stroke()

            // Arrow head
            let dx = segment.to.x - segment.from.x
            let dy = segment.to.y - segment.from.y
            let length = max(hypot(dx, dy), 1)
            let ux = dx / length, uy = dy / length
            let head: CGFloat = 11
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: segment.to.x + ux * head * 0.6, y: segment.to.y + uy * head * 0.6))
            arrow.line(to: CGPoint(x: segment.to.x - ux * head * 0.4 - uy * head * 0.45, y: segment.to.y - uy * head * 0.4 + ux * head * 0.45))
            arrow.line(to: CGPoint(x: segment.to.x - ux * head * 0.4 + uy * head * 0.45, y: segment.to.y - uy * head * 0.4 - ux * head * 0.45))
            arrow.close()
            arrow.fill()

            let text = NSAttributedString(string: segment.axis.label, attributes: [
                .font: NSFont.systemFont(ofSize: 9, weight: .bold),
                .foregroundColor: color
            ])
            let textSize = text.size()
            text.draw(at: CGPoint(x: segment.to.x + ux * 20 - textSize.width / 2,
                                  y: segment.to.y + uy * 20 - textSize.height / 2))
        }
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: origin.x - 3, y: origin.y - 3, width: 6, height: 6)).fill()
    }
}

/// MTKView that reports W/A/S/D presses and mouse drags to the camera, and drives the object gizmo.
private final class POVKeyView: MTKView {
    var camera: POVCamera?
    var objects: ObjectStore?

    private var draggingGizmo = false
    private var orbiting = false
    private var didDrag = false

    override var acceptsFirstResponder: Bool { true }

    private var interactive: Bool { camera != nil }

    private func topLeft(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: bounds.height - p.y)
    }

    override func mouseDown(with event: NSEvent) {
        guard interactive, let camera else { return }
        camera.focus()
        if event.clickCount == 2 {
            camera.reset()
            return
        }
        draggingGizmo = false
        didDrag = false
        orbiting = true
        // Grabbing a gizmo arrow of the selected object starts moving it instead of orbiting
        if camera.beginGizmoDrag(at: topLeft(event), size: bounds.size) {
            draggingGizmo = true
            orbiting = false
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard interactive, let camera else { return }
        didDrag = true
        if draggingGizmo, let objects {
            // Keeps going even after the object falls through into the other world
            camera.dragGizmo(mouseDelta: CGPoint(x: event.deltaX, y: event.deltaY), size: bounds.size, objects: objects)
        } else if orbiting {
            camera.orbit(dx: Double(event.deltaX), dy: Double(event.deltaY))
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            if draggingGizmo { camera?.endGizmoDrag() }
            draggingGizmo = false
        }
        guard interactive, let camera, let objects, orbiting, !didDrag else { return }
        // A plain click selects the object under the pointer (or clears the selection)
        objects.select(camera.pick(at: topLeft(event), size: bounds.size, objects: objects))
    }

    override func rightMouseDown(with event: NSEvent) {
        guard interactive else { return }
        camera?.focus()
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard interactive else { return }
        camera?.look(dx: Double(event.deltaX), dy: Double(event.deltaY))
    }

    override func keyDown(with event: NSEvent) {
        guard interactive else { return }
        if let key = POVKey(keyCode: event.keyCode) {
            camera?.press(key, down: true)
        } else {
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        guard interactive else { return }
        if let key = POVKey(keyCode: event.keyCode) {
            camera?.press(key, down: false)
        } else {
            super.keyUp(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        camera?.releaseKeys()
        return super.resignFirstResponder()
    }
}

private let povShaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float resX;
    float resY;
    float erX, erY, erZ;      // direction from the wormhole centre to the camera
    float fwdX, fwdY, fwdZ;   // camera look direction (coordinates of the camera's own world)
    float throat;   // b: areal radius of the throat
    float flat;     // length of the constant-radius section of the throat
    float sharp;    // profile sharpness 0...1
    int   shape;    // 0 hourglass, 1 flared funnel, 2 exponential, 3 cylindrical
    float camPos;   // signed camera position along l: > 0 in our world, < 0 in the other world
    float time;
    float fov;      // vertical field of view (radians)
    int   objectCount;
    float avatarDark;   // not used by the shader (kept so the layout matches POVUniforms)
    float connected;    // 1 when the tunnel reaches the other world, 0 when its end is closed
    float pitDepth;     // how far the tip of the pit under the wormhole is below the ground
    float pitSpread;    // radius of the pit's base
    float pitK;         // pit profile exponent: 2 a round puddle, 1 a pointed funnel
    float pitShade;     // how much darker the pit's floor is
    float drop;         // how far the wormhole's centre is below its usual place (eye level)
    float tunnel;       // how much of a tunnel there is: 0 at length 0 (worlds glued directly), 1 from 4 up
};

struct GPUObject {
    float4 posSize;   // xyz = centre, w = size
    float4 info;      // x = kind (0 cube, 1 sphere, 2 cylinder), y = world (0 = A, 1 = B), z = selected
};

struct VOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VOut povVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = p * 2.0 - 1.0;
    return o;
}

// MARK: Wormhole geometry

// r = b at the throat, r' = 0 there, r' -> 1 within a few widths `w` (r ≈ d + b - w far away).
float flare(float d, float b, float w, constant Uniforms &u) {
    w = max(w * u.tunnel, 0.02);
    return b + d - w * (1.0 - exp(-d / w));
}

// Areal radius r as a function of the proper distance l from the throat (symmetric in l).
float rad(float l, constant Uniforms &u) {
    float b = u.throat;
    float d = max(fabs(l) - u.flat, 0.0);
    // Sharpness matches the Preview: it is how abruptly the throat turns into the flat world around
    // it. 0 is very smooth (a wide, gradual flare), 1 very sharp (the tube meets the world at a corner).
    // With no tunnel (length 0) every profile becomes r = b + |l|: the worlds are glued directly at
    // the throat, so light goes straight through (no bending, no rings, no image of yourself).
    switch (u.shape) {
    case 0:
        return flare(d, b, b * mix(2.0, 0.08, u.sharp), u);
    case 1: {
        // p = 2 is the smooth Ellis profile, p = 1 a cone with a sharp kink at the throat
        float p = mix(1.0, mix(2.0, 1.0, u.sharp), u.tunnel);
        return pow(pow(b, p) + pow(d, p), 1.0 / p);
    }
    case 2:
        // Stays smooth for longer, then turns sharp quickly near 1
        return flare(d, b, b * mix(2.0, 0.08, u.sharp * (2.0 - u.sharp)), u);
    default:
        return flare(d, b, b * mix(1.5, 0.08, u.sharp), u);
    }
}

float drad(float l, constant Uniforms &u) {
    const float e = 0.01;
    return (rad(l + e, u) - rad(l - e, u)) / (2.0 * e);
}

// MARK: Template worlds
// World A is a forest (grass, round trees, a clearing around the wormhole) and world B a rocky desert
// (rolling dunes, jagged mountains far away, hazy sky). Both are real 3D scenes traced along the
// straight part of each light ray, so the wormhole lenses them with correct parallax.

constant float GROUND = -2.0;   // ground height relative to the wormhole centre (eye level is 0)

float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float2 hash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash12(i), hash12(i + float2(1, 0)), w.x),
               mix(hash12(i + float2(0, 1)), hash12(i + float2(1, 1)), w.x), w.y);
}

float fbm(float2 p) {
    float sum = 0.0, amp = 0.5;
    for (int i = 0; i < 4; i++) { sum += amp * vnoise(p); p = p * 2.03 + 17.1; amp *= 0.5; }
    return sum;
}

// Direction toward the sun: high in the forest, lower and warmer in the desert
float3 sunDir(bool desert) {
    return desert ? normalize(float3(-0.5, 0.45, -0.7)) : normalize(float3(0.4, 0.8, 0.45));
}

float3 sunColor(bool desert) {
    return desert ? float3(1.0, 0.86, 0.68) : float3(1.0, 0.97, 0.90);
}

float3 skyHorizon(bool desert) {
    return desert ? float3(0.80, 0.68, 0.56) : float3(0.88, 0.92, 0.95);
}

float3 skyZenith(bool desert) {
    return desert ? float3(0.58, 0.47, 0.38) : float3(0.40, 0.62, 0.90);
}

// The ground seen from afar
float3 hazyGround(bool desert) {
    return desert ? float3(0.66, 0.52, 0.40) : float3(0.30, 0.48, 0.22);
}

// Average colour of a whole world (half sky, half ground)
float3 worldAverage(bool desert) {
    return 0.5 * (mix(skyHorizon(desert), skyZenith(desert), 0.4) + hazyGround(desert));
}

float3 backdrop(float3 d, bool desert) {
    float k = pow(clamp(d.y, 0.0, 1.0), 0.5);
    float3 col = mix(skyHorizon(desert), skyZenith(desert), k);
    if (!desert && d.y > 0.02) {
        // Soft white clouds in the forest sky
        float2 q = d.xz / (d.y + 0.15) * 1.6;
        float c = smoothstep(0.55, 0.85, fbm(q));
        col = mix(col, float3(0.97), c * 0.8 * smoothstep(0.02, 0.2, d.y));
    }
    float s = max(dot(d, sunDir(desert)), 0.0);
    col += sunColor(desert) * (pow(s, 10.0) * (desert ? 0.30 : 0.20) + smoothstep(0.9993, 0.9997, s));
    if (d.y < 0.0) col = mix(col, hazyGround(desert), smoothstep(0.0, -0.05, d.y));
    return min(col, float3(1.0));
}

// Distance haze toward the horizon colour
float3 haze(float3 col, float t, float3 d, bool desert) {
    float3 horizon = backdrop(normalize(float3(d.x, 0.0, d.z)), desert);
    return mix(horizon, col, exp(-t / (desert ? 140.0 : 110.0)));
}

// MARK: Pit under the wormhole
// While the tunnel grows there is no hole and no sphere, only a dent in each world's ground under
// the wormhole, like the blue puddle and peak of the Preview: a shallow, soft puddle at first that
// deepens into a pointed funnel (wide flat base, concave sides). When the tunnel connects, the
// opening appears at the pit's tip and rises to eye level while the pit fills in (see TunnelPit).

// How far the ground is pushed down at horizontal position p (matches TunnelPit.depth(atX:z:))
float pitDepth(float2 p, constant Uniforms &u) {
    if (u.pitDepth < 1e-4) return 0.0;
    return u.pitDepth * exp(-pow(length(p) / u.pitSpread, u.pitK));
}

// Soft darkening of the pit's floor (the shaded dimple), 0 outside it
float pitShadow(float2 p, constant Uniforms &u) {
    float x = length(p) / u.pitSpread;
    return u.pitShade * exp(-1.2 * x * x);
}

// MARK: Forest

constant float TREE_CELL = 8.0;      // one tree at most per cell
constant float CLEARING = 14.0;      // no trees this close to the wormhole

// The tree of a cell, if any: trunk base position, trunk height and canopy radius
bool treeInCell(float2 cell, thread float2 &pos, thread float &height, thread float &radius) {
    float2 h = hash22(cell);
    pos = (cell + 0.35 + 0.30 * h) * TREE_CELL;   // keeps the canopy inside the cell
    height = 2.2 + 1.6 * hash12(cell + 7.3);
    radius = 1.9 + 0.7 * hash12(cell + 3.1);
    return hash12(cell + 11.7) > 0.30 && length(pos) > CLEARING;
}

float3 canopyCentre(float2 pos, float height, float radius) {
    return float3(pos.x, GROUND + height + radius * 0.55, pos.y);
}

// Nearest tree hit by the ray, walking the grid of cells it crosses (2D DDA)
float hitTrees(float3 o, float3 d, float tMax, thread float3 &n, thread bool &leaf, thread float3 &hitPos) {
    float2 dir = d.xz;
    float len = length(dir);
    if (len < 1e-5) return -1.0;
    float2 cell = floor(o.xz / TREE_CELL);
    float2 stepDir = sign(dir);
    float2 safe = select(dir, float2(1e-6), fabs(dir) < 1e-6);
    float2 tDelta = fabs(TREE_CELL / safe);
    float2 next = (cell + max(stepDir, 0.0)) * TREE_CELL;
    float2 tNext = (next - o.xz) / safe;
    float t = 0.0;
    for (int i = 0; i < 48 && t < tMax; i++) {
        float2 pos; float height; float radius;
        if (treeInCell(cell, pos, height, radius)) {
            float best = 1e9;
            float3 nn;
            // Canopy: a sphere
            float3 c = canopyCentre(pos, height, radius);
            float3 oc = o - c;
            float b = dot(oc, d);
            float disc = b * b - (dot(oc, oc) - radius * radius);
            if (disc > 0.0) {
                float tc = -b - sqrt(disc);
                if (tc > 0.0) { best = tc; nn = normalize(oc + d * tc); leaf = true; }
            }
            // Trunk: a vertical cylinder from the ground to the canopy
            float trunkR = 0.28;
            float2 q = o.xz - pos;
            float a = dot(d.xz, d.xz);
            float bb = dot(q, d.xz);
            float cc = dot(q, q) - trunkR * trunkR;
            float disc2 = bb * bb - a * cc;
            if (disc2 > 0.0) {
                float tt = (-bb - sqrt(disc2)) / a;
                float y = o.y + d.y * tt;
                if (tt > 0.0 && tt < best && y > GROUND && y < GROUND + height + radius * 0.3) {
                    best = tt;
                    float2 h2 = q + d.xz * tt;
                    nn = normalize(float3(h2.x, 0.0, h2.y));
                    leaf = false;
                }
            }
            if (best < tMax) { n = nn; hitPos = o + d * best; return best; }
        }
        // Step to the next cell
        if (tNext.x < tNext.y) { t = tNext.x; tNext.x += tDelta.x; cell.x += stepDir.x; }
        else { t = tNext.y; tNext.y += tDelta.y; cell.y += stepDir.y; }
        // Above every tree and climbing: nothing more to hit
        if (d.y > 0.0 && o.y + d.y * t > GROUND + 9.0) break;
    }
    return -1.0;
}

// Is a ground point in the shadow of a canopy? (checks the tree the sun ray passes through)
float treeShadow(float2 p) {
    float3 s = sunDir(false);
    float lift = 4.5;   // typical canopy height above the ground
    float2 q = p + s.xz / s.y * lift;
    float2 pos; float height; float radius;
    if (!treeInCell(floor(q / TREE_CELL), pos, height, radius)) return 0.0;
    float2 c = pos - s.xz / s.y * (height + radius * 0.55 - lift);
    return 1.0 - smoothstep(radius * 0.7, radius * 1.05, length(q - c));
}

// `hit` tells whether trees or ground were hit before tMax (otherwise the sky is returned)
float3 forestShade(float3 o, float3 d, float tMax, constant Uniforms &u, thread bool &hit) {
    hit = true;
    float tFloor = d.y < -1e-4 ? (GROUND - o.y) / d.y : -1.0;
    if (o.y < GROUND && d.y < -1e-4) tFloor = fabs(tFloor);

    // The pit under the wormhole: follow the ray down to its sloping floor. Light that came through
    // an opening still deep in the pit starts below the flat ground, so it is followed from there.
    float3 gn = float3(0.0, 1.0, 0.0);
    if (u.pitDepth > 1e-4) {
        float t = o.y < GROUND ? 0.0 : tFloor;
        float tPit = -1.0;
        if (t >= 0.0) {
            for (int i = 0; i < 96 && t < tMax; i++) {
                float3 q = o + d * t;
                float dh = q.y - (GROUND - pitDepth(q.xz, u));
                if (dh < 0.002) { tPit = t; break; }
                if (d.y >= 0.0 && q.y > GROUND) break;   // climbed out of the pit
                t += max(0.5 * dh, 0.01);
            }
        }
        tFloor = tPit;
        if (tPit > 0.0) {
            float3 p = o + d * tPit;
            const float e = 0.05;
            gn = normalize(float3(pitDepth(p.xz + float2(e, 0), u) - pitDepth(p.xz - float2(e, 0), u), 2.0 * e,
                                  pitDepth(p.xz + float2(0, e), u) - pitDepth(p.xz - float2(0, e), u)));
        }
    }
    float limit = tFloor > 0.0 ? min(tFloor, tMax) : tMax;

    float3 n; bool leaf = false; float3 hp;
    float tTree = hitTrees(o, d, min(limit, 220.0), n, leaf, hp);
    float3 s = sunDir(false);
    if (tTree > 0.0) {
        float3 col;
        if (leaf) {
            // Bumpy foliage: noise on the normal and on the colour
            float bump = fbm(hp.xz * 1.3 + hp.y * 0.9);
            n = normalize(n + 0.35 * float3(bump - 0.5, 0.0, fbm(hp.zy * 1.3) - 0.5));
            float3 green = mix(float3(0.13, 0.36, 0.12), float3(0.30, 0.58, 0.20), bump);
            col = green * (0.45 + 0.75 * max(dot(n, s), 0.0)) + 0.06 * float3(0.6, 0.8, 1.0) * (0.5 + 0.5 * n.y);
        } else {
            col = float3(0.36, 0.25, 0.16) * (0.5 + 0.6 * max(dot(n, s), 0.0));
        }
        return haze(col, tTree, d, false);
    }
    if (tFloor <= 0.0 || tFloor > tMax) { hit = false; return backdrop(d, false); }

    float tGround = tFloor;
    float3 p = o + d * tFloor;
    float g = fbm(p.xz * 0.35);
    float3 grass = mix(float3(0.28, 0.52, 0.18), float3(0.40, 0.66, 0.24), g);
    grass *= 0.85 + 0.15 * vnoise(p.xz * 3.0);
    grass *= 1.0 - 0.45 * treeShadow(p.xz);
    grass *= 1.0 - pitShadow(p.xz, u);
    return haze(grass * max(0.75 + 0.35 * dot(gn, s), 0.3), tGround, d, false);
}

// MARK: Desert

// Terrain height: rolling dunes, flattened near the wormhole, rising into jagged mountains far out
float desertHeight(float2 p, constant Uniforms &u) {
    float r = length(p);
    float dunes = (fbm(p * 0.045) - 0.5) * 3.0 + 0.35 * sin(p.x * 0.21 + 2.0 * fbm(p * 0.03));
    dunes *= smoothstep(5.0, 16.0, r);
    float ridge = 1.0 - fabs(2.0 * fbm(p * 0.022) - 1.0);
    float mountains = smoothstep(60.0, 120.0, r) * ridge * ridge * 42.0;
    return GROUND + dunes + mountains - pitDepth(p, u);
}

// `hit` tells whether the terrain was hit before tMax (otherwise the sky is returned)
float3 desertShade(float3 o, float3 d, float tMax, constant Uniforms &u, thread bool &hit) {
    float t = 0.05;
    hit = false;
    float tEnd = min(tMax, 420.0);
    for (int i = 0; i < 140 && t < tEnd; i++) {
        float3 p = o + d * t;
        float dh = p.y - desertHeight(p.xz, u);
        if (dh < 0.002 * t) { hit = true; break; }
        t += max(0.45 * dh, 0.03 + 0.004 * t);
        if (d.y > 0.0 && p.y > GROUND + 50.0) break;   // above the highest peak and climbing
    }
    if (!hit) return backdrop(d, true);

    float3 p = o + d * t;
    float e = 0.08 + 0.002 * t;
    float3 n = normalize(float3(desertHeight(p.xz - float2(e, 0), u) - desertHeight(p.xz + float2(e, 0), u), 2.0 * e,
                                desertHeight(p.xz - float2(0, e), u) - desertHeight(p.xz + float2(0, e), u)));
    // Small wind ripples in the sand, fading with distance
    float ripple = sin(p.x * 2.2 + p.z * 0.7 + 3.0 * vnoise(p.xz * 0.5)) * exp(-t / 25.0);
    n = normalize(n + float3(0.12 * ripple, 0.0, 0.04 * ripple));
    float3 s = sunDir(true);
    // Steep slopes of the mountains are bare rock
    float rock = (1.0 - smoothstep(0.6, 0.85, n.y)) * smoothstep(50.0, 90.0, length(p.xz));
    float3 sand = mix(float3(0.78, 0.60, 0.44), float3(0.66, 0.50, 0.38), fbm(p.xz * 0.15));
    sand = mix(sand, float3(0.55, 0.43, 0.35), rock);
    float3 col = sand * (0.35 + 0.80 * max(dot(n, s), 0.0)) + 0.08 * skyHorizon(true) * (0.5 + 0.5 * n.y);
    col *= 1.0 - pitShadow(p.xz, u);
    return haze(col, t, d, true);
}

// Ray / axis-aligned box; returns the entry distance (or -1) and the surface normal
float hitBox(float3 o, float3 d, float3 c, float3 h, thread float3 &n) {
    float3 safeD = select(d, float3(1e-6), fabs(d) < 1e-6);
    float3 inv = 1.0 / safeD;
    float3 t0 = (c - h - o) * inv;
    float3 t1 = (c + h - o) * inv;
    float3 tmin = min(t0, t1);
    float3 tmax = max(t0, t1);
    float tn = max(max(tmin.x, tmin.y), tmin.z);
    float tf = min(min(tmax.x, tmax.y), tmax.z);
    if (tn < 0.0 || tn > tf) return -1.0;
    n = -sign(safeD) * step(tmin.yzx, tmin.xyz) * step(tmin.zxy, tmin.xyz);
    return tn;
}

float hitSphere(float3 o, float3 d, float3 c, float r, thread float3 &n) {
    float3 oc = o - c;
    float b = dot(oc, d);
    float disc = b * b - (dot(oc, oc) - r * r);
    if (disc < 0.0) return -1.0;
    float t = -b - sqrt(disc);
    if (t < 0.0) return -1.0;
    n = normalize(oc + d * t);
    return t;
}

// Vertical cylinder with radius r and half height hh
float hitCylinder(float3 o, float3 d, float3 c, float r, float hh, thread float3 &n) {
    float best = -1.0;
    float2 oc = o.xz - c.xz;
    float a = dot(d.xz, d.xz);
    if (a > 1e-8) {
        float b = dot(oc, d.xz);
        float cc = dot(oc, oc) - r * r;
        float disc = b * b - a * cc;
        if (disc >= 0.0) {
            float t = (-b - sqrt(disc)) / a;
            float y = o.y + d.y * t - c.y;
            if (t > 0.0 && fabs(y) <= hh) {
                best = t;
                float3 p = o + d * t;
                n = normalize(float3(p.x - c.x, 0.0, p.z - c.z));
            }
        }
    }
    if (fabs(d.y) > 1e-6) {
        for (int s = -1; s <= 1; s += 2) {
            float t = (c.y + float(s) * hh - o.y) / d.y;
            if (t > 0.0 && (best < 0.0 || t < best)) {
                float2 q = o.xz + d.xz * t - c.xz;
                if (dot(q, q) <= r * r) {
                    best = t;
                    n = float3(0.0, float(s), 0.0);
                }
            }
        }
    }
    return best;
}

// Objects: lit by the world's sun and sky, orange highlight when selected
float3 solidShade(float3 n, float3 d, bool desert, bool selected) {
    float diffuse = max(dot(n, sunDir(desert)), 0.0);
    float sky = 0.5 + 0.5 * n.y;
    float facing = max(dot(n, -d), 0.0);
    float3 material = desert ? float3(0.82, 0.78, 0.74) : float3(0.80, 0.82, 0.86);
    float3 ambient = mix(hazyGround(desert) * 0.4, skyHorizon(desert) * 0.5, sky);
    float3 col = material * (ambient + sunColor(desert) * diffuse * 0.85) + pow(1.0 - facing, 3.0) * 0.08;
    if (selected) {
        col = mix(col, float3(1.0, 0.62, 0.15), 0.18 + 0.6 * smoothstep(0.5, 0.8, 1.0 - facing));
    }
    return col;
}

// Nearest object of one world hit by the ray o + t d with tMin < t < tMax; returns t, or 1e9 if none
float hitObjects(float3 o, float3 d, float tMin, float tMax, bool otherWorld, constant Uniforms &u,
                 constant GPUObject *objs, thread int &hit, thread float3 &hitNormal) {
    float best = 1e9;
    hit = -1;
    for (int i = 0; i < u.objectCount; i++) {
        if ((objs[i].info.y > 0.5) != otherWorld) continue;
        float3 c = objs[i].posSize.xyz;
        float s = objs[i].posSize.w;
        int kind = int(objs[i].info.x + 0.5);
        float3 n = float3(0.0);
        float t;
        if (kind == 0) t = hitBox(o, d, c, float3(s), n);
        else if (kind == 1) t = hitSphere(o, d, c, s, n);
        else t = hitCylinder(o, d, c, s * 0.7, s, n);
        if (t > tMin && t < tMax && t < best) { best = t; hit = i; hitNormal = n; }
    }
    return best;
}

// The world seen along the straight line o + t d. Objects only count from `tObjMin` on: closer to
// the wormhole than that, the light was still bending and traceRay already looked for them along the
// real (curved) path.
float3 envWorld(float3 o, float3 d, bool otherWorld, float tObjMin, constant Uniforms &u, constant GPUObject *objs) {
    bool desert = otherWorld;

    // Objects that live in this world, in front of the scenery
    int hit = -1;
    float3 hitNormal = float3(0.0);
    float best = hitObjects(o, d, tObjMin, 1e9, otherWorld, u, objs, hit, hitNormal);
    float tMax = hit >= 0 ? best : 1e9;
    bool sceneHit = false;
    float3 scene = desert ? desertShade(o, d, tMax, u, sceneHit) : forestShade(o, d, tMax, u, sceneHit);
    // Scenery only counts up to the object, so if it was hit it is in front of the object
    if (hit >= 0 && !sceneHit) return solidShade(hitNormal, d, desert, objs[hit].info.z > 0.5);
    return scene;
}

// The part of an object that is inside the throat's sphere (|x - centre| < b) belongs to no ray of its own
// world: the path never gets closer to the centre than b. It comes out of the other mouth instead,
// mirrored through the sphere (r -> 2b - r), the same map the object rule uses when something goes
// through, so the two parts join at the mouth. `q` is a point of the path (centred on the wormhole, in
// the world the path is in); it is inside such a part if its mirror image is inside an object of
// `ghostWorld`. Returns that object's index (or -1) and its surface normal carried over to the path's space.
int ghostAt(float3 q, bool ghostWorld, constant Uniforms &u, constant GPUObject *objs, thread float3 &normal) {
    float r = length(q);
    if (r <= u.throat || r >= 2.0 * u.throat) return -1;
    float3 radial = q / r;
    float rho = 2.0 * u.throat - r;                                 // radius of the mirror image
    float3 w = radial * rho - float3(0.0, u.drop, 0.0);            // ... in world coordinates
    for (int i = 0; i < u.objectCount; i++) {
        if ((objs[i].info.y > 0.5) != ghostWorld) continue;
        float3 c = objs[i].posSize.xyz;
        float s = objs[i].posSize.w;
        int kind = int(objs[i].info.x + 0.5);
        float3 m = w - c;
        float3 n;
        bool inside;
        if (kind == 0) {
            float3 a = fabs(m);
            inside = max(a.x, max(a.y, a.z)) <= s;
            // The face the point is closest to leaving through
            n = (a.x >= a.y && a.x >= a.z) ? float3(m.x >= 0.0 ? 1.0 : -1.0, 0.0, 0.0)
              : (a.y >= a.z ? float3(0.0, m.y >= 0.0 ? 1.0 : -1.0, 0.0) : float3(0.0, 0.0, m.z >= 0.0 ? 1.0 : -1.0));
        } else if (kind == 1) {
            inside = length(m) <= s;
            n = normalize(m + float3(1e-5, 0.0, 0.0));
        } else {
            float cr = s * 0.7;
            float2 xz = m.xz;
            inside = fabs(m.y) <= s && dot(xz, xz) <= cr * cr;
            n = (cr - length(xz) < s - fabs(m.y)) ? normalize(float3(xz.x + 1e-5, 0.0, xz.y))
                                                  : float3(0.0, m.y >= 0.0 ? 1.0 : -1.0, 0.0);
        }
        if (!inside) continue;
        // The mirror turns the radial direction around and stretches the sideways ones by r / rho, so
        // normals (which transform the other way round) flip radially and shrink sideways
        float nr = dot(n, radial);
        float3 mapped = -nr * radial + (n - nr * radial) * (rho / r);
        normal = normalize(mapped + float3(1e-6, 0.0, 0.0));
        return i;
    }
    return -1;
}

// MARK: Ray tracing

// Integrates the null geodesic in (l, psi). The ray starts at the camera with angle alpha from the
// inward radial direction; conserved angular momentum is L = r sin(alpha). When the ray reaches
// r > exitR the space is essentially flat, so it returns that point and the outgoing direction and
// the environment is evaluated from there. A camera already outside exitR hands over immediately,
// which gives an undistorted view with correct parallax.
// Rays that never leave the throat within the step budget (e.g. sideways inside a long tunnel,
// where light keeps circling the tube) are reported as `trapped`.
// Objects inside the curved region are looked for along the real path, step by step: the ray stays
// in the plane of er and et, at areal radius r(l) and angle psi, i.e. at r (cos psi er + sin psi et)
// in the coordinates of the world it is in (l > 0: the camera's world). If one is hit, `hitObj` is
// its index, with the surface normal and the direction the light was travelling there; `objTMin`
// is where the straight continuation (from `origin` along `outDir`) leaves the curved region.
void traceRay(float3 d, float3 er, constant Uniforms &u, constant GPUObject *objs,
              thread float3 &origin, thread float3 &outDir, thread bool &farSide, thread bool &trapped,
              thread float &impact, thread float &winding,
              thread int &hitObj, thread float3 &hitNormal, thread float3 &hitDir, thread float &objTMin) {
    float cosA = -dot(d, er);
    float sinA = sqrt(max(0.0, 1.0 - cosA * cosA));
    float3 et = sinA > 1e-4 ? (d + cosA * er) / sinA : normalize(cross(er, float3(0.0, 1.0, 0.0)));

    // The geometry is symmetric in l, so a camera in the other world is traced as its mirror image
    float l = fabs(u.camPos);
    float L = rad(l, u) * sinA;
    impact = L;
    float pl = -cosA;
    float psi = 0.0;
    const float exitR = 28.0;

    trapped = true;
    hitObj = -1;
    objTMin = 0.0;
    bool cameraInOtherWorld = u.camPos < 0.0;
    bool belowFloor = false;   // past the floor, objects are hidden behind it (the floor is drawn by envWorld)
    for (int i = 0; i < 600; i++) {
        float r = rad(l, u);
        if (r > exitR && l * pl > 0.0) { trapped = false; break; }

        // Inside the constant-radius part of the throat the surface is a tube: unrolled, a ray is a
        // straight line that winds around it (psi grows) while it slowly moves along it. Jump straight
        // to the end it is heading for instead of stepping through every winding. Sideways rays wind
        // many times and end up showing what lies ahead or behind the viewer along the tube.
        if (fabs(l) < u.flat) {
            if (fabs(pl) < 1e-5) break;   // exactly sideways: circles the tube forever
            float target = pl > 0.0 ? u.flat : -u.flat;
            psi += L / (r * r) * (target - l) / pl;
            l = target;
            continue;
        }
        float h = clamp(0.06 * r, 0.04, 2.0);
        float l0 = l;
        float3 p0 = r * (cos(psi) * er + sin(psi) * et);

        pl += 0.5 * h * L * L * drad(l, u) / (r * r * r);
        l += h * pl;
        float r2 = rad(l, u);
        psi += 0.5 * h * L * (1.0 / (r * r) + 1.0 / (r2 * r2));
        pl += 0.5 * h * L * L * drad(l, u) / (r2 * r2 * r2);

        // Objects along this step (not on the step that crosses the throat: nothing lives there).
        // The path is centred on the wormhole; objects and the ground are in world coordinates.
        if (!belowFloor && (l0 >= 0.0) == (l >= 0.0)) {
            float3 p1 = r2 * (cos(psi) * er + sin(psi) * et) - float3(0.0, u.drop, 0.0);
            p0 -= float3(0.0, u.drop, 0.0);
            float3 seg = p1 - p0;
            float segLen = length(seg);
            if (segLen > 1e-6) {
                float3 sd = seg / segLen;
                bool otherWorld = cameraInOtherWorld != (l < 0.0 && u.connected > 0.5);
                int hit = -1;
                float3 n = float3(0.0);
                hitObjects(p0, sd, 0.0, segLen, otherWorld, u, objs, hit, n);
                if (hit >= 0) {
                    hitObj = hit;
                    hitNormal = n;
                    hitDir = sd;
                    trapped = false;
                    winding = psi;
                    farSide = l < 0.0;
                    return;
                }
                // Near the mouth, the part of an object of the other world that has gone into its own
                // mouth shows up here, mirrored (see ghostAt)
                if (u.objectCount > 0 && r2 < 2.0 * u.throat) {
                    float3 q0 = p0 + float3(0.0, u.drop, 0.0);
                    float3 q1 = p1 + float3(0.0, u.drop, 0.0);
                    float3 mid = normalize(q0 + q1 + float3(1e-6, 0.0, 0.0)) * (0.5 * (r + r2));
                    float3 ghostNormal = float3(0.0);
                    int ghost = ghostAt(mid, !otherWorld, u, objs, ghostNormal);
                    if (ghost < 0) ghost = ghostAt(q1, !otherWorld, u, objs, ghostNormal);
                    if (ghost >= 0) {
                        hitObj = ghost;
                        hitNormal = dot(ghostNormal, sd) > 0.0 ? -ghostNormal : ghostNormal;
                        hitDir = sd;
                        trapped = false;
                        winding = psi;
                        farSide = l < 0.0;
                        return;
                    }
                }
            }
            if (p1.y < GROUND - pitDepth(p1.xz, u)) belowFloor = true;
        }
    }

    float r = rad(l, u);
    float3 eR = cos(psi) * er + sin(psi) * et;
    float3 eP = -sin(psi) * er + cos(psi) * et;
    // Radial speed away from the centre: dl/ds on our side of the throat, -dl/ds on the other
    float radialSpeed = l >= 0.0 ? pl : -pl;
    outDir = normalize(radialSpeed * eR + (L / r) * eP);
    farSide = l < 0.0;
    winding = psi;   // total angle the ray has turned around the wormhole

    // Where the environment is traced from. The integration stops at a different overshoot past exitR
    // for neighbouring rays, so the stopping point itself must not matter: only the outgoing *line*
    // does. Using the stopping point (or the path length) made the floor tear into steps.
    float3 exitPoint = r * eR;
    if (farSide) {
        // Came through the throat: start at the line's closest approach to the wormhole centre
        origin = exitPoint - outDir * max(dot(exitPoint, outDir), 0.0);
    } else {
        // Same world: start at the camera's projection onto the line. A ray that was never deflected
        // starts exactly at the camera, so nothing between camera and exit is skipped.
        float3 camera = er * rad(fabs(u.camPos), u);
        origin = exitPoint + outDir * min(dot(camera - exitPoint, outDir), 0.0);
    }
    objTMin = max(dot(exitPoint - origin, outDir), 0.0);
}

// How much of the observer's own body a ray hits after going around the throat (0 = misses, 1 =
// through the centre). Inside the constant-radius part of the tunnel the space around the axis closes
// up: a ray at angle alpha from the axis goes once around the throat while moving 2 pi r cot(alpha)
// along the tunnel, and comes back to the observer's place. It hits the body if that offset is smaller
// than the body's radius. After n turns the offset is n times larger, so later copies are thinner.
float selfImage(float3 d, float3 er, constant Uniforms &u) {
    float l = fabs(u.camPos);
    if (l >= u.flat) return 0.0;   // only inside the tunnel
    float cosA = -dot(d, er);
    float sinA = sqrt(max(0.0, 1.0 - cosA * cosA));
    if (sinA < 1e-4) return 0.0;   // straight along the axis: never goes around
    float r = rad(l, u);
    // Radius of the observer's body. Physically the image is a band all the way around (every sideways
    // direction comes back); like the reference video it is drawn as an oval instead, narrowing to a
    // point about 24 degrees above and below the horizontal. That taper is illustrative, not physics.
    float elevation = asin(clamp(d.y, -1.0, 1.0)) / 0.42;
    float body = 0.25 * u.throat * sqrt(max(1.0 - elevation * elevation, 0.0));
    if (body < 1e-4) return 0.0;
    float perTurn = 6.2831853 * r * (-cosA) / sinA;
    for (int n = 1; n <= 6; n++) {
        float offset = float(n) * perTurn;
        if (fabs(l + offset) >= u.flat) return 0.0;   // leaves the tunnel before coming back
        if (fabs(offset) < body) {
            float q = offset / body;
            return sqrt(1.0 - q * q);
        }
    }
    return 0.0;
}

// The tunnel has not reached the other world yet. Like the reference video there is no hole, no
// sphere and no lensing in the air: the camera just sees its own world, whose ground has the closed
// pit under the wormhole (see pitDepth), so light travels in straight lines.
float3 shadeUnconnected(float3 d, float3 er, constant Uniforms &u, constant GPUObject *objs) {
    float3 camera = er * rad(fabs(u.camPos), u) - float3(0.0, u.drop, 0.0);
    return envWorld(camera, d, u.camPos < 0.0, 0.0, u, objs);
}

// Follows one ray and shades it.
//
// Near the border between the two worlds the light passes close to the throat's critical radius
// and winds around the throat before reaching the eye. The closer to that radius, the more turns, so
// the border is an endless sequence of ever thinner rings showing world A, B, A, ... There is no
// horizon and nothing absorbs light, so physically the border is NOT black. Where those rings get
// thinner than a pixel the picture would only be noise, so each pixel there shows what it would
// average to: the two worlds mixed half and half.
//
// Inside the constant-radius part of the tunnel, light going sideways travels around the throat and
// comes back to where it started, so the observer sees their own back in the middle of that border
// (see selfImage).
float3 traceAndShade(float3 d, float3 er, constant Uniforms &u, constant GPUObject *objs) {
    if (u.connected < 0.5) return shadeUnconnected(d, er, u, objs);

    float3 origin;
    float3 dir;
    bool farSide = false;
    bool trapped = false;
    float impact = 0.0;
    float winding = 0.0;
    int hitObj = -1;
    float3 hitNormal = float3(0.0);
    float3 hitDir = d;
    float objTMin = 0.0;
    traceRay(d, er, u, objs, origin, dir, farSide, trapped, impact, winding,
             hitObj, hitNormal, hitDir, objTMin);

    bool cameraInOtherWorld = u.camPos < 0.0;
    // When the tunnel does not reach the other world its end is closed: light that would have come
    // through is the mirror image of the camera's own world (the geometry is symmetric in l)
    bool connected = u.connected > 0.5;
    bool seesOtherWorld = cameraInOtherWorld != (farSide && connected);
    float3 col = hitObj >= 0
        ? solidShade(hitNormal, hitDir, seesOtherWorld, objs[hitObj].info.z > 0.5)
        : envWorld(origin - float3(0.0, u.drop, 0.0), dir, seesOtherWorld, objTMin, u, objs);

    // Rings thinner than a pixel: the winding changes by more than about a turn between neighbouring
    // pixels. (Every pixel runs this code, so the screen-space derivative is valid.)
    float unresolved = trapped ? 1.0 : smoothstep(1.0, 4.0, fwidth(winding));
    float3 average = connected
        ? 0.5 * (worldAverage(false) + worldAverage(true))
        : worldAverage(cameraInOtherWorld);
    col = mix(col, average, unresolved);

    // The observer's own back, seen around the throat: a dark body with a soft edge
    float self = selfImage(d, er, u);
    return mix(col, float3(0.03), smoothstep(0.0, 0.25, self));
}

fragment float4 povFragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                            constant GPUObject *objs [[buffer(1)]]) {
    float aspect = u.resX / u.resY;
    float t = tan(u.fov * 0.5);
    float3 er = normalize(float3(u.erX, u.erY, u.erZ));
    float3 f = normalize(float3(u.fwdX, u.fwdY, u.fwdZ));
    float3 right0 = normalize(cross(f, float3(0.0, 1.0, 0.0)));
    float3 up = cross(right0, f);
    // The other world is drawn mirrored so the picture stays continuous when crossing the throat
    float3 right = u.camPos < 0.0 ? -right0 : right0;
    float3 d = normalize(f + in.uv.x * t * aspect * right + in.uv.y * t * up);

    float3 col = traceAndShade(d, er, u, objs);
    return float4(col, 1.0);
}
"""#

private final class POVRenderer: NSObject, MTKViewDelegate {
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let camera: POVCamera
    var objects: ObjectStore?
    var gizmoView: POVGizmoView?
    private var lastFrameTime = CACurrentMediaTime()
    /// Everything the last drawn frame depended on, to skip redrawing an unchanged picture
    private var lastFrameState = Data()

    init?(view: MTKView, camera: POVCamera) {
        self.camera = camera
        guard let device = view.device, let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: povShaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "povVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "povFragment")
            descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            print("POVMinimapView: failed to build Metal pipeline: \(error)")
            return nil
        }
        self.queue = queue
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // The core walks the camera and works out everything the shader needs for this frame
        let now = CACurrentMediaTime()
        var uniforms = HZUniforms()
        var gpuObjects = [HZGPUObject](repeating: HZGPUObject(), count: ObjectStore.maxObjects)
        camera.renderInputs(
            dt: min(now - lastFrameTime, 0.1),
            width: Int(view.drawableSize.width), height: Int(view.drawableSize.height),
            uniforms: &uniforms, objects: &gpuObjects
        )
        lastFrameTime = now

        // Ray tracing the whole view is heavy, so skip frames that would look exactly like the last
        // one (camera, settings and objects unchanged)
        let frameState = withUnsafeBytes(of: &uniforms) { Data($0) } + gpuObjects.withUnsafeBytes { Data($0) }
        if frameState == lastFrameState { return }

        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        lastFrameState = frameState

        // The arrows use the same camera state as this frame's picture
        if let object = objects?.selected {
            gizmoView?.segments = camera.gizmoSegments(for: object, size: view.bounds.size)
        } else {
            gizmoView?.segments = []
        }

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HZUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&gpuObjects, length: MemoryLayout<HZGPUObject>.stride * ObjectStore.maxObjects, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

private struct POVMetalView: NSViewRepresentable {
    var camera: POVCamera
    var objects: ObjectStore

    final class Coordinator {
        var renderer: POVRenderer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = POVKeyView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.camera = camera
        view.objects = objects
        camera.view = view
        let gizmoView = POVGizmoView(frame: view.bounds)
        gizmoView.autoresizingMask = [.width, .height]
        view.addSubview(gizmoView)
        if let renderer = POVRenderer(view: view, camera: camera) {
            renderer.objects = objects
            renderer.gizmoView = gizmoView
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {}
}

struct POVMinimapView: View {
    var sharpness: Double
    var length: Double
    var radius: Double
    /// Tunnel reach 0...100; below 100 the worlds are not connected
    var reach: Double = 100
    var wormholeShape: WormholeShape
    /// Only the first minimap reports its position to the embedding minimap (the robot)
    var explorer: ExplorerState?
    @ObservedObject var objects: ObjectStore
    /// Name shown in the corner, so the two POV minimaps can be told apart
    var viewName = "POV"
    /// Camera owned by the parent, so menus and toolbar can reach it
    @ObservedObject var camera: POVCamera
    /// Called when the pointer enters this minimap, so menus act on the one you are using
    var onActivate: (() -> Void)?


    var body: some View {
        ZStack {
            // Mouse input is handled inside the Metal view (SwiftUI gestures cannot see the right button)
            POVMetalView(camera: camera, objects: objects)

            // The move gizmo of the selected object is drawn by the Metal view's own render loop
            // (POVGizmoView), so it stays in step with the picture

            VStack {
                HStack {
                    Text(title)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(camera.inOtherWorld ? .orange : .cyan)
                    Spacer()
                    Text(hint)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.gray)
                }
                Spacer()
                HStack {
                    Text("Distance from throat: \(String(format: "%.1f", camera.distance))")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.gray)
                    Spacer()
                    Text("Ø: \(String(format: "%.1f", radius)) | Sharpness: \(Int(sharpness * 100))%")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.gray)
                }
            }
            .padding(6)
            .allowsHitTesting(false)
        }
        .background(Color.black.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.cyan.opacity(0.35), lineWidth: 1)
        )
        .onAppear {
            camera.explorer = explorer
            camera.publish()
        }
        // Hovering gives the view keyboard focus so W/A/S/D work without clicking
        .onHover { inside in
            if inside {
                camera.focus()
                onActivate?()
            }
        }
    }

    private var title: String {
        "\(viewName): WORLD \(camera.inOtherWorld ? "B" : "A")"
    }

    private var hint: String {
        "Left-drag orbit · Right-drag look · WASD move · Q/E down/up · click an object, drag its arrows"
    }
}

#Preview {
    let core = CoreHandle()
    return POVMinimapView(sharpness: 0.5, length: 10, radius: 1.5, wormholeShape: .hourglass,
                          objects: ObjectStore(core: core), camera: POVCamera(core: core, index: 0))
        .frame(width: 450, height: 195)
        .padding()
}
