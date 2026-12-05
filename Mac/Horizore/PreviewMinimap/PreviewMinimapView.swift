import SwiftUI
import simd

/// Orbit camera with a mild perspective. Depth grows toward the viewer.
private struct OrbitCamera {
    let yaw: Double
    let pitch: Double
    let center: CGPoint
    let scale: CGFloat
    let distance: Double = 4.5

    func project(_ x: Double, _ y: Double, _ z: Double) -> (point: CGPoint, depth: Double) {
        let v = view(x, y, z)
        return (screen(v), v.z)
    }

    /// View-space position: x right, y up, z toward the viewer (the camera sits at z = distance).
    func view(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Double> {
        let x1 = x * cos(yaw) + z * sin(yaw)
        let z1 = -x * sin(yaw) + z * cos(yaw)
        return SIMD3(x1, y * cos(pitch) - z1 * sin(pitch), y * sin(pitch) + z1 * cos(pitch))
    }

    func screen(_ v: SIMD3<Double>) -> CGPoint {
        let f = distance / (distance - v.z)
        return CGPoint(x: center.x + CGFloat(v.x * f) * scale, y: center.y - CGFloat(v.y * f) * scale)
    }

    /// Height of the camera above the plane halfway between the sheets
    var height: Double { distance * sin(pitch) }

    /// Nearest depth that is still drawn: things closer than this to the camera are cut off
    var nearDepth: Double { distance - 0.25 }

    /// A flat polygon (world points) cut to the part in front of the camera, projected to the screen.
    func clippedPath(_ points: [SIMD3<Double>]) -> Path? {
        let vs = points.map { view($0.x, $0.y, $0.z) }
        var kept: [SIMD3<Double>] = []
        for i in vs.indices {
            let a = vs[i], b = vs[(i + 1) % vs.count]
            let aIn = a.z <= nearDepth, bIn = b.z <= nearDepth
            if aIn { kept.append(a) }
            if aIn != bIn {
                let t = (nearDepth - a.z) / (b.z - a.z)
                kept.append(a + (b - a) * t)
            }
        }
        guard kept.count >= 3 else { return nil }
        var path = Path()
        path.move(to: screen(kept[0]))
        for v in kept.dropFirst() { path.addLine(to: screen(v)) }
        path.closeSubpath()
        return path
    }

    /// Perspective scale at a given depth (things nearer the viewer look bigger).
    func perspective(atDepth depth: Double) -> CGFloat {
        CGFloat(distance / (distance - depth))
    }

    /// Depth of the outward-facing horizontal normal at angle theta (positive = faces the viewer).
    func facing(_ theta: Double) -> Double {
        let nx = cos(theta)
        let nz = sin(theta)
        let z1 = -nx * sin(yaw) + nz * cos(yaw)
        return z1 * cos(pitch)
    }
}

// MARK: - Preview: Spacetime Embedding
// Two separate, opaque universe sheets joined by a blue wormhole tunnel whose flared mouths spread
// into the sheets: world B (the desert) is the sandy ceiling above, world A (the forest) the green
// floor below. By default it is seen almost level, from between the sheets. Drag to orbit the view;
// double-click to reset.
struct PreviewMinimapView: View {
    var sharpness: Double
    var length: Double
    var radius: Double
    /// How far the two mouths have grown toward each other, 0...100 (connected only at 100)
    var reach: Double = 100
    /// Once connected, how far the throat has opened: 0 is the narrow neck where the peaks just met,
    /// 1 the full radius. The mouths keep their size; only the neck widens.
    var opening: Double = 1
    /// Colour of the space around and between the two sheets
    var spaceColor = PreviewMinimapView.defaultSpaceColor
    var wormholeShape: WormholeShape
    /// Where the observer of each POV minimap is (the first one and the second one)
    @ObservedObject var explorer = ExplorerState()
    @ObservedObject var secondExplorer = ExplorerState()
    @ObservedObject var objects: ObjectStore

    static let defaultSpaceColor = Color(red: 0.86, green: 0.87, blue: 0.86)

    private static let defaultYaw = 0.5
    private static let defaultPitch = 0.06

