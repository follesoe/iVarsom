import SwiftUI

struct RegionDetailContainer: View {
    let region: RegionSummary?
    @Bindable var detail: WarningDetailModel
    var firstPartID: Int? = nil
    var localPartID: Int? = nil
    var isFavorite = false
    var showsActions = false
    var toggleFavorite: () -> Void = {}
    /// Set where the page can lead to a map beside the list.
    var showOnMap: (() -> Void)? = nil
    @State private var sharePreview: ShareImage?

    var body: some View {
        Group {
            if let selectedRegion = region {
                if !detail.warnings.isEmpty {
                    // Also while loading: a refresh keeps the forecast on screen, and
                    // the level from the region list shows until the rest arrives.
                    RegionDetail(
                        selectedRegion: selectedRegion,
                        selectedWarningID: $detail.selectedWarningID,
                        warnings: detail.warnings, savedAt: detail.savedAt,
                        firstPartID: firstPartID, localPartID: localPartID,
                        pendingDetails: pendingDetails, retry: retry, showOnMap: showOnMap
                    )
                    // Another region starts at the top of its page.
                    .id(selectedRegion.id)
                } else if detail.state.phase == .idle || detail.state.phase == .loading {
                    LoadingIndicator(title: Text("Loading warnings for \(selectedRegion.Name)"))
                } else if detail.state.phase == .failed {
                    VStack {
                        Text(
                            String(
                                format: NSLocalizedString(
                                    "Error loading warnings for %@",
                                    comment: "Error message when loading warnings fails"), selectedRegion.Name))
                        Button("Try Again", action: retry)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("No warning available")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Text("Select a region")
            }
        }
        .navigationTitle(region?.Name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsActions {
                if #available(iOS 27, *) {
                    // Favoriting is the frequent action; sharing overflows first
                    // when a narrow or vertical bar runs out of room.
                    ToolbarItem(placement: .primaryAction) { favoriteButton }
                        .visibilityPriority(.high)
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) { shareButton }
                        .visibilityPriority(.low)
                } else {
                    ToolbarItem(placement: .primaryAction) { favoriteButton }
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) { shareButton }
                }
            }
        }
        .sheet(item: $sharePreview) { SharePreviewView(item: $0) }
    }

    private var pendingDetails: RegionDetail.PendingDetails? {
        guard detail.isOverview else { return nil }
        return detail.state.phase == .loading ? .loading : .failed
    }

    private func retry() {
        Task { await detail.load() }
    }

    // Toolbar items carry a title as well as an icon: iPhone Duo shows icons in
    // vertical bars and titles in the overflow menu.
    var favoriteButton: some View {
        Button(action: toggleFavorite) {
            Label(
                isFavorite ? "Remove from Favorites" : "Add to Favorites",
                systemImage: isFavorite ? "star.fill" : "star")
        }
    }

    #if os(iOS)
        var shareButton: some View {
            Menu {
                Button {
                    shareWarning(includeProblems: false)
                } label: {
                    Label(
                        NSLocalizedString("Share summary", comment: "Share menu option for summary only"),
                        systemImage: "square.and.arrow.up")
                }
                Button {
                    shareWarning(includeProblems: true)
                } label: {
                    Label(
                        NSLocalizedString(
                            "Share with avalanche problems", comment: "Share menu option including avalanche problems"),
                        systemImage: "square.and.arrow.up")
                }
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            // The image can't say that problems and emergency warnings are missing.
            .disabled(detail.isOverview)
        }

        private func shareWarning(includeProblems: Bool) {
            guard let warning = detail.selectedWarning else { return }
            let view = ShareableWarningView(warning: warning, includeProblems: includeProblems)
            let renderer = ImageRenderer(content: view)
            renderer.proposedSize = ProposedViewSize(width: 390, height: nil)
            renderer.scale = 3
            if let image = renderer.uiImage {
                let date = warning.forecastDateIdentifier
                let name = warning.RegionName
                    .replacingOccurrences(of: " ", with: "-")
                    .lowercased()
                sharePreview = ShareImage(image: image, filename: "\(name)-\(date).png")
            }
        }
    #endif
}
