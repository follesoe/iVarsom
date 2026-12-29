import SwiftUI

struct ExposedHeight: View {
    let exposedHeightFill: Int
    var elevationMeters: Int? = nil

    private var heightLabel: String {
        if let elevationMeters {
            if exposedHeightFill == 1 { return String(localized: "Above \(String(elevationMeters)) meters") }
            if exposedHeightFill == 2 { return String(localized: "Below \(String(elevationMeters)) meters") }
        }
        switch exposedHeightFill {
        case 1: return String(localized: "Above treeline")
        case 2: return String(localized: "Below treeline")
        case 3: return String(localized: "Above and below treeline")
        case 4: return String(localized: "Near treeline")
        case 5: return String(localized: "All elevations")
        default: return String(localized: "Above treeline")
        }
    }

    var body: some View {
        if exposedHeightFill == 5 {
            VStack(spacing: 2) {
                Image(systemName: "mountain.2.fill")
                    .resizable().scaledToFit()
                Text("All elevations")
                    .font(.system(size: 10))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Color("DangerFill"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(heightLabel)
        } else {
            let imageName = switch exposedHeightFill {
            case 1: "ExposedTop"
            case 2: "ExposedBottom"
            case 3: "ExposedTopBottom"
            case 4: "ExposedMiddle"
            default: "ExposedTop"
            }
            Image(imageName)
                .resizable()
                .scaledToFit()
                .accessibilityLabel(heightLabel)
                .accessibilityRemoveTraits(.isImage)
        }
    }
}

struct ExposedHeight_Previews: PreviewProvider {
    static var previews: some View {
        ExposedHeight(exposedHeightFill: 1)
        ExposedHeight(exposedHeightFill: 2)
        ExposedHeight(exposedHeightFill: 3)
        ExposedHeight(exposedHeightFill: 4)
    }
}
