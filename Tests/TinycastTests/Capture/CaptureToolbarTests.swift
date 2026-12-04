import Testing
import AppKit
import SwiftUI

@testable import Tinycast

struct CaptureToolbarTests {
    @MainActor private final class Measurement {
        var glyph = CGRect.zero
    }

    @MainActor @Test(.timeLimit(.minutes(5))) static func regressionScenarios() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let englishText = textGlyphPixels(language: "en")
        #expect(englishText == textGlyphPixels(language: "zh-Hans"),
            "Text tool glyph must remain Aa in both interface languages")
        for size in InterfaceSize.allCases {
            let metrics = size.metrics, side = metrics.scaled(Theme.Size.captureTool)
            let symbols = ["camera", "textformat", "rectangle", "square.and.arrow.down", "ellipsis",
                "arrow.up.right", "arrow.turn.up.right", "1.circle", "xmark"]
            for symbol in symbols {
                for kind in 0..<3 {
                    let measured = Measurement()
                    let glyph = CaptureToolbarGlyph(symbol: symbol)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("cell")) } action: {
                            measured.glyph = $0
                        }
                    let content: AnyView
                    switch kind {
                    case 0:
                        content = AnyView(Button {} label: { glyph }.buttonStyle(CaptureToolbarButtonStyle()))
                    case 1:
                        content = AnyView(Menu { Button("Action") {} } label: { glyph }
                            .menuStyle(CaptureToolbarMenuStyle()))
                    default:
                        content = AnyView(Menu { Button("Alternative") {} } label: { glyph } primaryAction: {}
                            .menuStyle(CaptureToolbarMenuStyle()))
                    }
                    let host = NSHostingView(rootView: content.coordinateSpace(name: "cell").environment(\.metrics, metrics))
                    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: side, height: side),
                        styleMask: [], backing: .buffered, defer: false)
                    window.contentView = host
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .milliseconds(30))
                    let fitting = host.fittingSize
                    #expect(abs(fitting.width - side) < 0.1 && abs(fitting.height - side) < 0.1,
                        "\(size) \(symbol) kind \(kind): unequal control cell \(fitting)")
                    #expect(abs(measured.glyph.midX - side / 2) < 0.1
                        && abs(measured.glyph.midY - side / 2) < 0.1,
                        "\(size) \(symbol) kind \(kind): off-center glyph \(measured.glyph)")
                    window.contentView = nil
                }
            }
        }
        print("Capture toolbar: equal cells and centered glyphs for buttons, menus and primary actions at all sizes")
    }

    @MainActor private static func textGlyphPixels(language: String) -> Data {
        let view = CaptureToolbarGlyph(symbol: "textformat")
            .environment(\.locale, Locale(identifier: language))
            .foregroundStyle(.black)
            .padding(8)
            .background(.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage, let data = image.dataProvider?.data else {
            Issue.record("Text tool glyph did not render")
            return Data()
        }
        return data as Data
    }
}