    @State private var yaw = PreviewMinimapView.defaultYaw
    @State private var pitch = PreviewMinimapView.defaultPitch
    @State private var dragBase: (yaw: Double, pitch: Double)?

    /// Half the size of each sheet; large, so seen from between them they reach past the edges
    private let sheetHalf = 4.0
    /// Distance from the axis where an observer far out on a sheet is drawn
    private let farOut = 0.9
    /// Half the distance between the two sheets: grows with the tunnel length (0.5 at the default 10)
    /// Below length 4 the sheets close in on each other until they touch at 0 (no tunnel at all).
    private var sheetY: Double {
        length >= 4 ? 0.2 + 0.03 * length : 0.005 + (0.32 - 0.005) * max(length, 0) / 4
    }

    /// Brightness of the space colour, 0 (black) ... 1 (white)
    private var spaceLuminance: Double {
        guard let rgb = NSColor(spaceColor).usingColorSpace(.sRGB) else { return 1 }
        return Double(0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent)
    }

    private var connected: Bool { reach >= 100 }
    /// How far each peak reaches from its sheet, in tunnel parameter t (0.5 = the middle, where they
    /// meet). Never quite 0, so at reach 0 there is still a flat blue puddle on each sheet.
    private var tipT: Double { max(0.5 * min(max(reach, 0), 100) / 100, 0.004) }

    /// Radius of the tunnel wall at t (0 = top sheet, 1 = bottom sheet).
    ///
    /// While the tunnel does not reach, each sheet has its own closed peak, like the reference video:
    /// a wide skirt that spreads into the puddle and sides that curve in to a sharp point at `tipT`
    /// from the sheet. Sharper profiles give a thinner spike.
    private func wallRadius(_ t: Double, minR: Double, maxR: Double) -> Double {
        let t = min(max(t, 0), 1)
        guard !connected else {
            return calculateWormholeRadius(
                u: abs(2 * (t - 0.5)),
                minR: minR, maxR: maxR,
                sharpness: sharpness, shape: wormholeShape
            )
        }
        let s = min((t < 0.5 ? t : 1 - t) / tipT, 1)   // 0 at the sheet, 1 at the tip
        return 1.3 * maxR * pow(1 - s, 1.6 + 1.2 * sharpness)
    }

    /// Parts of the tunnel that exist, as t ranges: the whole tube, one peak from each sheet, or
    /// nothing at all at reach 0 (only the flat puddles on the sheets)
    private var tunnelRanges: [ClosedRange<Double>] {
        if connected { return [0...1] }
        if reach < 1 { return [] }
        return [0...tipT, (1 - tipT)...1]
    }

