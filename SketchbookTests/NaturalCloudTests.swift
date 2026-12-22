import XCTest
import PencilKit
import UIKit
@testable import Sketchbook

final class NaturalCloudTests: XCTestCase {
    func testCloudTextureRepeatsAndBuildsWithDensity() throws {
        let brush = try XCTUnwrap(BrushType(rawValue: "naturalCloud"))
        XCTAssertTrue(BrushType.brushes(in: .elements).contains(brush))
        XCTAssertFalse(brush.drawsDirect)
        XCTAssertTrue(BrushType(rawValue: "clouds")?.isStamp == true)
        let line = StampEngine.solid(points: [.zero, CGPoint(x: 120, y: 0)], color: .blue, width: 30)
        var settings = BrushSettings.defaults(for: brush)
        func draw() -> [PKStroke] {
            StrokeEffects.apply(settings.effects(for: brush), to: [line])
        }
        settings.cloudDensity = 0.2
        let light = draw()
        XCTAssertEqual(light.count, 16)
        XCTAssertEqual(light.first?.ink.inkType, .crayon)
        XCTAssertEqual(light.last?.ink.inkType, .pencil)
        settings.cloudDensity = 1
        let dense = draw()
        for (a, b) in zip(light, dense) {
            XCTAssertEqual(a.path.map(\.location), b.path.map(\.location))
            XCTAssertLessThan(a.ink.color.cgColor.alpha, b.ink.color.cgColor.alpha)
        }
        settings.cloudSoftness = 0
        let edge = try XCTUnwrap(draw().last)
        XCTAssertGreaterThan(edge.ink.color.cgColor.alpha, try XCTUnwrap(dense.last).ink.color.cgColor.alpha)
        let preset = BrushPreset(name: "Mist", brush: brush, settings: settings)
        XCTAssertEqual(try BrushPreset.decode(JSONEncoder().encode(preset)).settings, settings)
        settings.cloudSoftness = 2
        let invalid = BrushPreset(name: "Invalid", brush: brush, settings: settings)
        XCTAssertThrowsError(try BrushPreset.decode(JSONEncoder().encode(invalid)))
    }

    func testPressureMakesCloudWiderAndDenser() throws {
        let brush = try XCTUnwrap(BrushType(rawValue: "naturalCloud"))
        func draw(_ force: CGFloat) throws -> PKStrokePoint {
            let points = (0...4).map { i in
                PKStrokePoint(location: CGPoint(x: i * 20, y: 20), timeOffset: Double(i) / 60,
                              size: CGSize(width: 32, height: 32), opacity: 1, force: force,
                              azimuth: 0, altitude: .pi / 2)
            }
            let raw = PKStroke(ink: PKInk(.pen, color: .blue),
                               path: PKStrokePath(controlPoints: points, creationDate: Date()))
            let line = BrushDynamicsEngine.apply(raw, brush.dynamics, taper: 0, absolutePressure: true)
            return try XCTUnwrap(StrokeEffects.apply(brush.effects, to: [line]).first?.path.first)
        }
        let light = try draw(0.1), firm = try draw(1)
        XCTAssertGreaterThan(firm.size.width, light.size.width)
        XCTAssertGreaterThan(firm.opacity, light.opacity)
    }
}
