import SwiftUI
import UIKit

/// Which tutorial a sketch follows and how far the artist has got. Saved with
/// the document, so reopening the sketch resumes at the same step.
struct TutorialProgress: Codable, Equatable {
    var id: String
    var step: Int = 0
    /// The dashed guide on the canvas is shown.
    var showsGuide: Bool = true
}

enum TutorialTool { case brush, fill }

/// One shape of the finished picture, in a unit square (0…1, y down) that is
/// fitted into the middle of the canvas.
struct TutorialShape {
    var path: CGPath
    var fillHex: String?
    var strokeHex: String?
    /// Paint order in the finished picture (low = behind).
    var z: Double = 0
    /// Covers the whole canvas (a background colour), not the unit square.
    var fullCanvas = false
}

struct TutorialStep {
    var title: String
    var text: String
    /// Colours for this step, the first is selected when the step opens.
    var colors: [String]
    var tool: TutorialTool = .brush
    var shapes: [TutorialShape]
}

struct Tutorial: Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var steps: [TutorialStep]

    static let all: [Tutorial] = [.panda]
    static func named(_ id: String) -> Tutorial? { all.first { $0.id == id } }

    /// The square the unit shapes are fitted into, in a canvas of `size`.
    static func frame(in size: CGSize) -> CGRect {
        let side = min(size.width, size.height) * 0.94
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    /// A shape's path in a canvas (or display area) of `size`.
    static func path(_ shape: TutorialShape, in size: CGSize) -> CGPath {
        if shape.fullCanvas { return CGPath(rect: CGRect(origin: .zero, size: size), transform: nil) }
        let f = frame(in: size)
        var t = CGAffineTransform(translationX: f.minX, y: f.minY).scaledBy(x: f.width, y: f.height)
        return shape.path.copy(using: &t) ?? shape.path
    }

    /// The picture as it looks once steps 0…`step` are done.
    func image(throughStep step: Int, size: CGSize, background: UIColor = .white) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let shapes = steps.prefix(step + 1).flatMap(\.shapes).sorted { $0.z < $1.z }
        let line = Tutorial.frame(in: size).width * 0.011
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            background.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for shape in shapes {
                let path = Tutorial.path(shape, in: size)
                if let hex = shape.fillHex {
                    cg.addPath(path)
                    cg.setFillColor(UIColor(hex: hex).cgColor)
                    cg.fillPath()
                }
                if let hex = shape.strokeHex {
                    cg.addPath(path)
                    cg.setStrokeColor(UIColor(hex: hex).cgColor)
                    cg.setLineWidth(line)
                    cg.strokePath()
                }
            }
        }
    }
}

// MARK: - Shape helpers

private func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, tilt degrees: CGFloat = 0) -> CGPath {
    var t = CGAffineTransform(translationX: cx, y: cy).rotated(by: degrees * .pi / 180)
    return CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2), transform: &t)
}

private func shape(_ path: CGPath, fill: String? = nil, stroke: String? = nil, z: Double = 0) -> TutorialShape {
    TutorialShape(path: path, fillHex: fill, strokeHex: stroke, z: z)
}

// MARK: - Cute Panda

extension Tutorial {
    private static let black = "#1F1F24"
    private static let white = "#FFFFFF"
    private static let pink = "#FF9EB5"
    private static let green = "#5DBB63"
    private static let leaf = "#8BD17C"
    private static let darkGreen = "#3E8E41"
    private static let sky = "#CDEFE0"
    private static let grass = "#A8DFA0"

