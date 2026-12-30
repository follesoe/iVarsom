#if DEBUG
    import Foundation

    /// Answers from saved responses, so that screenshots of a past day show the
    /// forecasts of that day everywhere. The Swedish overview has no date parameter
    /// and must be prepared by `scripts/record_forecasts.py`. Any other response is
    /// saved the first time it is asked for.
    struct ForecastRecording: Sendable {
        let folder: URL

        /// The folder that `scripts/screenshots.sh` copies to the app group, where the
        /// app and its widgets find it. Used only together with a preview date.
        static var current: ForecastRecording? {
            guard Date.previewDate != nil,
                let folder = FileManager.default
                    .containerURL(forSecurityApplicationGroupIdentifier: "group.no.follesoe.iVarsom")?
                    .appending(path: "ForecastRecording", directoryHint: .isDirectory),
                FileManager.default.fileExists(atPath: folder.path)
            else { return nil }
            return ForecastRecording(folder: folder)
        }

        /// The same name as `file_name` in `scripts/record_forecasts.py`.
        static func fileName(for url: URL) -> String {
            let address = url.absoluteString.replacing(/^[a-z]+:\/\//, with: "")
            return address.split(separator: /[^A-Za-z0-9]+/).joined(separator: "_") + ".json"
        }

        func data(for request: URLRequest, from transport: some HTTPTransport) async throws -> (Data, URLResponse) {
            guard let url = request.url else { return try await transport.data(for: request) }
            let file = folder.appending(path: Self.fileName(for: url))
            if let data = try? Data(contentsOf: file) {
                return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let (data, response) = try await transport.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 200 { try data.write(to: file, options: .atomic) }
            return (data, response)
        }
    }
#endif
