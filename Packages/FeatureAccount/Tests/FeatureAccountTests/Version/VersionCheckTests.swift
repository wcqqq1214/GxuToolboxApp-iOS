import Foundation
import GxuTestSupport
import Testing
@testable import FeatureAccount

@Suite(.serialized)
struct VersionCheckNetworkFailureTests {
    private func stubSession() -> URLSession {
        URLSession(configuration: StubURLProtocol.makeConfiguration())
    }

    @Test func checkReturnsNilOnHttpErrorOrTransportFailure() async {
        StubURLProtocol.register(host: "file.unde.site") { request in
            (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }
        #expect(await VersionCheck.check(session: stubSession()) == nil)

        StubURLProtocol.register(host: "file.unde.site") { _ in
            throw URLError(.notConnectedToInternet)
        }
        #expect(await VersionCheck.check(session: stubSession()) == nil)
    }

    @Test func newestUpdateRejectsMalformedJsonAndNonHttpsUrls() {
        #expect(VersionCheck.newestUpdate(in: Data("not json".utf8), currentBuild: 100) == nil)

        let httpOnly = Data("""
        {"ios":[{"versionName":"2.3.0","versionCode":30000,"desc":"note","ori":{"appStore":"http://example.com"}}]}
        """.utf8)
        #expect(VersionCheck.newestUpdate(in: httpOnly, currentBuild: 100) == nil)
    }

    @Test func checkReturnsNewestValidHttpsReleaseAboveCurrentBuild() async throws {
        let payload = Data("""
        {"ios":[
          {"versionName":"broken"},
          {"versionName":"2.3.0","versionCode":999999,"desc":"更新说明","ori":{"appStore":"https://apps.apple.com/app/id1"}}
        ]}
        """.utf8)
        StubURLProtocol.register(host: "file.unde.site") { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, payload)
        }
        let update = try #require(await VersionCheck.check(session: stubSession()))
        #expect(update.versionName == "2.3.0")
        #expect(update.versionCode == 999999)
        #expect(update.notes == "更新说明")
        #expect(update.url.absoluteString == "https://apps.apple.com/app/id1")
    }
}
