import ExamKit
import Foundation
import GxuAuth
import GxuFoundation
import Observation

enum UsualScoreState: Equatable {
    case loading
    case loaded([UsualScoreItem])
    case failed(String)
}

enum ScoreHistory {
    static func matching(_ scores: [Score], query: String) -> [Score] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return scores.filter {
            query.isEmpty || $0.courseName.localizedStandardContains(query) || $0.teacherName.localizedStandardContains(query)
        }
    }

    static func title(for group: ScoreGroup) -> String {
        if group.term == 0 { return "\(group.year)–\(group.year + 1) · 未标明学期" }
        if group.term > 2 { return "\(group.year)–\(group.year + 1) · 其他学期（\(group.term)）" }
        return group.title
    }
}

@MainActor @Observable
final class ScoreViewModel {
    struct Query: Hashable {
        var year: Int
        var term: Int?
        var isAll = false

        static var all: Query { Query(year: TermOptions.academicYear(), term: nil, isAll: true) }
    }

    var query: Query
    private(set) var scores: [Score] = [] {
        didSet { updateGpaCache() }
    }
    private(set) var gpaSummary: (resolution: RetakeResolution, result: GpaResult) = (
        RetakeRule.resolve([]),
        GpaCalculator.calculate([])
    )
    private(set) var countedGroups: [ScoreGroup] = []
    private(set) var lastSyncedAt: Date?
    private(set) var isLoading = false
    private(set) var isQueryReady = false
    private var hasStartedResolvingTermContext = false
    private(set) var years = TermOptions.years(enrollmentYear: nil)
    private(set) var error: GxuError?
    private(set) var usual: [String: UsualScoreState] = [:]
    private(set) var pending: [PendingCourse] = []

    private let pendingSource: (any PendingCourseSource)?
    private var loadRevision = 0
    private let api: ScoreAPI
    private let repo: ExamRepository
    private let services: AppServices

    init(services: AppServices, query: Query? = nil, pendingSource: (any PendingCourseSource)? = nil) {
        self.services = services
        self.pendingSource = pendingSource
        self.isQueryReady = query != nil
        self.api = ScoreAPI(backend: services.backend)
        self.repo = ExamRepository(database: services.database)
        let initial = TermOptions.defaultTerm()
        self.query = query ?? Query(year: initial.year, term: initial.term)
    }

    func resolveInitialTerm() async {
        guard !hasStartedResolvingTermContext else { return }
        hasStartedResolvingTermContext = true
        let context = await resolveTermContext(services: services)
        years = context.years
        if !isQueryReady {
            query = Query(year: context.term.year, term: context.term.term)
            isQueryReady = true
        }
    }

    func load() async {
        loadRevision += 1
        let revision = loadRevision
        let session = services.accounts.jwSessionID
        guard isQueryReady else { return }
        guard let studentId = services.accounts.studentId else {
            error = .notLoggedIn(.jw)
            return
        }
        let query = query
        let isCurrent = {
            self.loadRevision == revision && self.query == query
                && self.services.accounts.jwSessionID == session && !Task.isCancelled
        }
        error = nil
        isLoading = true
        defer { if loadRevision == revision { isLoading = false } }

        await showCached(studentId: studentId, query: query, isCurrent: isCurrent)
        guard isCurrent() else { return }

        if query.isAll {
            do {
                let remote = try await api.allScores()
                guard isCurrent() else { return }
                try await repo.replaceAllScores(remote, studentId: studentId)
            } catch is CancellationError {
                return
            } catch {
                guard isCurrent() else { return }
                self.error = error.gxuError
            }
        } else {
            let terms = query.term.map { [$0] } ?? [1, 2]
            let api = self.api
            let year = query.year
            let outcomes = await withTaskGroup(of: (Int, Result<[Score], Error>).self) { group in
                for term in terms {
                    group.addTask {
                        do { return (term, .success(try await api.scores(AcademicTerm(year: year, term: term)))) }
                        catch { return (term, .failure(error)) }
                    }
                }
                var collected: [(Int, Result<[Score], Error>)] = []
                for await item in group { collected.append(item) }
                return collected
            }
            var failures: [GxuError] = []
            var succeeded = 0
            for (term, outcome) in outcomes {
                switch outcome {
                case .success(let remote):
                    guard isCurrent() else { return }
                    do {
                        try await repo.replaceScores(remote, studentId: studentId, year: query.year, term: term)
                        succeeded += 1
                    } catch is CancellationError {
                        return
                    } catch {
                        failures.append(error.gxuError)
                    }
                case .failure(let err):
                    if err is CancellationError { return }
                    failures.append(err.gxuError)
                }
            }
            guard isCurrent() else { return }
            if succeeded == 0, let first = failures.first { error = first }
        }
        guard isCurrent() else { return }
        await showCached(studentId: studentId, query: query, isCurrent: isCurrent)
        await loadPending(studentId: studentId, query: query, isCurrent: isCurrent)
    }

    private func loadPending(studentId: String, query: Query, isCurrent: () -> Bool) async {
        guard isCurrent() else { return }
        guard let pendingSource, !query.isAll, let term = query.term else {
            pending = []
            return
        }
        let ids = Set(scores.map(\.id))
        let list = await pendingSource.pendingCourses(studentId: studentId, term: AcademicTerm(year: query.year, term: term), scoredClassIds: ids)
        guard isCurrent() else { return }
        pending = list
    }

    private func showCached(studentId: String, query: Query, isCurrent: () -> Bool) async {
        let cached = (try? await query.isAll ? repo.allScores(studentId: studentId) : repo.scores(studentId: studentId, year: query.year, term: query.term)) ?? []
        let synced = (try? await query.isAll ? repo.allLastSyncedAt(studentId: studentId) : repo.lastSyncedAt(studentId: studentId, year: query.year, term: query.term)) ?? nil
        guard isCurrent() else { return }
        scores = cached
        lastSyncedAt = synced
    }

    func loadUsual(for score: Score) async {
        switch usual[score.id] {
        case .loading, .loaded: return
        case .failed, nil: break
        }
        guard let studentId = services.accounts.studentId else { return }
        usual[score.id] = .loading
        if let cached = try? await repo.usualScores(studentId: studentId, scoreId: score.id) {
            usual[score.id] = .loaded(cached)
            return
        }
        do {
            let items = try await api.usualScores(year: score.year, term: score.term, id: score.id)
            try? await repo.saveUsualScores(items, studentId: studentId, scoreId: score.id)
            usual[score.id] = .loaded(items)
        } catch is CancellationError {
            usual[score.id] = nil
        } catch {
            usual[score.id] = .failed("获取平时成绩失败")
        }
    }

    private func updateGpaCache() {
        let resolution = RetakeRule.resolve(scores)
        gpaSummary = (resolution, GpaCalculator.calculate(resolution.counted))
        countedGroups = ScoreGroup.group(resolution.counted)
    }
}
