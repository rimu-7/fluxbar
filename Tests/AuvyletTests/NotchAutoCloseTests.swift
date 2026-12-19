import Testing
@testable import Auvylet

struct NotchAutoCloseTests {
    @Test func continuousMovementOutsideDoesNotExtendTheDeadline() {
        var state = NotchAutoCloseState()
        let result0 = state.shouldClose(inside: true, blocked: false, uptime: 9)
        #expect(!result0)
        let result1 = state.shouldClose(inside: false, blocked: false, uptime: 10)
        #expect(!result1)
        let result2 = state.shouldClose(inside: false, blocked: false, uptime: 10.2)
        #expect(!result2)
        let result3 = state.shouldClose(inside: false, blocked: false, uptime: 10.4)
        #expect(result3)
    }

    @Test func reenteringRequiresAnotherCompleteExitDelay() {
        var state = NotchAutoCloseState()
        let result4 = state.shouldClose(inside: false, blocked: false, uptime: 10)
        #expect(!result4)
        let result5 = state.shouldClose(inside: true, blocked: false, uptime: 10.3)
        #expect(!result5)
        let result6 = state.shouldClose(inside: false, blocked: false, uptime: 11)
        #expect(!result6)
        let result7 = state.shouldClose(inside: false, blocked: false, uptime: 11.2)
        #expect(!result7)
        let result8 = state.shouldClose(inside: false, blocked: false, uptime: 11.4)
        #expect(result8)
    }

    @Test func pinOrDragPreventsClosingAndResetsTheDeadline() {
        var state = NotchAutoCloseState()
        let result9 = state.shouldClose(inside: true, blocked: false, uptime: 9)
        #expect(!result9)
        let result10 = state.shouldClose(inside: false, blocked: false, uptime: 10)
        #expect(!result10)
        let result11 = state.shouldClose(inside: false, blocked: true, uptime: 20)
        #expect(!result11)
        let result12 = state.shouldClose(inside: false, blocked: false, uptime: 21)
        #expect(!result12)
        let result13 = state.shouldClose(inside: false, blocked: false, uptime: 21.4)
        #expect(result13)
    }

    @Test func keyboardOpeningWaitsForPointerEntryBeforeClosing() {
        var state = NotchAutoCloseState()
        let result14 = state.shouldClose(inside: false, blocked: false, uptime: 10)
        #expect(!result14)
        let result15 = state.shouldClose(inside: false, blocked: false, uptime: 20)
        #expect(!result15)
        let result16 = state.shouldClose(inside: true, blocked: false, uptime: 21)
        #expect(!result16)
        let result17 = state.shouldClose(inside: false, blocked: false, uptime: 22)
        #expect(!result17)
        let result18 = state.shouldClose(inside: false, blocked: false, uptime: 22.4)
        #expect(result18)
    }
}
