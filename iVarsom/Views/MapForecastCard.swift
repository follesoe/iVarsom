import SwiftUI

/// The region chosen on the map with its danger level for the day shown. Opens the
/// full forecast when tapped or pulled up.
struct MapForecastCard: View {
    let area: ForecastMapArea
    /// The full forecast for the same day, once it is there.
    let forecast: AvalancheWarningDetailed?
    let open: () -> Void
    let dismiss: () -> Void
    @ScaledMetric(relativeTo: .headline) private var levelSize = 62.0

    private var level: DangerLevel { area.dangerLevel }

    private var emergency: String? {
        forecast?.hasActiveEmergencyWarning == true ? forecast?.EmergencyWarning?.trimmedText : nil
    }

    private var problems: String? {
        let names = (forecast?.AvalancheProblems ?? []).map {
            AvalancheProblem.splitName($0.AvalancheProblemTypeName).title
        }
        return names.isEmpty ? nil : names.formatted(.list(type: .and, width: .narrow))
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Text(level.description)
                    .font(.system(size: min(levelSize, 100) * 0.64, weight: .heavy))
                    .foregroundStyle(level.contentColor)
                    .frame(width: min(levelSize, 100), height: min(levelSize, 100))
                    .background(level.color.gradient, in: .rect(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 2) {
                    Text(area.name)
                        .font(.headline)
                    if area.warning == nil {
                        // Not a key: `speechLocale()` would show it in the region's language.
                        Text(String(localized: "No forecast available for this day"))
                            .font(.subheadline)
                    } else {
                        Text(level.localizedName)
                            .font(.subheadline)
                        // Keeps its line while the full forecast is on its way.
                        note.font(.caption)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        // Takes over from the button, which would also act on a short drag.
        .highPriorityGesture(
            DragGesture(minimumDistance: 16).onEnded { drag in
                guard abs(drag.translation.height) > abs(drag.translation.width) else { return }
                if drag.translation.height < -24 { open() } else if drag.translation.height > 24 { dismiss() }
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityAction(.escape, dismiss)
        .speechLocale(for: area.region.id)
    }

    @ViewBuilder
    private var note: some View {
        if let emergency {
            Label(emergency, systemImage: "exclamationmark.circle.fill")
                .labelIconToTitleSpacing(4)
                .fontWeight(.semibold)
                // Never cut off, however large the text.
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(problems ?? " ")
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var accessibilityText: String {
        guard area.warning != nil else {
            return "\(area.name), \(String(localized: "No forecast available for this day"))"
        }
        let danger = String(localized: "Danger level \(level.description), \(level.localizedName)")
        return [area.name, danger, emergency, problems].compactMap(\.self).joined(separator: ", ")
    }
}

/// Chooses the day whose danger levels the map shows.
struct MapDayPicker: View {
    @Binding var day: Int
    /// Days with forecasts, counted from today.
    let days: [Int]
    let regionID: Int
    let now: Date

    var body: some View {
        Picker("Forecast day", selection: $day) {
            ForEach(days, id: \.self) { offset in
                Text(label(offset)).tag(offset)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
        .padding(4)
        .glassEffect(.regular, in: .capsule)
        .sensoryFeedback(.selection, trigger: day)
    }

    private func label(_ offset: Int) -> String {
        let date = ForecastSelection.calendar(regionID: regionID).date(byAdding: .day, value: offset, to: now)!
        return ForecastSelection.dayLabel(date, regionID: regionID, now: now)
    }
}

extension [AvalancheWarningDetailed] {
    /// The full forecast behind an area's level on the map.
    func forecast(for area: ForecastMapArea) -> AvalancheWarningDetailed? {
        guard let day = area.warning?.forecastDateIdentifier,
            let whole = first(where: { $0.RegionId == area.region.id && $0.forecastDateIdentifier == day })
        else { return nil }
        guard let part = area.part else { return whole }
        return whole.Parts?.first { $0.Part?.id == part.id } ?? whole
    }
}
