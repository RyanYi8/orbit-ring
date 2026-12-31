import Testing
import OrbitCore

@Test func deadZoneAndNorth() {
    #expect(Geometry.sector(dx: 0, dy: Geometry.dead) == nil)
    #expect(Geometry.sector(dx: 0, dy: Geometry.dead + 1) == 0)
}
