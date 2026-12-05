import SwiftUI
import SceneKit
#if canImport(UIKit)
import UIKit
typealias PlatformColor = UIColor
typealias PlatformViewRepresentable = UIViewRepresentable
typealias PlatformView = SCNView
#elseif canImport(AppKit)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformViewRepresentable = NSViewRepresentable
typealias PlatformView = SCNView
#endif

#if os(macOS)
typealias SCNFloat = CGFloat
#else
typealias SCNFloat = Float
#endif

struct TunnelSceneView: PlatformViewRepresentable {
    var sharpness: Double
    var length: Double
    var radius: Double
    var attractorStrength: Double
    var autoRotate: Bool
    var wormholeShape: WormholeShape
    var viewMode: WormholeViewMode
    var spawnShape: ShapeType

    #if canImport(UIKit)
    func makeUIView(context: Context) -> SCNView { makeSceneView(context: context) }
    func updateUIView(_ uiView: SCNView, context: Context) { updateSceneView(uiView, context: context) }
    #elseif canImport(AppKit)
    func makeNSView(context: Context) -> SCNView { makeSceneView(context: context) }
    func updateNSView(_ nsView: SCNView, context: Context) { updateSceneView(nsView, context: context) }
    #endif

    private func makeSceneView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = PlatformColor.black
        view.scene = SCNScene()
        view.autoenablesDefaultLighting = true
        view.allowsCameraControl = true
        view.antialiasingMode = .multisampling4X

        context.coordinator.configureScene(in: view)

        NotificationCenter.default.addObserver(forName: .dropShape, object: nil, queue: .main) { note in
            let type = (note.object as? ShapeType) ?? .sphere
            context.coordinator.dropShape(type: type)
        }
        NotificationCenter.default.addObserver(forName: .clearScene, object: nil, queue: .main) { _ in
            context.coordinator.resetDynamicContent()
        }

