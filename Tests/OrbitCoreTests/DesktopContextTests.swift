import Testing
import OrbitCore

private let primary = Bounds(x: 0, y: 0, width: 1440, height: 900)
private let secondary = Bounds(x: -1920, y: -180, width: 1920, height: 1080)
private let toolbar = Bounds(x: 120, y: 15, width: 480, height: 36)

@Test func floatingWindowDoesNotHideFullScreenWindow() {
    for windows in [[toolbar, secondary], [secondary, toolbar]] {
        #expect(InputPolicy.fullScreenState(native: false, windows: windows, screens: [primary, secondary]) == true)
    }
    #expect(InputPolicy.fullScreenState(native: nil, windows: [toolbar], screens: [primary]) == false)
}

@Test func windowlessFrontAppCanInvokeRing() {
    var policy = InputPolicy()
    policy.authorized = true
    policy.frontID = "org.example.Editor"
    policy.fullScreen = InputPolicy.fullScreenState(native: nil, windows: [], screens: [primary])
    #expect(policy.fullScreen == false)
    #expect(policy.allowed)
}

@Test func missingWindowListFallsBackToAccessibility() {
    #expect(InputPolicy.fullScreenState(native: nil, windows: nil, screens: [primary]) == nil)
    #expect(InputPolicy.fullScreenState(native: false, windows: nil, screens: [primary]) == false)
    #expect(InputPolicy.fullScreenState(native: true, windows: nil, screens: [primary]) == true)
    #expect(InputPolicy.fullScreenState(native: true, windows: [], screens: [primary]) == true)
}

@Test func fullScreenToleranceChecksAllFourEdges() {
    let within = Bounds(x: -2, y: 2, width: 1444, height: 896)
    let outside = Bounds(x: 2, y: 0, width: 1441, height: 900)
    #expect(InputPolicy.fullScreenState(native: nil, windows: [within], screens: [primary]) == true)
    #expect(InputPolicy.fullScreenState(native: nil, windows: [outside], screens: [primary]) == false)
}

@Test func quartzOriginIsRelativeToMainDisplayFrame() {
    let main = Bounds(x: -200, y: 75, width: 1440, height: 900)
    let quartzOrigin = Point(x: 100, y: -50)
    #expect(Geometry.appPoint(quartzOrigin, main: main, quartzOrigin: quartzOrigin) == Point(x: -200, y: 975))
    let otherScreen = Point(x: -250.5, y: -140.25)
    #expect(Geometry.appPoint(otherScreen, main: main, quartzOrigin: quartzOrigin) == Point(x: -550.5, y: 1065.25))
}
