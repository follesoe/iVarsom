import SwiftUI
import Testing
import UIKit
import WidgetKit

@testable import Skredvarsel

@MainActor
struct WidgetLayoutTests {
    struct Canvas: Sendable, CustomTestStringConvertible {
        let family: WidgetFamily
        let width: Int
        let height: Int
        var testDescription: String { "\(family)-\(width)x\(height)" }
    }

    // Include the smallest Home Screen canvases as well as modern iPhone/iPad
    // sizes. The transparent gutter intentionally exposes overflow instead of
    // clipping it as WidgetKit does on the Home Screen.
    nonisolated static let canvases: [Canvas] = {
        var result = [
            Canvas(family: .systemSmall, width: 141, height: 141),
            Canvas(family: .systemSmall, width: 170, height: 170),
            Canvas(family: .systemMedium, width: 292, height: 141),
            Canvas(family: .systemMedium, width: 364, height: 170),
            Canvas(family: .systemLarge, width: 292, height: 311),
            Canvas(family: .systemLarge, width: 364, height: 382),
            Canvas(family: .systemExtraLarge, width: 540, height: 254),
            Canvas(family: .systemExtraLarge, width: 795, height: 378),
            Canvas(family: .accessoryRectangular, width: 150, height: 60),
            Canvas(family: .accessoryCircular, width: 62, height: 62),
            Canvas(family: .accessoryInline, width: 200, height: 26),
        ]
        if #available(iOS 27, *) {
            result.append(Canvas(family: .systemExtraLargePortrait, width: 254, height: 540))
            result.append(Canvas(family: .systemExtraLargePortrait, width: 378, height: 795))
        }
        return result
    }()

    struct TextSettings: Sendable, CustomTestStringConvertible {
        let locale: String
        let size: DynamicTypeSize
        var testDescription: String { "\(locale)-\(size)" }
    }

    nonisolated static let textSettings = [TextSettings(locale: "en_GB", size: .large)]
        + ["en_GB", "nb_NO", "sv_SE", "is_IS", "de_DE", "fr_FR", "it_IT", "es_ES"]
            .map { TextSettings(locale: $0, size: .accessibility3) }

    static let entries: [(name: String, entry: WarningEntry)] = [
        ("forecast", WidgetPreviewFixtures.entry()),
        ("changing", WidgetPreviewFixtures.changing),
        ("emergency-cached", WidgetPreviewFixtures.longText),
        ("iceland-cached", WidgetPreviewFixtures.iceland),
        ("split-cached", WidgetPreviewFixtures.split),
        ("split-local", WidgetPreviewFixtures.localPart),
        ("unavailable", WidgetPreviewFixtures.unavailable),
    ]

    @Test(arguments: canvases, textSettings)
    func longTextStaysInsideCanvas(canvas: Canvas, settings: TextSettings) throws {
        for (name, entry) in Self.entries {
            let gutter = 24
            let image = try render(entry, on: canvas, settings: settings, gutter: gutter)
            Attachment.record(
                try #require(UIImage(cgImage: image).pngData()),
                named: "\(canvas.testDescription)-\(settings.testDescription)-\(name).png")
            var overflow = 0
            forEachAlpha(in: image) { x, y, alpha in
                // Allow a pixel for antialiasing at the exact boundary.
                if x < gutter - 1 || x > image.width - gutter || y < gutter - 1 || y > image.height - gutter, alpha > 8 {
                    overflow += 1
                }
            }
            #expect(overflow == 0, "\(name): \(overflow) pixels drawn outside \(canvas.testDescription)")
        }
    }

    @Test("The tinted and clear looks keep only opacity, so a filled shape would hide what is on it", arguments: canvases)
    func contentShowsWithoutColors(canvas: Canvas) throws {
        for (name, entry) in Self.entries {
            let image = try render(entry, on: canvas, settings: Self.textSettings[0], renderingMode: .accented)
            Attachment.record(
                try #require(UIImage(cgImage: image).pngData()), named: "\(canvas.testDescription)-accented-\(name).png")
            var opaque = 0
            forEachAlpha(in: image) { _, _, alpha in if alpha > 200 { opaque += 1 } }
            let share = Double(opaque) / Double(image.width * image.height)
            #expect(share > 0.001 && share < 0.4, "\(name): \(share) of \(canvas.testDescription) is opaque")
        }
    }

    private func render(
        _ entry: WarningEntry, on canvas: Canvas, settings: TextSettings, gutter: Int = 0,
        renderingMode: WidgetRenderingMode = .fullColor
    ) throws -> CGImage {
        let content = WarningWidgetContent(family: canvas.family, entry: entry)
        let renderer = ImageRenderer(content: content
            .environment(\.widgetRenderingMode, renderingMode)
            .environment(\.dynamicTypeSize, settings.size)
            .environment(\.accessibilityBridgeDisabled, true)
            .environment(\.locale, Locale(identifier: settings.locale))
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .frame(width: CGFloat(canvas.width), height: CGFloat(canvas.height))
            .background { if renderingMode == .fullColor { content.background } }
            .padding(CGFloat(gutter)))
        renderer.scale = 1
        return try #require(renderer.cgImage)
    }

    private func forEachAlpha(in image: CGImage, _ body: (_ x: Int, _ y: Int, _ alpha: UInt8) -> Void) {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for y in 0..<height {
            for x in 0..<width { body(x, y, pixels[(y * width + x) * 4 + 3]) }
        }
    }
}