    static let panda: Tutorial = {
        // Mouth: a short line down from the nose, then a smile to each side.
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: 0.5, y: 0.492))
        mouth.addLine(to: CGPoint(x: 0.5, y: 0.512))
        mouth.addQuadCurve(to: CGPoint(x: 0.452, y: 0.514), control: CGPoint(x: 0.478, y: 0.545))
        mouth.move(to: CGPoint(x: 0.5, y: 0.512))
        mouth.addQuadCurve(to: CGPoint(x: 0.548, y: 0.514), control: CGPoint(x: 0.522, y: 0.545))

        // Bamboo: a slanted stalk with two joints and two leaves.
        let a = CGPoint(x: 0.615, y: 0.86), b = CGPoint(x: 0.80, y: 0.50)
        let len = hypot(b.x - a.x, b.y - a.y)
        let n = CGPoint(x: -(b.y - a.y) / len * 0.019, y: (b.x - a.x) / len * 0.019)
        let stalk = CGMutablePath()
        stalk.move(to: CGPoint(x: a.x + n.x, y: a.y + n.y))
        stalk.addLine(to: CGPoint(x: b.x + n.x, y: b.y + n.y))
        stalk.addLine(to: CGPoint(x: b.x - n.x, y: b.y - n.y))
        stalk.addLine(to: CGPoint(x: a.x - n.x, y: a.y - n.y))
        stalk.closeSubpath()
        let joints = CGMutablePath()
        for t in [CGFloat(0.36), 0.70] {
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            joints.move(to: CGPoint(x: p.x + n.x, y: p.y + n.y))
            joints.addLine(to: CGPoint(x: p.x - n.x, y: p.y - n.y))
        }
        func leafPath(from p: CGPoint, to q: CGPoint, bulge: CGFloat) -> CGPath {
            let m = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
            let d = CGPoint(x: -(q.y - p.y) * bulge, y: (q.x - p.x) * bulge)
            let path = CGMutablePath()
            path.move(to: p)
            path.addQuadCurve(to: q, control: CGPoint(x: m.x + d.x, y: m.y + d.y))
            path.addQuadCurve(to: p, control: CGPoint(x: m.x - d.x, y: m.y - d.y))
            return path
        }
        let leafA = leafPath(from: CGPoint(x: 0.795, y: 0.52), to: CGPoint(x: 0.905, y: 0.43), bulge: 0.32)
        let leafB = leafPath(from: CGPoint(x: 0.775, y: 0.56), to: CGPoint(x: 0.90, y: 0.58), bulge: 0.30)

        return Tutorial(id: "panda", title: "Cute Panda", subtitle: "10 easy steps, with colours", steps: [
            TutorialStep(
                title: "Head",
                text: "Draw a big round head in the upper middle of the page. A slightly wide circle looks cutest. Follow the dashed guide.",
                colors: [black],
                shapes: [shape(oval(0.5, 0.38, 0.27, 0.235), fill: white, stroke: black)]),
            TutorialStep(
                title: "Ears",
                text: "Add a round ear on each side at the top of the head. Then choose Fill and tap inside each ear to colour it black.",
                colors: [black],
                shapes: [shape(oval(0.285, 0.185, 0.095, 0.09), fill: black, stroke: black, z: -1),
                         shape(oval(0.715, 0.185, 0.095, 0.09), fill: black, stroke: black, z: -1)]),
            TutorialStep(
                title: "Eye patches",
                text: "Draw two egg shapes that lean towards the nose. Fill them black: these are the panda's famous eye patches.",
                colors: [black],
                shapes: [shape(oval(0.385, 0.385, 0.066, 0.088, tilt: 22), fill: black, stroke: black, z: 1),
                         shape(oval(0.615, 0.385, 0.066, 0.088, tilt: -22), fill: black, stroke: black, z: 1)]),
            TutorialStep(
                title: "Shiny eyes",
                text: "Pick white and paint a round eye inside each patch. Switch to black for a small pupil, then add a tiny white sparkle.",
                colors: [white, black],
                shapes: [shape(oval(0.393, 0.378, 0.031, 0.031), fill: white, z: 2),
                         shape(oval(0.607, 0.378, 0.031, 0.031), fill: white, z: 2),
                         shape(oval(0.397, 0.382, 0.017, 0.017), fill: black, z: 3),
                         shape(oval(0.603, 0.382, 0.017, 0.017), fill: black, z: 3),
                         shape(oval(0.403, 0.374, 0.006, 0.006), fill: white, z: 4),
                         shape(oval(0.609, 0.374, 0.006, 0.006), fill: white, z: 4)]),
            TutorialStep(
                title: "Nose and smile",
                text: "Draw a small oval nose between the eyes and colour it in. Add a short line down and a little smile on each side.",
                colors: [black],
                shapes: [shape(oval(0.5, 0.473, 0.03, 0.02), fill: black, stroke: black, z: 2),
                         shape(mouth, stroke: black, z: 2)]),
            TutorialStep(
                title: "Rosy cheeks",
                text: "Pick pink and add a soft oval on each cheek, just under the eye patches. Fill them in.",
                colors: [pink],
                shapes: [shape(oval(0.315, 0.468, 0.044, 0.028), fill: pink, z: 2),
                         shape(oval(0.685, 0.468, 0.044, 0.028), fill: pink, z: 2)]),
            TutorialStep(
                title: "Body",
                text: "Back to black. Draw a round, chubby body under the head. Leave the tummy white.",
                colors: [black],
                shapes: [shape(oval(0.5, 0.735, 0.215, 0.185), fill: white, stroke: black, z: -3)]),
            TutorialStep(
                title: "Arms and feet",
                text: "Draw two arms hugging the tummy and two oval feet at the bottom. Fill them black, then add pink paw pads on the feet.",
                colors: [black, pink],
                shapes: [shape(oval(0.31, 0.68, 0.062, 0.105, tilt: 25), fill: black, stroke: black, z: 6),
                         shape(oval(0.69, 0.68, 0.062, 0.105, tilt: -25), fill: black, stroke: black, z: 6),
                         shape(oval(0.385, 0.90, 0.088, 0.058), fill: black, stroke: black, z: 5),
                         shape(oval(0.615, 0.90, 0.088, 0.058), fill: black, stroke: black, z: 5),
                         shape(oval(0.385, 0.905, 0.034, 0.026), fill: pink, z: 7),
                         shape(oval(0.615, 0.905, 0.034, 0.026), fill: pink, z: 7)]),
            TutorialStep(
                title: "Bamboo snack",
                text: "Pick green and draw a slanted bamboo stalk in the panda's paw. Fill it, add two dark joints and two light green leaves.",
                colors: [green, darkGreen, leaf],
                shapes: [shape(stalk, fill: green, stroke: darkGreen, z: 5.5),
                         shape(joints, stroke: darkGreen, z: 5.6),
                         shape(leafA, fill: leaf, stroke: darkGreen, z: 5.4),
                         shape(leafB, fill: leaf, stroke: darkGreen, z: 5.4)]),
            TutorialStep(
                title: "Background",
                text: "Choose Fill, pick a soft colour and tap the empty paper around your panda. Add a patch of grass, then sign your drawing!",
                colors: [sky, grass],
                tool: .fill,
                shapes: [TutorialShape(path: CGPath(rect: .zero, transform: nil), fillHex: sky, z: -10, fullCanvas: true),
                         shape(oval(0.5, 0.945, 0.44, 0.05), fill: grass, z: -9)]),
        ])
    }()
}
