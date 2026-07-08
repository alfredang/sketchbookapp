import SwiftUI
import RealityKit
import ARKit
import Combine

/// Renders the flattened sketch as a textured plane you can place on a detected
/// surface in the real world. Tap to drop the artwork onto a surface.
struct ARSketchView: UIViewRepresentable {
    let image: UIImage
    /// Physical width of the placed artwork, in metres.
    var physicalWidth: Float = 0.4

    func makeCoordinator() -> Coordinator { Coordinator(image: image, physicalWidth: physicalWidth) }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        #if !targetEnvironment(simulator)
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        config.environmentTexturing = .automatic
        arView.session.run(config)
        #endif
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handleTap(_:)))
        arView.addGestureRecognizer(tap)
        context.coordinator.arView = arView
        context.coordinator.startPreview() // floating preview until placed
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        coordinator.updateSub = nil
        uiView.session.pause()
    }

    final class Coordinator: NSObject {
        weak var arView: ARView?
        let image: UIImage
        let physicalWidth: Float

        /// The floating preview entity + its subscription that keeps it locked in
        /// front of the camera. `nil` once the artwork has been placed.
        private var previewEntity: ModelEntity?
        private var previewAnchor: AnchorEntity?
        var updateSub: Cancellable?

        init(image: UIImage, physicalWidth: Float) {
            self.image = image
            self.physicalWidth = physicalWidth
        }

        private func makeSketchEntity() -> ModelEntity? {
            guard let cg = image.cgImage,
                  let texture = try? TextureResource.generate(
                    from: cg, options: .init(semantic: .color)) else { return nil }
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(texture))
            material.blending = .transparent(opacity: 1.0)

            let aspect = Float(image.size.height / max(image.size.width, 1))
            let mesh = MeshResource.generatePlane(width: physicalWidth,
                                                  height: physicalWidth * aspect)
            return ModelEntity(mesh: mesh, materials: [material])
        }

        /// Floating preview ~0.6 m in front of the camera. The transform is driven
        /// from the render loop (`SceneEvents.Update`) using the live camera pose,
        /// rather than an `AnchorEntity(.camera)` — the latter lags the rendered
        /// camera by a frame and makes the plane visibly swim / jump as you move.
        func startPreview() {
            guard let arView, let entity = makeSketchEntity() else { return }
            let anchor = AnchorEntity(world: .zero)
            anchor.addChild(entity)
            arView.scene.anchors.append(anchor)
            previewEntity = entity
            previewAnchor = anchor

            updateSub = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
                guard let self, let arView = self.arView, let entity = self.previewEntity else { return }
                let cam = arView.cameraTransform
                // Camera looks down its local -Z; column 2 is +Z (toward the viewer).
                let back = cam.matrix.columns.2
                let forward = -simd_float3(back.x, back.y, back.z)
                entity.setPosition(cam.translation + forward * 0.6, relativeTo: nil)
                entity.orientation = cam.rotation // face the camera
            }
        }

        /// Stop the floating preview once the artwork is anchored to the world.
        private func endPreview() {
            updateSub?.cancel()
            updateSub = nil
            if let previewAnchor { arView?.scene.anchors.remove(previewAnchor) }
            previewEntity = nil
            previewAnchor = nil
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let arView, let entity = makeSketchEntity() else { return }
            #if !targetEnvironment(simulator)
            let location = gesture.location(in: arView)
            if let result = arView.raycast(from: location,
                                           allowing: .estimatedPlane,
                                           alignment: .any).first {
                endPreview()
                let anchor = AnchorEntity(world: result.worldTransform)
                // Lay the plane flat onto the detected surface.
                entity.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
                anchor.addChild(entity)
                arView.scene.anchors.append(anchor)
            }
            #endif
        }
    }
}
