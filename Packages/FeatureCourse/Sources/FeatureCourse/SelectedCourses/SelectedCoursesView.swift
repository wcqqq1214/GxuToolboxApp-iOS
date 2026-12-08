import ExamKit
import Foundation
import GxuAuth
import GxuDesign
import GxuFoundation
import Observation
import SwiftUI

@MainActor @Observable
final class SelectedCoursesViewModel {
    var scope: SelectedCourseScope = .all
    private(set) var courses: [SelectedCourse] = []
    private(set) var years: [Int] = TermOptions.years(enrollmentYear: nil)
    private(set) var isLoading = false
    private(set) var error: GxuError?
    private var hasContext = false
    private var loadVersion = 0

    private let api: SelectedCourseAPI
    private let repo: SelectedCourseRepository
    private let services: AppServices

    init(services: AppServices) {
        self.services = services
        api = SelectedCourseAPI(backend: services.backend)
        repo = SelectedCourseRepository(database: services.database)
    }

    func resolveYears() async {
        guard !hasContext else { return }
        hasContext = true
        years = await resolveTermContext(services: services).years
    }

    func load() async {
        guard let studentId = services.accounts.studentId else {
            error = .notLoggedIn(.jw)
            return
        }
        let scope = scope
        loadVersion += 1
        let version = loadVersion
        error = nil
        isLoading = true
        defer { if version == loadVersion { isLoading = false } }

        let cached = (try? await repo.list(studentId: studentId, scope: scope)) ?? []
        guard version == loadVersion else { return }
        courses = cached
        if case .term(let t) = scope, !t.isBackendQueryable { return }
        do {
            let remote = try await api.list(scope)
            guard !Task.isCancelled, version == loadVersion else { return }
            switch scope {
            case .all: try await repo.replaceAll(remote, studentId: studentId)
            case .term(let t): try await repo.replaceTerm(remote, studentId: studentId, term: t)
            }
            let stored = (try? await repo.list(studentId: studentId, scope: scope)) ?? remote
            guard version == loadVersion else { return }
            courses = stored
        } catch is CancellationError {
            return
        } catch {
            guard version == loadVersion else { return }
            self.error = error.gxuError
        }
    }
}

struct SelectedCourseGroup: Equatable, Identifiable {
    var year: Int
    var term: Int
    var courses: [SelectedCourse]
    var id: String { "\(year)-\(term)" }
    var credits: Double { courses.reduce(0) { $0 + $1.credit } }
    var title: String { Self.termTitle(year: year, term: term) }

    static func termTitle(year: Int, term: Int) -> String {
        "\(year)–\(year + 1) \(term == 1 ? "秋季" : term == 2 ? "春季" : "小学期")"
    }

    static func group(_ courses: [SelectedCourse], matching keyword: String = "") -> [SelectedCourseGroup] {
        let key = keyword.trimmingCharacters(in: .whitespaces)
        let filtered = key.isEmpty ? courses : courses.filter {
            $0.courseName.localizedCaseInsensitiveContains(key) || $0.teacher.localizedCaseInsensitiveContains(key) || $0.system.localizedCaseInsensitiveContains(key)
        }
        return Dictionary(grouping: filtered) { "\($0.year)-\($0.term)" }.values
            .map { SelectedCourseGroup(year: $0[0].year, term: $0[0].term, courses: $0) }
            .sorted { ($0.year, $0.term) > ($1.year, $1.term) }
    }
}

public struct SelectedCoursesView: View {
    @Environment(\.services) private var services

    public init() {}

    public var body: some View { Content(services: services) }

    private struct Content: View {
        @State private var model: SelectedCoursesViewModel
        @State private var keyword = ""

        init(services: AppServices) { _model = State(initialValue: SelectedCoursesViewModel(services: services)) }

        var body: some View {
            let groups = SelectedCourseGroup.group(model.courses, matching: keyword)
            List {
                ListLoadStatus(
                    error: model.error?.userMessage, isEmpty: model.courses.isEmpty, isLoading: model.isLoading,
                    loadingText: "正在查询已选课程…", empty: ("暂无已选课程", "books.vertical", nil)
                ) { Task { await model.load() } }
                if !model.courses.isEmpty && groups.isEmpty {
                    GxuEmptyView("没有匹配的课程", systemImage: "magnifyingglass").gxuClearListRow()
                }
                ForEach(groups) { group in
                    Section {
                        ForEach(group.courses) { SelectedCourseRow(course: $0) }
                    } header: {
                        Text("\(group.title) · \(group.courses.count)门 · \(ElectiveStrategy.number(group.credits))学分")
                    }
                }
            }
            .navigationTitle("已选课程")
            .navigationBarTitleDisplayMode(.inline)
            .gxuHidesTabChrome()
            .searchable(text: $keyword, prompt: "课程、教师或模块")
            .toolbar { scopeMenu }
            .task { await model.resolveYears() }
            .task(id: model.scope) { await model.load() }
            .refreshable { await model.load() }
        }

        private var scopeMenu: some View {
            Menu {
                Picker("范围", selection: $model.scope) {
                    Text("全部学期").tag(SelectedCourseScope.all)
                    ForEach(model.years.sorted(by: >), id: \.self) { year in
                        Text(verbatim: "\(year)–\(year + 1) 春季").tag(SelectedCourseScope.term(AcademicTerm(year: year, term: 2)))
                        Text(verbatim: "\(year)–\(year + 1) 秋季").tag(SelectedCourseScope.term(AcademicTerm(year: year, term: 1)))
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(scopeTitle)
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
            }
        }

        private var scopeTitle: String {
            switch model.scope {
            case .all: "全部学期"
            case .term(let t): SelectedCourseGroup.termTitle(year: t.year, term: t.term)
            }
        }
    }
}

private struct SelectedCourseRow: View {
    let course: SelectedCourse

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(course.courseName).font(.headline)
                Spacer()
                Text("\(ElectiveStrategy.number(course.credit)) 学分").font(.subheadline).foregroundStyle(.secondary)
            }
            Text([course.teacher, course.system, course.selectionType].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
            if !course.location.isEmpty {
                Text(course.location.replacingOccurrences(of: ";", with: "、"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if course.isOnline {
                Label("网课", systemImage: "wifi").font(.caption).foregroundStyle(.tint)
            }
        }
        .padding(.vertical, 2)
    }
}