        return view
    }

    private func updateSceneView(_ view: SCNView, context: Context) {
        context.coordinator.updateParameters(
            sharpness: sharpness,
            length: length,
            radius: radius,
            attractorStrength: attractorStrength,
            autoRotate: autoRotate,
            wormholeShape: wormholeShape,
            viewMode: viewMode
        )
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        private var cameraNode = SCNNode()
        private var tunnelNode = SCNNode()
        private var topWorld = SCNNode()
        private var bottomWorld = SCNNode()
        private var topMouthRing = SCNNode()
        private var bottomMouthRing = SCNNode()
        private var attractorField: SCNPhysicsField!
        private var fieldNode = SCNNode()

        private var currentSharpness: Double = -1
        private var currentLength: Double = -1
        private var currentRadius: Double = -1
        private var currentAttractor: Double = -1
        private var currentAutoRotate: Bool = false
        private var currentShape: WormholeShape = .hourglass
        private var currentViewMode: WormholeViewMode = .orbit

        private weak var sceneRef: SCNScene?

        func configureScene(in view: SCNView) {
            guard let scene = view.scene else { return }
            sceneRef = scene
            view.delegate = self

            // 1. Camera
            cameraNode.camera = SCNCamera()
            cameraNode.position = SCNVector3(0, 3, 16)
            cameraNode.camera?.zFar = 250
            scene.rootNode.addChildNode(cameraNode)

            // 2. Universe A (Top Sheet) & Universe B (Bottom Sheet)
            topWorld.geometry = SCNPlane(width: 14, height: 14)
            if let mat = (topWorld.geometry as? SCNPlane)?.firstMaterial {
                mat.diffuse.contents = PlatformColor(hue: CGFloat(0.55), saturation: CGFloat(0.65), brightness: CGFloat(0.85), alpha: CGFloat(0.75))
                mat.isDoubleSided = true
            }
            topWorld.eulerAngles.x = -.pi / 2

            bottomWorld.geometry = SCNPlane(width: 14, height: 14)
            if let mat = (bottomWorld.geometry as? SCNPlane)?.firstMaterial {
                mat.diffuse.contents = PlatformColor(hue: CGFloat(0.08), saturation: CGFloat(0.65), brightness: CGFloat(0.85), alpha: CGFloat(0.75))
                mat.isDoubleSided = true
            }
            bottomWorld.eulerAngles.x = -.pi / 2

            scene.rootNode.addChildNode(topWorld)
            scene.rootNode.addChildNode(bottomWorld)

            // 3. Photon Rings & Spherical Mouth Portals (Observer view of the spherical wormhole mouth)
            let topRingMat = SCNMaterial()
            topRingMat.diffuse.contents = PlatformColor.cyan
            topRingMat.emission.contents = PlatformColor.cyan
            topMouthRing.geometry = SCNTorus(ringRadius: 2.0, pipeRadius: 0.08)
            topMouthRing.geometry?.materials = [topRingMat]
            scene.rootNode.addChildNode(topMouthRing)

            let bottomRingMat = SCNMaterial()
            bottomRingMat.diffuse.contents = PlatformColor.orange
            bottomRingMat.emission.contents = PlatformColor.orange
            bottomMouthRing.geometry = SCNTorus(ringRadius: 2.0, pipeRadius: 0.08)
            bottomMouthRing.geometry?.materials = [bottomRingMat]
            scene.rootNode.addChildNode(bottomMouthRing)

            // 4. Vertical Wormhole Tunnel Node
            scene.rootNode.addChildNode(tunnelNode)

            // 5. Vertical Gravitational Attractor Field
            // Pulls objects radially inward toward the vertical Y axis, and accelerates them downward through the throat
            attractorField = SCNPhysicsField.customField { position, velocity, mass, charge, time in
                let px = position.x
                let pz = position.z
                let r2 = px * px + pz * pz
                let r = max(SCNFloat(0.3), sqrt(r2))

                // Radial pull toward vertical axis
                let fx = -px / (r * r) * 2.0
                let fz = -pz / (r * r) * 2.0

                // Downward flow through vertical tunnel
                let fy: SCNFloat = -3.5

                return SCNVector3(fx, fy, fz)
            }
            attractorField.falloffExponent = 0.8
            attractorField.minimumDistance = 0.2
            attractorField.usesEllipsoidalExtent = true
            attractorField.scope = .insideExtent
            fieldNode.physicsField = attractorField
            fieldNode.position = SCNVector3(0, 0, 0)
            scene.rootNode.addChildNode(fieldNode)

            // 6. Lighting
            let omni = SCNLight()
            omni.type = .omni
            omni.intensity = 1000
            let omniNode = SCNNode()
            omniNode.light = omni
            omniNode.position = SCNVector3(0, 12, 12)
            scene.rootNode.addChildNode(omniNode)

            let omniBottom = SCNLight()
            omniBottom.type = .omni
            omniBottom.intensity = 800
            let omniBottomNode = SCNNode()
            omniBottomNode.light = omniBottom
            omniBottomNode.position = SCNVector3(0, -12, 10)
            scene.rootNode.addChildNode(omniBottomNode)

            let ambient = SCNLight()
            ambient.type = .ambient
            ambient.intensity = 350
            let ambientNode = SCNNode()
            ambientNode.light = ambient
            scene.rootNode.addChildNode(ambientNode)

            // Downward physics gravity
            scene.physicsWorld.gravity = SCNVector3(0, -4.5, 0)

            // Initial build
            rebuildTunnel()
        }

        func updateParameters(
            sharpness: Double,
            length: Double,
            radius: Double,
            attractorStrength: Double,
            autoRotate: Bool,
            wormholeShape: WormholeShape,
            viewMode: WormholeViewMode
        ) {
            if currentAttractor != attractorStrength {
                attractorField.strength = SCNFloat(attractorStrength)
                currentAttractor = attractorStrength
            }
            if currentAutoRotate != autoRotate {
                currentAutoRotate = autoRotate
            }

            let halfL = SCNFloat(max(2.0, length) / 2.0)
            let minR = max(SCNFloat(0.2), SCNFloat(radius))
            let maxR = minR * (1.5 + 2.0 * SCNFloat(sharpness))

            // Update positions of Top and Bottom universe sheets
            topWorld.position.y = halfL
            bottomWorld.position.y = -halfL

            // Update mouth photon rings
            topMouthRing.position.y = halfL
            topMouthRing.geometry = SCNTorus(ringRadius: CGFloat(maxR), pipeRadius: 0.08)

            bottomMouthRing.position.y = -halfL
            bottomMouthRing.geometry = SCNTorus(ringRadius: CGFloat(maxR), pipeRadius: 0.08)

            // Update physics field extent to encompass the vertical tunnel
            attractorField.halfExtent = SCNVector3(maxR * 2.5, halfL + 4.0, maxR * 2.5)

            // Update camera view mode if changed
            if currentViewMode != viewMode {
                currentViewMode = viewMode
                updateCameraPosition(viewMode: viewMode, halfLength: halfL)
            }

            // Rebuild tunnel geometry if parameters changed
            if currentSharpness != sharpness || currentLength != length || currentRadius != radius || currentShape != wormholeShape {
                currentSharpness = sharpness
                currentLength = length
                currentRadius = radius
                currentShape = wormholeShape
                rebuildTunnel()
            }
        }

        private func updateCameraPosition(viewMode: WormholeViewMode, halfLength: SCNFloat) {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.8
            switch viewMode {
            case .orbit:
                cameraNode.position = SCNVector3(0, 3, 16)
                cameraNode.eulerAngles = SCNVector3(0, 0, 0)
            case .mouth:
                // Looking straight down into the upper spherical wormhole mouth in Universe A
                cameraNode.position = SCNVector3(0, halfLength + 7.0, 0.01)
                cameraNode.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
            }
            SCNTransaction.commit()
        }

        func dropShape(type: ShapeType) {
            guard let scene = sceneRef else { return }
            let halfL = SCNFloat(max(2.0, currentLength) / 2.0)
            let node: SCNNode
            switch type {
            case .sphere:
                node = SCNNode(geometry: SCNSphere(radius: 0.45))
            case .box:
                node = SCNNode(geometry: SCNBox(width: 0.65, height: 0.65, length: 0.65, chamferRadius: 0.05))
            case .torus:
                node = SCNNode(geometry: SCNTorus(ringRadius: 0.5, pipeRadius: 0.16))
            case .pyramid:
                node = SCNNode(geometry: SCNPyramid(width: 0.75, height: 0.75, length: 0.75))
            }
            if let mat = node.geometry?.firstMaterial {
                mat.diffuse.contents = PlatformColor(hue: CGFloat(Double.random(in: 0...1)), saturation: CGFloat(0.75), brightness: CGFloat(0.95), alpha: CGFloat(1))
                mat.metalness.contents = 0.3
                mat.roughness.contents = 0.3
            }

            // Spawn directly above the upper mouth of Universe A
            node.position = SCNVector3(
                SCNFloat.random(in: -0.8...0.8),
                halfL + 2.8,
                SCNFloat.random(in: -0.8...0.8)
            )
            node.physicsBody = SCNPhysicsBody(type: .dynamic, shape: nil)
            node.physicsBody?.mass = 1.0
            node.physicsBody?.restitution = 0.3
            node.physicsBody?.friction = 0.6
            scene.rootNode.addChildNode(node)
        }

        func resetDynamicContent() {
            sceneRef?.rootNode.childNodes
                .filter { $0.physicsBody?.type == .dynamic }
                .forEach { $0.removeFromParentNode() }
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            if currentAutoRotate {
                tunnelNode.eulerAngles.y += SCNFloat(0.006)
            }
        }

        private func rebuildTunnel() {
            tunnelNode.childNodes.forEach { $0.removeFromParentNode() }

            let verticalSegments = 48
            let radialSegments = 28
            let lengthF = SCNFloat(max(2.0, currentLength))
            let radiusF = SCNFloat(max(0.2, currentRadius))
            let sharpF = SCNFloat(min(max(currentSharpness, 0), 1))

            let (vertices, normals, indices) = buildVerticalRevolvedMesh(
                length: lengthF,
                radius: radiusF,
                sharpness: sharpF,
                shape: currentShape,
                verticalSegments: verticalSegments,
                radialSegments: radialSegments
            )

            let geo = geometryFrom(vertices: vertices, normals: normals, indices: indices)
            let meshNode = SCNNode(geometry: geo)

            let mat = SCNMaterial()
            mat.diffuse.contents = PlatformColor.systemTeal
            mat.emission.contents = PlatformColor(hue: CGFloat(0.55), saturation: CGFloat(0.8), brightness: CGFloat(0.7), alpha: CGFloat(0.35))
            mat.isDoubleSided = true
            mat.metalness.contents = 0.1
            mat.roughness.contents = 0.25
            mat.transparency = 0.72
            mat.blendMode = .alpha
            meshNode.geometry?.materials = [mat]

            tunnelNode.addChildNode(meshNode)

            // Accent Throat Neck Ring (at y = 0)
            let neckR = radiusF
            let neckRing = SCNNode(geometry: SCNTorus(ringRadius: CGFloat(neckR), pipeRadius: 0.05))
            neckRing.position = SCNVector3(0, 0, 0)
            let neckMat = SCNMaterial()
            neckMat.diffuse.contents = PlatformColor.white
            neckMat.emission.contents = PlatformColor.white
            neckRing.geometry?.materials = [neckMat]
            tunnelNode.addChildNode(neckRing)
        }

        private func buildVerticalRevolvedMesh(
            length: SCNFloat,
            radius: SCNFloat,
            sharpness: SCNFloat,
            shape: WormholeShape,
            verticalSegments: Int,
            radialSegments: Int
        ) -> ([SCNVector3], [SCNVector3], [Int32]) {
            var vertices: [SCNVector3] = []
            var normals: [SCNVector3] = []
            var indices: [Int32] = []

            let vSeg = max(8, verticalSegments)
            let rSeg = max(6, radialSegments)
            let halfL = length / 2
            let minR = max(SCNFloat(0.1), radius)
            let maxR = minR * (1.5 + 2.0 * sharpness)

            for i in 0...vSeg {
                let t = SCNFloat(i) / SCNFloat(vSeg) // 0 at top (+halfL), 1 at bottom (-halfL)
                let y = halfL - t * length
                let u = abs(2.0 * (Double(t) - 0.5)) // 0 at center, 1 at ends
                let r = SCNFloat(calculateWormholeRadius(u: u, minR: Double(minR), maxR: Double(maxR), sharpness: Double(sharpness), shape: shape))

                for j in 0..<rSeg {
                    let theta = (Double(j) / Double(rSeg)) * 2.0 * .pi
                    let cosT = SCNFloat(cos(theta))
                    let sinT = SCNFloat(sin(theta))
                    let x = cosT * r
                    let z = sinT * r
                    vertices.append(SCNVector3(x, y, z))
                    normals.append(SCNVector3(cosT, 0, sinT))
                }
            }

            for i in 0..<vSeg {
                for j in 0..<rSeg {
                    let a = Int32(i * rSeg + j)
                    let b = Int32(i * rSeg + (j + 1) % rSeg)
                    let c = Int32((i + 1) * rSeg + j)
                    let d = Int32((i + 1) * rSeg + (j + 1) % rSeg)
                    indices.append(contentsOf: [a, b, c, b, d, c])
                }
            }
            return (vertices, normals, indices)
        }

        private func geometryFrom(vertices: [SCNVector3], normals: [SCNVector3], indices: [Int32]) -> SCNGeometry {
            let vSource = SCNGeometrySource(vertices: vertices)
            let nSource = SCNGeometrySource(normals: normals)
            let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
            return SCNGeometry(sources: [vSource, nSource], elements: [element])
        }
    }
}