    var body: some View {
        // Nothing here moves on its own, so the map is only redrawn when something it shows changes:
        // the settings, or the observed observers and objects. (It used to redraw on every display
        // frame, which kept a CPU core busy.)
        Canvas { ctx, size in
            drawEmbedding(&ctx, size)
        }
        .background(Color.black.opacity(0.9))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.gray.opacity(0.35), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let base = dragBase ?? (yaw, pitch)
                    dragBase = base
                    yaw = base.yaw + value.translation.width * 0.01
                    pitch = min(max(base.pitch + value.translation.height * 0.01, -1.3), 1.3)
                }
                .onEnded { _ in dragBase = nil }
        )
        .onTapGesture(count: 2) {
            withAnimation(.easeOut(duration: 0.3)) {
                yaw = PreviewMinimapView.defaultYaw
                pitch = PreviewMinimapView.defaultPitch
            }
        }
    }

    // MARK: Drawing

    private func drawEmbedding(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width
        let h = size.height
        let cam = OrbitCamera(
            yaw: yaw, pitch: pitch,
            center: CGPoint(x: w / 2, y: h / 2),
            scale: min(w * 0.30, h * 0.62 / (2 * sheetY))   // longer tunnels shrink to fit
        )

        let fullMinR = min(max(radius / 1.5, 0.4), 2.5) * 0.10
        // Smooth throats open into a wide, gentle mouth; sharp ones stay narrow up to a corner
        let maxR = min(fullMinR * (1.3 + 1.4 * (1 - sharpness)), 0.6)
        // Just after the peaks meet the neck is narrow, and it widens as the tunnel opens
        let minR = connected ? fullMinR * (0.15 + 0.85 * min(max(opening, 0), 1)) : fullMinR

        // The space behind everything (light grey unless changed), with soft sun rays from the vanishing point.
        // The rays take on the space colour: bright on a light space, only a faint pattern on a dark one,
        // so a black space stays black between the worlds and the rays still show through.
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(spaceColor))
        let rayOpacity = 0.05 + 0.30 * spaceLuminance
        let reach = Double(max(w, h))
        for k in 0..<24 where k % 2 == 0 {
            let a0 = Double(k) / 24 * 2 * .pi, a1 = Double(k + 1) / 24 * 2 * .pi
            var ray = Path()
            ray.move(to: cam.center)
            ray.addLine(to: CGPoint(x: cam.center.x + CGFloat(cos(a0) * reach), y: cam.center.y + CGFloat(sin(a0) * reach)))
            ray.addLine(to: CGPoint(x: cam.center.x + CGFloat(cos(a1) * reach), y: cam.center.y + CGFloat(sin(a1) * reach)))
            ray.closeSubpath()
            ctx.fill(ray, with: .color(Color.white.opacity(rayOpacity)))
        }

        let desertSheet = SheetStyle(
            base: Color(red: 0.87, green: 0.80, blue: 0.66), spot: Color(red: 0.80, green: 0.72, blue: 0.57),
            spotRadius: 0.16, spacing: 0.55
        )
        let forestSheet = SheetStyle(
            base: Color(red: 0.20, green: 0.76, blue: 0.16), spot: Color(red: 0.33, green: 0.86, blue: 0.28),
            spotRadius: 0.11, spacing: 0.40
        )

        // The robot and the objects are drawn right after the surface they sit on, so a nearer sheet can
        // still hide them
        let items = surfaceItems(minR: minR, maxR: maxR)
        let sheetItems = items.filter { $0.placement.zone != .tunnel }
        let tunnelItems = items.filter { $0.placement.zone == .tunnel }

        if abs(cam.height) < sheetY {
            // Between the sheets: both sheets are behind the tunnel; objects on them in front of the
            // tunnel's axis go on top of it
            drawSheet(&ctx, cam, y: sheetY, style: desertSheet, holeRadius: maxR)
            drawSheet(&ctx, cam, y: -sheetY, style: forestSheet, holeRadius: maxR)
            let behind = sheetItems.filter { cam.project($0.placement.x, $0.placement.y, $0.placement.z).depth < 0 }
            for item in behind { drawItem(&ctx, cam, item) }
            drawTunnel(&ctx, cam, minR: minR, maxR: maxR, items: tunnelItems)
            for item in sheetItems where cam.project(item.placement.x, item.placement.y, item.placement.z).depth >= 0 {
                drawItem(&ctx, cam, item)
            }
        } else {
            // Above or below both sheets: the farther sheet, then the tunnel, then the nearer
            // (opaque) sheet, which hides what is behind it
            let topIsNearer = cam.height > 0
            func onNearerSheet(_ item: SurfaceItem) -> Bool {
                (item.placement.zone == .top && topIsNearer) || (item.placement.zone == .bottom && !topIsNearer)
            }
            if topIsNearer {
                drawSheet(&ctx, cam, y: -sheetY, style: forestSheet, holeRadius: maxR)
            } else {
                drawSheet(&ctx, cam, y: sheetY, style: desertSheet, holeRadius: maxR)
            }
            drawTunnel(&ctx, cam, minR: minR, maxR: maxR, items: tunnelItems)
            for item in sheetItems where !onNearerSheet(item) { drawItem(&ctx, cam, item) }
            if topIsNearer {
                drawSheet(&ctx, cam, y: sheetY, style: desertSheet, holeRadius: maxR)
            } else {
                drawSheet(&ctx, cam, y: -sheetY, style: forestSheet, holeRadius: maxR)
            }
            for item in sheetItems where onNearerSheet(item) { drawItem(&ctx, cam, item) }
        }

        // Labels
        let labels: [(String, CGPoint, Color)] = [
            ("UNIVERSE B · DESERT (UPPER SHEET)", CGPoint(x: 86, y: 9), Color(red: 0.36, green: 0.27, blue: 0.17)),
            ("UNIVERSE A · FOREST (LOWER SHEET)", CGPoint(x: 86, y: h - 9), Color.white.opacity(0.9)),
            ("Drag to orbit · double-click resets", CGPoint(x: w - 85, y: h - 9), Color.white.opacity(0.85))
        ]
        for label in labels {
            ctx.draw(
                Text(label.0).font(.system(size: 8, weight: .bold)).foregroundColor(label.2),
                at: label.1
            )
        }
        let shapeLabel = connected
            ? (opening < 1 ? "\(wormholeShape.rawValue) · OPENING \(Int(opening * 100))%" : wormholeShape.rawValue)
            : "\(wormholeShape.rawValue) · NOT CONNECTED (peaks \(Int(self.reach))% grown)"
        ctx.draw(
            Text(shapeLabel).font(.system(size: 8, weight: .bold))
                .foregroundColor(connected ? Color(red: 0.36, green: 0.27, blue: 0.17) : Color(red: 0.75, green: 0.18, blue: 0.12)),
            at: CGPoint(x: w - 8, y: 9), anchor: .trailing
        )
    }

    private func circle(_ cam: OrbitCamera, y: Double, radius r: Double, segments: Int = 48) -> Path {
        var path = Path()
        for i in 0...segments {
            let a = Double(i) / Double(segments) * 2 * .pi
            let pt = cam.project(r * cos(a), y, r * sin(a)).point
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    /// Look of one sheet: a flat colour with round spots, like the reference video
    private struct SheetStyle {
        var base: Color
        var spot: Color
        var spotRadius: Double
        var spacing: Double
    }

    private static let wormholeBlue = Color(red: 0.22, green: 0.52, blue: 0.93)

    private func drawSheet(
        _ ctx: inout GraphicsContext,
        _ cam: OrbitCamera,
        y: Double,
        style: SheetStyle,
        holeRadius: Double
    ) {
        let s = sheetHalf
        guard let outline = cam.clippedPath([SIMD3(-s, y, -s), SIMD3(s, y, -s), SIMD3(s, y, s), SIMD3(-s, y, s)]) else { return }
        let hole = circle(cam, y: y, radius: holeRadius)
        var shape = outline
        // The sheet only opens once the tunnel has reached the other world; until then it is
        // solid under its peak
        if connected { shape.addPath(hole) }

        ctx.drawLayer { layer in
            // Even-odd clip keeps the hole open; the sheet itself is fully opaque
            layer.clip(to: shape, style: FillStyle(eoFill: true))
            layer.fill(outline, with: .color(style.base))

            // Spots in staggered rows; skipped under the blue puddle and behind the camera
            let count = Int(2 * s / style.spacing)
            for i in 0..<count {
                for j in 0..<count {
                    let cx = -s + style.spacing * (Double(i) + 0.5 + (j % 2 == 0 ? 0 : 0.5))
                    let cz = -s + style.spacing * (Double(j) + 0.5)
                    guard (cx * cx + cz * cz).squareRoot() > holeRadius * 2.2 else { continue }
                    guard cam.view(cx, y, cz).z < cam.nearDepth - 0.3 else { continue }
                    var spot = Path()
                    for k in 0...8 {
                        let a = Double(k) / 8 * 2 * .pi
                        let pt = cam.project(cx + style.spotRadius * cos(a), y, cz + style.spotRadius * 0.8 * sin(a)).point
                        if k == 0 { spot.move(to: pt) } else { spot.addLine(to: pt) }
                    }
                    layer.fill(spot, with: .color(style.spot))
                }
            }

            // The wormhole's mouth spreads into the sheet as a blue puddle with a soft edge
            for k in stride(from: 8, through: 0, by: -1) {
                let r = holeRadius * (1.25 + 0.22 * Double(k))
                layer.fill(circle(cam, y: y, radius: r), with: .color(Self.wormholeBlue.opacity(k <= 2 ? 0.85 : 0.18)))
            }
        }
        if connected {
            ctx.stroke(hole, with: .color(Color(red: 0.14, green: 0.38, blue: 0.80)), lineWidth: 1.5)
        }
    }

    /// `items` are the robot and objects that are on the tunnel wall (drawn among the wall faces).
    private func drawTunnel(_ ctx: inout GraphicsContext, _ cam: OrbitCamera, minR: Double, maxR: Double, items: [SurfaceItem]) {
        let segments = 40   // fine enough that the wavy pattern does not look stepped
        let around = 40

        func radiusAt(_ t: Double) -> Double { wallRadius(t, minR: minR, maxR: maxR) }
        func yAt(_ t: Double) -> Double { sheetY - 2 * sheetY * t }

        struct Face {
            var path: Path
            var depth: Double
            var color: Color
        }
        var faces: [Face] = []

        // The whole tube, or two funnels growing toward each other (half the segments each)
        let ranges = tunnelRanges
        let perRange = segments / max(ranges.count, 1)
        let bands: [(Double, Double)] = ranges.flatMap { range in
            let span = range.upperBound - range.lowerBound
            return (0..<perRange).map { i in
                (range.lowerBound + span * Double(i) / Double(perRange),
                 range.lowerBound + span * Double(i + 1) / Double(perRange))
            }
        }
        for (t0, t1) in bands {
            let tm = (t0 + t1) / 2
            let r0 = radiusAt(t0)
            let r1 = radiusAt(t1)
            for j in 0..<around {
                let a0 = Double(j) / Double(around) * 2 * .pi
                let a1 = Double(j + 1) / Double(around) * 2 * .pi
                let p00 = cam.project(r0 * cos(a0), yAt(t0), r0 * sin(a0))
                let p01 = cam.project(r0 * cos(a1), yAt(t0), r0 * sin(a1))
                let p11 = cam.project(r1 * cos(a1), yAt(t1), r1 * sin(a1))
                let p10 = cam.project(r1 * cos(a0), yAt(t1), r1 * sin(a0))

                var path = Path()
                path.move(to: p00.point)
                path.addLine(to: p01.point)
                path.addLine(to: p11.point)
                path.addLine(to: p10.point)
                path.closeSubpath()

                // Blue with darker wavy patches, shaded by how much the face turns toward the viewer
                let am = (a0 + a1) / 2
                var shade = 0.62 + 0.38 * min(max(cam.facing(am) * 0.5 + 0.5, 0), 1)
                if !connected {
                    // A low peak is almost flat, so it is lit like the puddle rather than like a wall
                    let steepness = min(2 * sheetY * tipT / max(1.3 * maxR, 1e-6), 1)
                    shade = 1 - (1 - shade) * steepness
                }
                let wave = sin(3 * am + 9 * tm + 1.7 * sin(5 * tm + 2 * am))
                let dark = min(max((wave - 0.15) / 0.4, 0), 1)   // soft edge between the two blues
                let base = (0.22 - 0.08 * dark, 0.52 - 0.14 * dark, 0.93 - 0.13 * dark)
                let color = Color(red: base.0 * shade, green: base.1 * shade, blue: base.2 * shade)
                faces.append(Face(path: path, depth: p00.depth + p01.depth + p11.depth + p10.depth, color: color))
            }
        }

        // Painter's algorithm: far faces first. A robot crawling on the tunnel wall is slotted into the
        // same order, so the wall in front of it hides it when it is on the far side.
        var pending = items
            .map { (item: $0, depth: 4 * cam.project($0.placement.x, $0.placement.y, $0.placement.z).depth + 0.2) }
            .sorted { $0.depth < $1.depth }
        for face in faces.sorted(by: { $0.depth < $1.depth }) {
            while let next = pending.first, face.depth > next.depth {
                drawItem(&ctx, cam, next.item)
                pending.removeFirst()
            }
            ctx.fill(face.path, with: .color(face.color))
            ctx.stroke(face.path, with: .color(face.color), lineWidth: 0.6)   // hides the seams
        }
        for next in pending { drawItem(&ctx, cam, next.item) }
    }

    // MARK: Observers (one dot per POV minimap) and objects

    private enum RobotZone { case top, tunnel, bottom }

    private struct RobotPlacement {
        var x: Double
        var y: Double
        var z: Double
        var zone: RobotZone
        /// Two unit vectors spanning the surface the robot lies on, and the way it faces (toward the throat)
        var tangentA: (Double, Double, Double)
        var tangentB: (Double, Double, Double)
        var facing: (Double, Double, Double)
        /// Disc radius in diagram units
        var size: Double
    }

    /// Maps the observer's distance from the throat onto the embedding diagram. The robot is a 2D
    /// being: it slides along the tunnel wall while |distance| is small, then out across the sheet of
    /// its own world.
    private func placement(distance l: Double, azimuth a: Double, minR: Double, maxR: Double) -> RobotPlacement {
        let mouth = length / 2     // the tunnel spans half the length on each side of the throat
        let outer = mouth + 24.0   // distance mapped to the edge of the sheet
        let size = min(0.045, max(0.02, minR * 0.8))
        let around = (-sin(a), 0.0, cos(a))   // tangent going around the tunnel axis
        let radial = (cos(a), 0.0, sin(a))

        if abs(l) <= mouth {
            func wallRadius(_ t: Double) -> Double { self.wallRadius(t, minR: minR, maxR: maxR) }
            // 0 at the top mouth (world B), 1 at the bottom mouth (world A). While the tunnel does not
            // reach, the throat (l = 0) is the closed tip of each world's own funnel.
            let t = connected
                ? 0.5 + l / (2 * mouth)
                : (l >= 0 ? 1 - tipT * (1 - l / mouth) : tipT * (1 + l / mouth))
            let r = wallRadius(t)
            // Tangent along the wall (increasing t = going down), normalised
            let dr = (wallRadius(t + 0.01) - wallRadius(t - 0.01)) / 0.02
            let dy = -2 * sheetY
            let norm = (dr * dr + dy * dy).squareRoot()
            let along = (dr * radial.0 / norm, dy / norm, dr * radial.2 / norm)
            // Faces the throat: down the wall in the upper half, up the wall in the lower half
            let sign = t < 0.5 ? 1.0 : -1.0
            return RobotPlacement(
                x: r * radial.0, y: sheetY - 2 * sheetY * t, z: r * radial.2, zone: .tunnel,
                tangentA: around, tangentB: along,
                facing: (along.0 * sign, along.1 * sign, along.2 * sign),
                size: size
            )
        }

        let f = min((abs(l) - mouth) / (outer - mouth), 1)
        let r = maxR + f * (farOut - maxR)
        let top = l < 0   // world B is the upper sheet
        return RobotPlacement(
            x: r * radial.0, y: top ? sheetY : -sheetY, z: r * radial.2, zone: top ? .top : .bottom,
            tangentA: around, tangentB: radial,
            facing: (-radial.0, 0, -radial.2),   // toward the throat
            size: size
        )
    }

    private enum SurfaceItemKind {
        /// 0 = the first POV minimap (white dot), 1 = the second (black dot)
        case observer(Int)
        case object(selected: Bool)
    }

    private struct SurfaceItem {
        var placement: RobotPlacement
        var kind: SurfaceItemKind
    }

    /// One marker per object, then the two observers on top, each placed by its distance from the throat.
    private func surfaceItems(minR: Double, maxR: Double) -> [SurfaceItem] {
        var result: [SurfaceItem] = []
        for object in objects.objects {
            let r = simd_length(object.position - objects.pit.center)
            // Proper distance from the throat for an object at areal radius r
            let proper = (max(r * r - objects.throat * objects.throat, 0)).squareRoot()
            let signed = (object.inOtherWorld ? -1.0 : 1.0) * proper
            var item = placement(distance: signed, azimuth: atan2(object.position.z, object.position.x), minR: minR, maxR: maxR)
            item.size *= 0.7
            result.append(SurfaceItem(placement: item, kind: .object(selected: object.id == objects.selectedID)))
        }
        for (index, state) in [explorer, secondExplorer].enumerated() {
            var item = placement(distance: state.signedDistance, azimuth: state.azimuth, minR: minR, maxR: maxR)
            item.size *= 0.8
            result.append(SurfaceItem(placement: item, kind: .observer(index)))
        }
        return result
    }

    private func drawItem(_ ctx: inout GraphicsContext, _ cam: OrbitCamera, _ item: SurfaceItem) {
        switch item.kind {
        case .observer(let index):
            drawObserver(&ctx, cam, item.placement, index: index)
        case .object(let selected):
            drawMarker(&ctx, cam, item.placement, selected: selected)
        }
    }

    /// A plain disc lying on the surface: where an object is on the diagram.
    private func drawMarker(_ ctx: inout GraphicsContext, _ cam: OrbitCamera, _ item: RobotPlacement, selected: Bool) {
        let ea = item.tangentA
        let eb = item.tangentB
        var path = Path()
        let segments = 20
        for i in 0...segments {
            let th = Double(i) / Double(segments) * 2 * .pi
            let px = item.x + item.size * (cos(th) * ea.0 + sin(th) * eb.0)
            let py = item.y + item.size * (cos(th) * ea.1 + sin(th) * eb.1)
            let pz = item.z + item.size * (cos(th) * ea.2 + sin(th) * eb.2)
            let pt = cam.project(px, py, pz).point
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        ctx.fill(path, with: .color(Color(red: 0.80, green: 0.80, blue: 0.82)))
        ctx.stroke(path, with: .color(selected ? Color(red: 1.0, green: 0.62, blue: 0.15) : Color.black.opacity(0.45)),
                   lineWidth: selected ? 2 : 1)
    }

    /// An observer, drawn like the camera in the reference video: an eyeball looking toward the throat
    /// with a short stick showing the way it faces. White for the first POV minimap, dark for the second.
    private func drawObserver(_ ctx: inout GraphicsContext, _ cam: OrbitCamera, _ item: RobotPlacement, index: Int) {
        let projected = cam.project(item.x, item.y, item.z)
        let c = projected.point
        let r = CGFloat(item.size * 1.3) * cam.scale * cam.perspective(atDepth: projected.depth)
        let tip = cam.project(item.x + item.facing.0 * item.size * 3,
                              item.y + item.facing.1 * item.size * 3,
                              item.z + item.facing.2 * item.size * 3).point
        var dx = tip.x - c.x, dy = tip.y - c.y
        let length = max(hypot(dx, dy), 0.001)
        dx /= length; dy /= length

        let isFirst = index == 0
        // Direction stick
        var stick = Path()
        stick.move(to: c)
        stick.addLine(to: CGPoint(x: c.x + dx * r * 2.2, y: c.y + dy * r * 2.2))
        ctx.stroke(stick, with: .color(Color(red: 0.90, green: 0.18, blue: 0.16)), lineWidth: max(r * 0.35, 1.2))

        // Ball, iris and pupil (the eye sits on the side it faces)
        let ball = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        let light = isFirst ? Color.white : Color(red: 0.32, green: 0.32, blue: 0.34)
        let dark = isFirst ? Color(red: 0.72, green: 0.74, blue: 0.78) : Color(red: 0.10, green: 0.10, blue: 0.12)
        ctx.fill(ball, with: .radialGradient(Gradient(colors: [light, dark]),
                                             center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.4))
        ctx.stroke(ball, with: .color(Color.black.opacity(0.35)), lineWidth: 0.6)
        let eye = CGPoint(x: c.x + dx * r * 0.45, y: c.y + dy * r * 0.45)
        let iris = r * 0.45
        ctx.fill(Path(ellipseIn: CGRect(x: eye.x - iris, y: eye.y - iris, width: 2 * iris, height: 2 * iris)),
                 with: .color(Color(red: 0.25, green: 0.55, blue: 0.95)))
        let pupil = r * 0.22
        ctx.fill(Path(ellipseIn: CGRect(x: eye.x - pupil, y: eye.y - pupil, width: 2 * pupil, height: 2 * pupil)),
                 with: .color(Color.black))

        ctx.draw(
            Text("\(index + 1)").font(.system(size: 8, weight: .bold)).foregroundColor(Color.black.opacity(0.75)),
            at: CGPoint(x: c.x, y: c.y - r - 7)
        )
    }
}

#Preview {
    PreviewMinimapView(sharpness: 0.5, length: 10, radius: 1.5, wormholeShape: .hourglass, objects: ObjectStore(core: CoreHandle()))
        .frame(width: 450, height: 195)
        .padding()
}
