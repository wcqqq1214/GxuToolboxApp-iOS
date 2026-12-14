import ExamKit
import Foundation
import GxuAuth
import GxuFoundation
import GxuTestSupport
import Testing
@testable import FeatureCourse

@MainActor @Suite struct ElectiveStrategyFailureTests {
    @Test func preservesProgressWhenScoreFetchFailsAndRetainsCacheOnRefreshFailure() async throws {
        let progressURL = try #require(Bundle.module.url(forResource: "elective-progress", withExtension: "json", subdirectory: "Fixtures"))
        let progressData = try Data(contentsOf: progressURL)
        struct Envelope: Decodable { var data: ElectiveProgress }
        let studentId = try JSONDecoder().decode(Envelope.self, from: progressData).data.studentId

        let mock = MockBackendAPI()
        mock.stub("GET /jw/elective-progress", json: progressData)
        mock.stub("GET /jw/score", error: .network("offline"))
        let services = AppServices.preview(
            backend: mock,
            features: [CourseFeature.migrations, ExamRepository.migrations],
            studentId: studentId
        )
        let model = ElectiveProgressModel(services: services)
        await model.load()
        #expect(model.data != nil)
        #expect(!model.isCached)
        #expect(model.error == nil)

        mock.stub("GET /jw/elective-progress", error: .network("offline"))
        await model.load()
        #expect(model.data != nil)
        #expect(model.isCached)
        #expect(model.error != nil)

        let emptyServices = AppServices.preview(
            backend: mock,
            features: [CourseFeature.migrations, ExamRepository.migrations],
            studentId: studentId + "_empty"
        )
        let emptyModel = ElectiveProgressModel(services: emptyServices)
        await emptyModel.load()
        #expect(emptyModel.data == nil)
        #expect(!emptyModel.isCached)
        #expect(emptyModel.error != nil)
    }
}
