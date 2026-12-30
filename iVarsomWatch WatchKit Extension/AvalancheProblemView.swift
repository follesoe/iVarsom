import SwiftUI

/// What an avalanche problem is and where in the terrain it is found, on one screen.
struct AvalancheProblemView: View {
    let problem: AvalancheProblem
    private let detailsButtonSize = 34.0

    var body: some View {
        // Uses the height beside the Details button too. Scrolls only with large text.
        ViewThatFits(in: .vertical) {
            page.padding(.bottom, 4)
            ScrollView { page.padding(.bottom, detailsButtonSize) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: .bottom)
        .foregroundStyle(problem.DangerLevelEnum.contentColor)
    }

    private var page: some View {
        let (title, kind) = AvalancheProblem.splitName(problem.AvalancheProblemTypeName)
        return VStack(alignment: .leading, spacing: 5) {
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(title).font(.subheadline.bold()).lineLimit(1)
                    Text(title).font(.headline)
                }
                .accessibilityAddTraits(.isHeader)
                if let kind {
                    Text(kind).font(.footnote)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Image(problem.AvalancheProblemTypeImage)
                    .resizable()
                    .symbolTile(padding: 0)
                    .accessibilityHidden(true)
                Expositions(sectors: problem.ValidExpositionsBool)
                    .symbolTile()
                ExposedHeight(exposedHeightFill: problem.ExposedHeightFill)
                    .symbolTile(padding: 5)
                    // The heights are in words below.
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(problem.exposedElevations.descriptions.joined(separator: "\n"))
                .font(.footnote.weight(.medium))
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, detailsButtonSize)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .scenePadding(.horizontal)
    }
}

private extension View {
    /// On white, where the red in the symbols is clear on a page of any danger color.
    func symbolTile(padding: CGFloat = 1) -> some View {
        self.padding(padding)
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 44, maxHeight: 44)
            .background(.white, in: .rect(cornerRadius: 8))
            .clipShape(.rect(cornerRadius: 8))
    }
}

#Preview("Avalanche Problem") {
    let warningDetailed: [AvalancheWarningDetailed] = load("DetailedWarning.json")
    return AvalancheProblemView(problem: warningDetailed[0].AvalancheProblems![0])
}
