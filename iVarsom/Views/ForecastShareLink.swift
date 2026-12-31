#if os(iOS)
    import CoreTransferable
    import SwiftUI

    /// A forecast as a picture. It is drawn when the share sheet or an app asks for it.
    struct SharedForecast: Transferable {
        let warning: AvalancheWarningDetailed

        /// For example "4 High · Svartisen, 19 March". The level comes first, since the share
        /// sheet cuts off the end of a long title.
        var title: String {
            let day = warning.formattedForecastDate(.dateTime.day().month(.wide))
            let level = warning.DangerLevel
            return "\(level.description) \(level.localizedName) · \(warning.RegionName), \(day)"
        }

        var fileName: String {
            // Region names may contain slashes (for example Abisko/Riksgränsfjällen).
            let name = warning.RegionName.lowercased().replacing(/[\/\\: ]/, with: "-")
            return "\(name)-\(warning.forecastDateIdentifier).png"
        }

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .png) {
                try await pngData(ShareableWarningView(warning: $0.warning))
            }
            .suggestedFileName { $0.fileName }
        }

        /// The picture for the share sheet itself, where a small part of the forecast can't be read.
        struct Thumbnail: Transferable {
            let warning: AvalancheWarningDetailed

            static var transferRepresentation: some TransferRepresentation {
                DataRepresentation(exportedContentType: .png) {
                    try await SharedForecast.pngData(ShareableForecastThumbnail(warning: $0.warning))
                }
            }
        }

        @MainActor
        private static func pngData(_ view: some View) throws -> Data {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            renderer.isOpaque = true
            guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
    }

    /// Shares the forecast as a picture, with a link to the provider's page for that day.
    struct ForecastShareLink: View {
        let warning: AvalancheWarningDetailed

        var body: some View {
            let forecast = SharedForecast(warning: warning)
            ShareLink(
                item: forecast, subject: Text(verbatim: forecast.title),
                message: Text(verbatim: warning.VarsomUrl.absoluteString),
                preview: SharePreview(forecast.title, image: SharedForecast.Thumbnail(warning: warning))
            ) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
#endif
