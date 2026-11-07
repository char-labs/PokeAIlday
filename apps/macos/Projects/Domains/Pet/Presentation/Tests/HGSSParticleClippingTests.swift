import Foundation
import Testing
@testable import PetPresentation

struct HGSSParticleClippingTests {
    @Test func nearPlaneCreatesVerticesWithLinearlyClippedTextureAttributes() {
        let points: [HGSSParticleSimulation.Vector] = [
            .init(x: -4096, y: 4096, z: -2048), .init(x: 4096, y: 4096, z: -8192),
            .init(x: 4096, y: -4096, z: -8192), .init(x: -4096, y: -4096, z: -2048)
        ]
        let polygon = HGSSParticleClipping.clip(points, depths: 4096...16384)
        #expect(polygon.count == 4)
        #expect(polygon.allSatisfy { -$0.position.z >= 4096 })
        let intersections = polygon.filter { $0.position.z == -4096 }
        #expect(intersections.count == 2)
        #expect(intersections.allSatisfy { abs($0.uv.x - 1.0 / 3) < 0.00000001 })
    }

    @Test func farPlaneRejectsOnlyOutsidePortionAndWhollyOutsideQuads() {
        let points: [HGSSParticleSimulation.Vector] = [
            .init(x: -4096, y: 4096, z: -8192), .init(x: 4096, y: 4096, z: -24576),
            .init(x: 4096, y: -4096, z: -24576), .init(x: -4096, y: -4096, z: -8192)
        ]
        let polygon = HGSSParticleClipping.clip(points, depths: 4096...16384)
        #expect(polygon.count == 4)
        #expect(polygon.allSatisfy { -$0.position.z <= 16384 })
        let rejected = HGSSParticleClipping.clip(points.map { .init(x: $0.x, y: $0.y, z: 0) }, depths: 4096...16384)
        #expect(rejected.isEmpty)
    }

    @Test func rasterTextureAttributesUseReciprocalDepthRatherThanAffineInterpolation() throws {
        let vertices: [HGSSParticleClipping.Vertex] = [
            .init(position: .init(z: -4096), uv: .zero),
            .init(position: .init(z: -8192), uv: .init(x: 1, y: 0)),
            .init(position: .init(z: -8192), uv: .init(x: 0, y: 1))
        ]
        let screen = [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1)]
        let perspective = try #require(HGSSParticleClipping.textureCoordinate(at: .init(x: 0.25, y: 0.25),
            screen: screen, vertices: vertices, perspective: true))
        #expect(abs(perspective.x - 1.0 / 6) < 0.00000001)
        #expect(abs(perspective.y - 1.0 / 6) < 0.00000001)
        let orthographic = try #require(HGSSParticleClipping.textureCoordinate(at: .init(x: 0.25, y: 0.25),
            screen: screen, vertices: vertices, perspective: false))
        #expect(orthographic == CGPoint(x: 0.25, y: 0.25))
    }

    @Test func unclippedQuadKeepsOriginalCornerCoordinatesAndTextureOrder() throws {
        let projection = HGSSParticleProjection()
        let views = try #require(projection.viewQuad(position: .init(), baseScale: 1, aspectRatio: 4096))
        let clipped = HGSSParticleClipping.clip(views, depths: projection.clipDepths)
        #expect(clipped.map(\.position) == views)
        #expect(clipped.map(\.uv) == [.init(x: 0, y: 0), .init(x: 1, y: 0), .init(x: 1, y: 1), .init(x: 0, y: 1)])
        let corners = try #require(projection.quad(position: .init(), baseScale: 1, aspectRatio: 4096))
        #expect(corners == [CGPoint(x: 208, y: 144), .init(x: 304, y: 144), .init(x: 304, y: 240), .init(x: 208, y: 240)])
    }
}
