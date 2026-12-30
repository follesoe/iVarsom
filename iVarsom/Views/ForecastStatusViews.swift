import SwiftUI

/// Fills a page that has nothing to show yet. Saved forecasts usually appear within
/// a few frames, so the indicator waits a moment instead of flashing.
struct LoadingIndicator: View {
    let title: Text
    @State private var isVisible = false

    var body: some View {
        VStack(spacing: 8) {
            ProgressView()
            title
                .multilineTextAlignment(.center)
        }
        .opacity(isVisible ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            try? await Task.sleep(for: .milliseconds(300))
            isVisible = true
        }
    }
}

/// Marks forecasts from an earlier download and gives their age, as the widgets do.
struct SavedForecastLabel: View {
    let downloadedAt: Date
    /// Leaves out the words, and the date if it is today, for section headers.
    var isCompact = false

    private var dateText: String {
        if isCompact, Calendar.current.isDate(downloadedAt, inSameDayAs: .current) {
            return downloadedAt.formatted(date: .omitted, time: .shortened)
        }
        return downloadedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    var body: some View {
        Group {
            if isCompact {
                // In a narrow column the time gives way, and never the country's name.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        icon
                        Text(dateText).lineLimit(1)
                    }
                    icon
                }
            } else {
                HStack(spacing: 4) {
                    icon
                    Text("Saved forecast")
                    Text(dateText)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Saved forecast from \(dateText)."))
    }

    private var icon: some View { Image(systemName: "clock.arrow.circlepath") }
}

#Preview("Saved forecast") {
    VStack {
        SavedForecastLabel(downloadedAt: .now)
        SavedForecastLabel(downloadedAt: .now, isCompact: true)
    }
}
