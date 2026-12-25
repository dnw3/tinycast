import Testing
import Foundation
import CoreGraphics

@testable import Tinycast

struct CaptureToolbarConfigurationTests {
    @Test(.timeLimit(.minutes(5))) static func regressionScenarios() throws {
        let suite = "capture-toolbar-test-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let encoder = JSONEncoder()
        let old: Set<CaptureToolbarItem> = [.annotation(.pen), .scanCodes]
        let legacy = try encoder.encode(old)
        let upgraded = CaptureToolbarConfiguration(data: legacy)
        #expect(upgraded.items.intersection(old) == old)
        #expect(!upgraded.items.contains(.annotation(.arrow)))
        #expect(upgraded.items.contains(.annotation(.select)))
        #expect(upgraded.items.contains(.action(.scroll)))
        #expect(!upgraded.items.contains(.action(.record)))
        defaults.set(try encoder.encode(upgraded), forKey: "toolbar")
        #expect(CaptureToolbarConfiguration(data: defaults.data(forKey: "toolbar")).items == upgraded.items)
        let hiddenActions = CaptureToolbarConfiguration(items: old)
        defaults.set(try encoder.encode(hiddenActions), forKey: "toolbar")
        let reopened = CaptureToolbarConfiguration(data: defaults.data(forKey: "toolbar"))
        #expect(reopened.items == old.union([.annotation(.select)]))
        #expect(reopened.items.allSatisfy { !$0.isAction })
        #expect(CaptureToolbarConfiguration(data: nil).items == CaptureToolbarItem.standard)
        #expect(CaptureToolbarConfiguration(data: Data("broken".utf8)).items == CaptureToolbarItem.standard)
        #expect(CaptureToolbarConfiguration(data: Data(repeating: 0, count: 8193)).items == CaptureToolbarItem.standard)
        let all = Set(CaptureToolbarItem.all)
        let censor = CaptureToolbarConfiguration(items: [.annotation(.blur), .annotation(.erase)],
            order: [.annotation(.pen), .annotation(.erase), .annotation(.blur)])
        #expect(censor.items == [.annotation(.select), .annotation(.cover)])
        #expect(censor.order.prefix(3) == [.annotation(.select), .annotation(.pen), .annotation(.cover)])
        #expect(censor.order.filter { $0 == .annotation(.cover) }.count == 1)
        for query in ["blur", "马赛克", "text only", "M", "F", "E"] {
            #expect(CaptureToolbarItem.annotation(.cover).matches(query))
        }
        #expect(all.count == CaptureToolbarItem.all.count && CaptureToolbarItem.standard.isSubset(of: all))
        for action in CaptureToolbarAction.allCases {
            #expect(all.contains(.action(action)))
            #expect(!action.title.isEmpty && !action.symbol.isEmpty)
        }
        var ordered = CaptureToolbarConfiguration(items: all, order: [.action(.save), .annotation(.pen), .action(.copy)])
        #expect(ordered.order.first == .annotation(.select))
        #expect(ordered.orderedItems(actions: true).prefix(2) == [.action(.save), .action(.copy)])
        ordered.move(.action(.copy), by: -1)
        ordered.move(.annotation(.select), by: 1)
        #expect(ordered.orderedItems(actions: true).first == .action(.copy))
        #expect(ordered.order.first == .annotation(.select))
        let annotationOrder = ordered.orderedItems(actions: false, visibleOnly: false)
        let actionOrder = ordered.orderedItems(actions: true, visibleOnly: false)
        ordered.reorder(actions: true, from: IndexSet([0, 2]), to: actionOrder.count)
        #expect(ordered.orderedItems(actions: true, visibleOnly: false).suffix(2) == [actionOrder[0], actionOrder[2]])
        #expect(ordered.orderedItems(actions: false, visibleOnly: false) == annotationOrder)
        let afterDrag = ordered.order
        ordered.reorder(actions: false, from: IndexSet(integer: 1), to: 0)
        ordered.reorder(actions: false, from: IndexSet(integer: 0), to: annotationOrder.count)
        ordered.reorder(actions: true, from: IndexSet(integer: 500), to: 0)
        #expect(ordered.order == afterDrag)
        ordered.reorder(actions: false, from: IndexSet(integer: 1), to: annotationOrder.count)
        #expect(ordered.orderedItems(actions: false, visibleOnly: false).last == annotationOrder[1])
        #expect(ordered.order.first == .annotation(.select))
        let restored = CaptureToolbarConfiguration(data: try encoder.encode(ordered))
        #expect(restored.order == ordered.order && restored.items == ordered.items)
        let duplicates = CaptureToolbarConfiguration(items: all, order: Array(repeating: .annotation(.pen), count: 5))
        #expect(duplicates.order.count == all.count && Set(duplicates.order) == all)
        #expect(CaptureToolbarItem.action(.scroll).matches("滚动"))
        #expect(CaptureToolbarItem.annotation(.arrow).matches("A"))
        #expect(CaptureToolbarItem.action(.recognize).matches("ocr"))
        #expect(!CaptureToolbarItem.action(.copy).matches("滚动"))
        #expect(CaptureToolbarConfiguration.capacity(length: 680, cell: 30, spacing: 2, reserved: 5) == 16)
        for length in [0.0, 30, 100, 232, 680, 1024] {
            let capacity = CaptureToolbarConfiguration.capacity(length: length, cell: 30, spacing: 2, reserved: 5)
            #expect(capacity >= 0)
            if capacity > 0 { #expect(Double(capacity + 5) * 32 - 2 <= length) }
        }
        #expect(CaptureToolbarConfiguration.capacity(length: .nan, cell: 30, spacing: 2, reserved: 5) == 0)
        #expect(CaptureToolbarConfiguration.capacity(length: .greatestFiniteMagnitude,
            cell: 30, spacing: 2, reserved: 5) >= 0)
        print("Capture toolbar: legacy choices preserved, hidden actions survive reopening, complete action catalog")
    }
}
