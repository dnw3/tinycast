import Testing
import AppKit

@testable import Tinycast

@MainActor
struct CaptureSessionTests {
    @Test(.timeLimit(.minutes(5))) static func regressionScenarios() async {
        let workspace = NotificationCenter(), application = NotificationCenter(), distributed = NotificationCenter()
        let (events, continuation) = AsyncStream<String>.makeStream()
        var received: [String] = []
        var observer: CaptureSessionObserver? = CaptureSessionObserver(
            workspace: workspace, application: application, distributed: distributed
        ) { reason in
            received.append(reason)
            continuation.yield(reason)
        }
        let hasObserver = { [weak observer] in observer != nil }
        var iterator = events.makeAsyncIterator()
        application.post(name: CaptureSessionObserver.screenLocked, object: nil)
        let cases: [(NotificationCenter, Notification.Name, String)] = [
            (distributed, CaptureSessionObserver.screenLocked, "Screen locked"),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, "Session inactive"),
            (workspace, NSWorkspace.screensDidSleepNotification, "Display sleeping"),
            (workspace, NSWorkspace.willSleepNotification, "System sleeping"),
            (application, NSApplication.didChangeScreenParametersNotification, "Display changed")
        ]
        for (center, name, reason) in cases {
            center.post(name: name, object: nil)
            let delivered = await iterator.next()
            #expect(delivered == reason)
        }
        #expect(received.count == cases.count)
        distributed.post(name: CaptureSessionObserver.screenLocked, object: nil)
        observer = nil
        #expect(!hasObserver())
        continuation.finish()
        let finished = await iterator.next()
        #expect(finished == nil)
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        await Task.yield()
        #expect(received.count == cases.count, "a stopped observer delivered a stale interruption")
        print("Capture lock, sleep, session and display interruption routing and observer release passed")
    }
}
