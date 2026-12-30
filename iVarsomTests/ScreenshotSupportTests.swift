import Foundation
import Testing

@testable import Skredvarsel

private actor CountingTransport: HTTPTransport {
    let status: Int
    private(set) var requests = 0

    init(status: Int = 200) { self.status = status }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests += 1
        return (
            Data("answer \(requests)".utf8),
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

struct ForecastRecordingTests {
    private let request = URLRequest(url: URL(string: "https://www.lavinprognoser.se/en.json")!)

    private func withFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    /// `scripts/record_forecasts.py` writes its files under these names.
    @Test(arguments: [
        ("https://www.lavinprognoser.se/.json", "www_lavinprognoser_se_json.json"),
        ("https://www.lavinprognoser.se/en.json", "www_lavinprognoser_se_en_json.json"),
        ("https://a.se/x/index.json?forecast_date=2026-03-19", "a_se_x_index_json_forecast_date_2026_03_19.json"),
    ])
    func namesFilesLikeTheScript(address: String, name: String) {
        #expect(ForecastRecording.fileName(for: URL(string: address)!) == name)
    }

    @Test func answersFromTheFolder() async throws {
        try await withFolder { folder in
            let transport = CountingTransport()
            try Data("prepared".utf8).write(to: folder.appending(path: "www_lavinprognoser_se_en_json.json"))
            let (data, response) = try await ForecastRecording(folder: folder).data(for: request, from: transport)
            #expect(String(decoding: data, as: UTF8.self) == "prepared")
            #expect((response as? HTTPURLResponse)?.statusCode == 200)
            #expect(await transport.requests == 0)
        }
    }

    @Test func savesTheFirstAnswer() async throws {
        try await withFolder { folder in
            let transport = CountingTransport()
            let recording = ForecastRecording(folder: folder)
            for _ in 1...2 {
                let (data, _) = try await recording.data(for: request, from: transport)
                #expect(String(decoding: data, as: UTF8.self) == "answer 1")
            }
            #expect(await transport.requests == 1)
        }
    }

    @Test func doesNotSaveAFailure() async throws {
        try await withFolder { folder in
            let transport = CountingTransport(status: 404)
            let recording = ForecastRecording(folder: folder)
            for _ in 1...2 {
                let (_, response) = try await recording.data(for: request, from: transport)
                #expect((response as? HTTPURLResponse)?.statusCode == 404)
            }
            #expect(await transport.requests == 2)
        }
    }
}

struct ScreenshotSceneTests {
    @Test func readsTheLaunchValue() {
        #expect(ScreenshotScene("list") == .list)
        #expect(ScreenshotScene("settings") == .settings)
        #expect(ScreenshotScene("map") == .map(regionID: nil))
        #expect(ScreenshotScene("map:3017") == .map(regionID: 3017))
        #expect(ScreenshotScene("overview:200002") == .overview(regionID: 200002))
        #expect(ScreenshotScene("forecast:100008") == .forecast(regionID: 100008))
    }

    @Test(arguments: ["", "forecast", "overview", "map:Svartisen", "list:3017", "widgets"])
    func rejectsAnythingElse(text: String) {
        #expect(ScreenshotScene(text) == nil)
    }
}
