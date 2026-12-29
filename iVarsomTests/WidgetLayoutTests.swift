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
            Canvas(family: .accessoryRectangular, width: 150, height: 60),
            Canvas(family: .accessoryCircular, width: 62, height: 62),
            Canvas(family: .accessoryInline, width: 200, height: 26),
        ]
        if #available(iOS 27, *) {
            result.append(Canvas(family: .systemExtraLargePortrait, width: 254, height: 540))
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

    @Test(arguments: canvases, textSettings)
    func longTextStaysInsideCanvas(canvas: Canvas, settings: TextSettings) throws {
        for (name, entry) in [
            ("forecast", WidgetPreviewFixtures.entry()),
            ("emergency-cached", WidgetPreviewFixtures.longText),
            ("iceland-cached", WidgetPreviewFixtures.iceland),
            ("split-cached", WidgetPreviewFixtures.split),
            ("split-local", WidgetPreviewFixtures.localPart),
            ("unavailable", WidgetPreviewFixtures.unavailable),
        ] {
            let gutter = 24
            let content = WarningWidgetContent(family: canvas.family, entry: entry)
                .environment(\.dynamicTypeSize, settings.size)
                .environment(\.accessibilityBridgeDisabled, true)
                .environment(\.locale, Locale(identifier: settings.locale))
                .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
                .frame(width: CGFloat(canvas.width), height: CGFloat(canvas.height))
                .background(entry.hasError ? Color.gray.opacity(0.15) : entry.currentWarning.DangerLevel.color)
                .padding(CGFloat(gutter))
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            let image = try #require(renderer.uiImage)
            let png = try #require(image.pngData())
            Attachment.record(png, named: "\(canvas.testDescription)-\(settings.testDescription)-\(name).png")
            let cgImage = try #require(image.cgImage)
            let width = cgImage.width
            let height = cgImage.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = try #require(CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            var overflow = 0
            for y in 0..<height {
                for x in 0..<width {
                    // Allow a pixel for antialiasing at the exact boundary.
                    if x < gutter - 1 || x > width - gutter || y < gutter - 1 || y > height - gutter {
                        if pixels[(y * width + x) * 4 + 3] > 8 { overflow += 1 }
                    }
                }
            }
            #expect(overflow == 0, "\(name): \(overflow) pixels drawn outside \(canvas.testDescription)")
        }
    }
}
