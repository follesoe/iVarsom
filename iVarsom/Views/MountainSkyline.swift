import SwiftUI

/// Ridges behind a danger level. Decoration only: each region has its own shape,
/// but it doesn't depict the region's mountains or where the danger is.
struct MountainSkyline: View {
    let dangerLevel: DangerLevel
    let regionID: Int

    var body: some View {
        ZStack(alignment: .bottom) {
            Ridge(seed: regionID, base: 0.22)
                .fill(.white.opacity(dangerLevel == .level5 ? 0.10 : 0.20))
            Ridge(seed: regionID + 31, base: 0.08)
                .fill(.black.opacity(0.10))
                .scaleEffect(y: 0.78, anchor: .bottom)
            Ridge(seed: regionID + 57, base: 0.02)
                .fill(.black.opacity(0.14))
                .scaleEffect(y: 0.48, anchor: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// The danger level's color with the skyline, for tiles and the Watch.
struct DangerBackground: View {
    let dangerLevel: DangerLevel
    let regionID: Int
    let skylineHeight: CGFloat

    var body: some View {
        ZStack(alignment: .bottom) {
            Rectangle().fill(dangerLevel.color.gradient)
            MountainSkyline(dangerLevel: dangerLevel, regionID: regionID)
                .frame(height: skylineHeight)
        }
        .accessibilityHidden(true)
    }
}

/// A jagged line made of a few overlapping waves. The same seed always gives the
/// same line, and a wider view shows more of it instead of stretching it.
private struct Ridge: Shape {
    let seed: Int
    let base: Double

    private func height(at x: Double) -> Double {
        var height = 0.0, amplitude = 0.5, frequency = 1.7
        var phase = Double(seed % 97) * 1.37
        for _ in 0..<6 {
            height += amplitude * (1 - abs(sin(x * frequency * .pi + phase)))
            amplitude *= 0.48
            frequency *= 2.07
            phase += 2.3
        }
        return height
    }

    func path(in rect: CGRect) -> Path {
        let pointsPerUnit = 393.0, step = 4.0
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for x in stride(from: 0, through: rect.width + step, by: step) {
            let height = min(1, base + height(at: x / pointsPerUnit) * 0.72)
            path.addLine(to: CGPoint(x: rect.minX + min(x, rect.width), y: rect.maxY - rect.height * height))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview("Skylines") {
    ScrollView {
        ForEach([3003, 3010, 3017, 3028, 100003, 200001], id: \.self) { id in
            DangerBackground(dangerLevel: id == 3017 ? .level5 : .level3, regionID: id, skylineHeight: 90)
                .frame(height: 120)
        }
    }
}
