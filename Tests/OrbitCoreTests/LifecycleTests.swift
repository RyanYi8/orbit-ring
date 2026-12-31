import Testing
import OrbitCore

@Test func displayOwnershipIncludingTopEdge() {
    let screens = [Bounds(x: 0, y: 0, width: 1440, height: 900),
                   Bounds(x: -1024, y: 0, width: 1024, height: 768),
                   Bounds(x: 0, y: 900, width: 1920, height: 1080),
                   Bounds(x: 0, y: -1080, width: 1920, height: 1080)]
    #expect(Bounds.display(at: Point(x: -1, y: 200), frames: screens) == 1)
    #expect(Bounds.display(at: Point(x: 0, y: 200), frames: screens) == 0)
    #expect(Bounds.display(at: Point(x: 0, y: 900), frames: screens) == 0)
    #expect(Bounds.display(at: Point(x: 0, y: 901), frames: screens) == 2)
    #expect(Bounds.display(at: Point(x: 0, y: -20), frames: screens) == 3)
    #expect(Bounds.display(at: Point(x: 0, y: -1080), frames: screens) == 3)
    #expect(Bounds.display(at: Point(x: 2000, y: 0), frames: screens) == nil)
    for scale in [1.0, 2.0] {
        let point = Point(x: -500 * scale / scale, y: 420 * scale / scale)
        #expect(Geometry.appPoint(point, main: screens[0]) == Point(x: -500, y: 480))
    }
}

@Test func stalePresentationDoesNotCloseNewRing() {
    var state = Presentation()
    let oldOpen = state.update(visible: true)
    let oldClose = state.update(visible: false)
    #expect(!state.matches(oldOpen, visible: true))
    let newOpen = state.update(visible: true)
    #expect(!state.matches(oldClose, visible: false))
    #expect(state.matches(newOpen, visible: true))
}

@Test func lateResultDoesNotUpdateReplacedSlot() {
    let item = Slot(name: "A", target: .file("/local/example"))
    var config = Config()
    config.set(item, at: 2)
    let ticket = SlotTicket(index: 2, item: item, revision: 7)
    #expect(ticket.matches(config, revision: 7))
    config.swap(2, 1)
    #expect(!ticket.matches(config, revision: 7))
    config.swap(2, 1)
    #expect(!ticket.matches(config, revision: 9))
}

@Test func interruptNeverConfirms() throws {
    let p = Point(x: 400, y: 400)
    let frame = Bounds(x: 0, y: 0, width: 900, height: 900)
    let placement = try #require(Placement(cursor: p, visible: frame))
    for mode in [Mode.click, .hold] {
        var policy = InputPolicy()
        policy.authorized = true
        policy.frontID = "org.editor"
        policy.fullScreen = false
        var denied = [InputPolicy]()
        var revoked = policy; revoked.authorized = false; denied.append(revoked)
        var locked = policy; locked.active = false; denied.append(locked)
        var changed = policy; changed.excluded = ["org.other"]; changed.frontID = "org.other"; denied.append(changed)
        for state in denied {
            var session = RingSession(placement: placement, mode: mode, occupied: [0])
            let target = Point(x: 400, y: 490)
            session.move(target)
            #expect(!state.allowed)
            if !state.allowed { #expect(session.cancel() == .cancel) }
            #expect(session.finish(at: target, mouse: mode == .click) == .none)
        }
    }
}

@Test func idleMouseDisableIsIgnoredWithoutConsumingKeyboardRetries() {
    var health = TapRecovery()
    for reason in [TapRecovery.Reason.userInput, .timeout] {
        #expect(health.disabled(kind: .mouse, reason: reason, mouseExpectedEnabled: false,
                                trusted: false, now: 0) == .ignore)
    }
    for time in [1.0, 2.0] {
        #expect(health.disabled(kind: .keyboard, reason: .timeout, mouseExpectedEnabled: false,
                                trusted: true, now: time) == .reenableKeyboard)
    }
}

@Test func activeMouseDisableOnlyCancelsMouseSession() {
    var health = TapRecovery()
    for reason in [TapRecovery.Reason.timeout, .userInput] {
        #expect(health.disabled(kind: .mouse, reason: reason, mouseExpectedEnabled: true,
                                trusted: false, now: 0) == .cancelMouseSession)
    }
    #expect(health.disabled(kind: .keyboard, reason: .userInput, mouseExpectedEnabled: false,
                            trusted: true, now: 1) == .reenableKeyboard)
}

@Test func sporadicKeyboardTimeoutsDoNotAccumulate() {
    var health = TapRecovery()
    for time in [0.0, 6, 12, 18, 19, 23.01] {
        #expect(health.disabled(kind: .keyboard, reason: .timeout, mouseExpectedEnabled: false,
                                trusted: true, now: time) == .reenableKeyboard)
    }
}

@Test func normalKeyboardInputRestoresRetryBudget() {
    var health = TapRecovery()
    for _ in 0..<4 {
        for reason in [TapRecovery.Reason.timeout, .userInput] {
            #expect(health.disabled(kind: .keyboard, reason: reason, mouseExpectedEnabled: false,
                                    trusted: true, now: 1) == .reenableKeyboard)
        }
        health.keyboardEventReceived()
    }
}

@Test func threeKeyboardInterruptionsInFiveSecondsFail() {
    for lastReason in [TapRecovery.Reason.timeout, .userInput] {
        var health = TapRecovery()
        for time in [0.0, 2.0] {
            #expect(health.disabled(kind: .keyboard, reason: .timeout, mouseExpectedEnabled: true,
                                    trusted: true, now: time) == .reenableKeyboard)
        }
        #expect(health.disabled(kind: .mouse, reason: .userInput, mouseExpectedEnabled: false,
                                trusted: true, now: 3) == .ignore)
        #expect(health.disabled(kind: .keyboard, reason: lastReason, mouseExpectedEnabled: false,
                                trusted: true, now: 5) == .fail)
    }
}

@Test func untrustedKeyboardFailsImmediately() {
    for reason in [TapRecovery.Reason.timeout, .userInput] {
        var health = TapRecovery()
        #expect(health.disabled(kind: .keyboard, reason: reason, mouseExpectedEnabled: false,
                                trusted: false, now: 0) == .fail)
    }
}

@Test func unmatchedModifiersAndLostUp() {
    var keys = KeyOwnership()
    let binding = HotKey(49, [.option, .shift])
    #expect(keys.down(49, flags: [.option], repeated: false, binding: binding, allowed: true, isOpen: false) == .pass)
    #expect(keys.down(49, flags: [.option, .shift], repeated: false, binding: binding, allowed: true, isOpen: false) == .begin)
    keys.cancel()
    #expect(keys.down(49, flags: [], repeated: false, binding: binding, allowed: false, isOpen: false) == .pass)
    #expect(keys.up(49) == .pass)
}
