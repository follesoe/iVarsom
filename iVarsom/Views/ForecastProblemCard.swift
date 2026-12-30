import SwiftUI

/// An avalanche problem: what it is, where in the terrain it is found, and what it
/// can do.
struct ForecastProblemCard: View {
    let problem: AvalancheProblem
    let textLanguageCode: String
    var texts = ForecastTexts()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .headline) private var symbolSize = 52.0

    private var name: ForecastTexts.Shown { texts(problem.AvalancheProblemTypeName, in: textLanguageCode) }
    private var level: DangerLevel { problem.DangerLevelEnum }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
            layout {
                AspectRose(sectors: problem.ValidExpositionsBool, color: level.color)
                ElevationDiagram(elevations: problem.exposedElevations, color: level.color)
            }
            if problem.TriggerSenitivityPropagationDestuctiveSizeText.trimmedText != nil {
                ForecastText(texts(problem.TriggerSenitivityPropagationDestuctiveSizeText, in: textLanguageCode))
                    .font(.subheadline)
            }
        }
        .forecastCard()
    }

    private var heading: some View {
        let (title, kind) = AvalancheProblem.splitName(name.text)
        return HStack(spacing: 12) {
            if !problem.AvalancheProblemTypeImage.isEmpty {
                Image(problem.AvalancheProblemTypeImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: min(symbolSize, 80), height: min(symbolSize, 80))
                    .clipShape(.rect(cornerRadius: 12))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let kind {
                    Text(kind)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .speechLocale(name.languageCode)
            if level != .unknown {
                DangerBadge(dangerLevel: level, width: 32, height: 32)
            }
        }
    }
}

/// A danger level as a number on its color.
struct DangerBadge: View {
    let dangerLevel: DangerLevel
    @ScaledMetric private var width: CGFloat
    @ScaledMetric private var height: CGFloat

    init(dangerLevel: DangerLevel, width: CGFloat, height: CGFloat) {
        self.dangerLevel = dangerLevel
        _width = ScaledMetric(wrappedValue: width, relativeTo: .subheadline)
        _height = ScaledMetric(wrappedValue: height, relativeTo: .subheadline)
    }

    var body: some View {
        Text(dangerLevel.description)
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(dangerLevel.contentColor)
            .frame(width: width, height: height)
            .background(dangerLevel.color.gradient, in: .rect(cornerRadius: min(width, height) * 0.28))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                String(localized: "Danger level \(dangerLevel.description), \(dangerLevel.localizedName)"))
    }
}

/// The slope directions where the problem is found, drawn and in letters.
private struct AspectRose: View {
    let sectors: [Bool]
    let color: Color
    @ScaledMetric(relativeTo: .caption) private var size = 84.0

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 1) {
                Text(ExposedAspects.north)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let step = 360.0 / Double(max(sectors.count, 1))
                    for (index, isExposed) in sectors.enumerated() {
                        let start = Angle.degrees((Double(index) - 0.5) * step - 90 + 1.5)
                        var sector = Path()
                        sector.move(to: center)
                        sector.addArc(
                            center: center, radius: min(size.width, size.height) / 2,
                            startAngle: start, endAngle: start + .degrees(step - 3), clockwise: false)
                        sector.closeSubpath()
                        context.fill(sector, with: isExposed ? .color(color) : .color(.gray.opacity(0.25)))
                    }
                }
                .frame(width: min(size, 130) - 16, height: min(size, 130) - 16)
            }
            Text(ExposedAspects.shortText(sectors))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(minWidth: min(size, 130))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ExposedAspects.accessibilityLabel(sectors))
    }
}

/// The elevations where the problem is found, filled in on a mountain. The heights
/// are the provider's; the mountain is only a drawing.
private struct ElevationDiagram: View {
    let elevations: ExposedElevations
    let color: Color
    @ScaledMetric(relativeTo: .caption) private var height = 84.0

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let size = proxy.size
                ZStack(alignment: .topLeading) {
                    Peak().fill(.gray.opacity(0.25))
                    Peak().fill(color)
                        .mask(alignment: .top) {
                            ZStack(alignment: .top) {
                                ForEach(elevations.bands, id: \.self) { band in
                                    Rectangle()
                                        .frame(height: size.height * (band.upperBound - band.lowerBound))
                                        .offset(y: size.height * (1 - band.upperBound))
                                }
                            }
                        }
                    Path { path in
                        for edge in elevations.bands.flatMap({ [$0.lowerBound, $0.upperBound] })
                        where edge > 0 && edge < 1 {
                            path.move(to: CGPoint(x: 0, y: size.height * (1 - edge)))
                            path.addLine(to: CGPoint(x: size.width, y: size.height * (1 - edge)))
                        }
                    }
                    .stroke(.primary, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                }
            }
            .frame(maxWidth: 260)
            .frame(height: min(height, 130))
            VStack(spacing: 2) {
                ForEach(elevations.descriptions, id: \.self) { Text($0) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(elevations.descriptions.joined(separator: ", "))
    }
}

private struct Peak: Shape {
    private static let outline: [(x: Double, y: Double)] = [
        (0, 1), (0.14, 0.72), (0.22, 0.76), (0.40, 0.30), (0.46, 0.36), (0.60, 0.02), (0.68, 0.20),
        (0.74, 0.17), (0.86, 0.62), (0.90, 0.6), (1, 1),
    ]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(Self.outline.map {
            CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height)
        })
        path.closeSubpath()
        return path
    }
}

#Preview("Problems") {
    let warnings: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    ScrollView {
        ForEach(warnings.flatMap { $0.AvalancheProblems ?? [] }.prefix(4), id: \.AvalancheProblemId) {
            ForecastProblemCard(problem: $0, textLanguageCode: "en")
        }
        .padding()
    }
}
