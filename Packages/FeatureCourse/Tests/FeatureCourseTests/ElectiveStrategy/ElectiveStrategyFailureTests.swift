import ExamKit
import Foundation
import GxuAuth
import GxuFoundation
import GxuTestSupport
import Testing
@testable import FeatureCourse

@MainActor @Suite struct ElectiveStrategyFailureTests {
    @Test func displaysAvailableDataWhenOnlyOneUpstreamFailsAndSurfacesErrorOnlyWhenBothEmpty() async throws {
        let selectedURL = try #require(Bundle.module.url(forResource: "selected-courses", withExtension: "json", subdirectory: "Fixtures"))
        let singlePageScoreJSON = """
        {"code":200,"message":"success","data":{"totalCount":1,"totalPage":1,"currentPage":1,"items":[{"id":"SCORE1","year":2025,"term":1,"courseName":"创新创业基础","credit":2.0,"score":85,"teacherName":"教师1","uploadAt":"2026-01-10 10:00:00"}]}}
        """

        let mock = MockBackendAPI()
        mock.stub("GET /jw/selected-courses", json: try Data(contentsOf: selectedURL))
        mock.stub("GET /jw/score", error: .network("offline"))
        let services = AppServices.preview(
            backend: mock,
            features: [CourseFeature.migrations, ExamRepository.migrations],
            studentId: "2025000000"
        )
        let model = ElectiveStrategyViewModel(services: services)
        await model.load()
        #expect(!model.courses.isEmpty)
        #expect(model.passedScores.isEmpty)
        #expect(model.error == nil)

        mock.stub("GET /jw/selected-courses", error: .network("offline"))
        mock.stub("GET /jw/score", json: singlePageScoreJSON)
        await model.load()
        #expect(!model.courses.isEmpty)
        #expect(!model.passedScores.isEmpty)
        #expect(model.error == nil)

        mock.stub("GET /jw/score", error: .network("still offline"))
        await model.load()
        #expect(!model.courses.isEmpty && !model.passedScores.isEmpty)
        #expect(model.error == nil)

        let emptyServices = AppServices.preview(
            backend: mock,
            features: [CourseFeature.migrations, ExamRepository.migrations],
            studentId: "2025000001"
        )
        let emptyModel = ElectiveStrategyViewModel(services: emptyServices)
        await emptyModel.load()
        #expect(emptyModel.courses.isEmpty && emptyModel.passedScores.isEmpty)
        #expect(emptyModel.error == .network("offline"))
    }
}
