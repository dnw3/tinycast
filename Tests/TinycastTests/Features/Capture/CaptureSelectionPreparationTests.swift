import Testing
import Foundation

@testable import Tinycast

struct CaptureSelectionPreparationTests {
    @Test(.timeLimit(.minutes(5))) static func regressionScenarios() {
        let first = CaptureSelectionPreparation.Selection.region(CGRect(x: 1, y: 2, width: 30, height: 40), .region)
        let last = CaptureSelectionPreparation.Selection.region(CGRect(x: 3, y: 4, width: 50, height: 60), .screen)
        var pending = CaptureSelectionPreparation()
        #expect({ pending.deferSelection(first) }())
        #expect({ pending.deferSelection(last) }())
        #expect(pending.pending == last && !pending.ready)
        #expect({ pending.finish() == last && pending.ready && pending.pending == nil }())
        #expect({ !pending.deferSelection(first) }())
        #expect({ pending.finish() == nil }())
        var cancelled = CaptureSelectionPreparation()
        #expect({ cancelled.deferSelection(first) }())
        cancelled.cancel()
        #expect({ cancelled.finish() == nil && !cancelled.ready }())
        #expect({ cancelled.deferSelection(last) && cancelled.pending == nil }())
        var window = CaptureSelectionPreparation()
        #expect({ window.deferSelection(.window(42)) }())
        #expect({ window.finish() == .window(42) }())
        var displays = CaptureSelectionPreparation()
        let across = CaptureSelectionPreparation.Selection.displays(CGRect(x: -100, y: 0, width: 400, height: 300))
        #expect({ displays.deferSelection(across) }())
        #expect({ displays.finish() == across }())
        var switched = CaptureSelectionPreparation()
        #expect({ switched.deferSelection(first) }())
        switched.discardSelection()
        #expect({ switched.finish() == nil }())
        print("Selection before source readiness: last region, window, scope change and cancellation passed")
    }
}
