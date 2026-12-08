import ExamKit
import Foundation
import GxuAuth
import GxuDesign
import GxuFoundation
import Observation
import ScheduleKit
import ScheduleUI
import SwiftUI

@MainActor @Observable
final class ExamInfoViewModel {
    var term: AcademicTerm
    private(set) var sections = ExamSections()
    private(set) var isLoading = false
    private(set) var hasResolvedInitialTerm = false
    private(set) var years = TermOptions.years(enrollmentYear: nil)
    private(set) var error: GxuError?

    private let api: ExamAPI
    private let repo: ExamRepository
    private let services: AppServices

    init(services: AppServices, term: AcademicTerm = TermOptions.defaultTerm()) {
        self.services = services
        self.api = ExamAPI(backend: services.backend)
        self.repo = ExamRepository(database: services.database)
        self.term = term
    }

    var totalCount: Int { sections.notPast.count + sections.past.count }
    var hasData: Bool { totalCount > 0 }

    func resolveInitialTerm() async {
        guard !hasResolvedInitialTerm else { return }
        let context = await resolveTermContext(services: services)
        term = context.term
        years = context.years
        hasResolvedInitialTerm = true
    }

    func load() async {
        guard hasResolvedInitialTerm else { return }
        guard let studentId = services.accounts.studentId else {
            error = .notLoggedIn(.jw)
            return
        }
        let term = term
        error = nil
        isLoading = true
        defer { if self.term == term { isLoading = false } }

        if let cached = try? await repo.exams(studentId: studentId, term: term), !Task.isCancelled, self.term == term {
            apply(cached)
        }
        do {
            let remote = try await api.exams(term)
            guard !Task.isCancelled, self.term == term else { return }
            try await repo.replaceExams(remote, studentId: studentId, term: term)
            apply(remote)
        } catch is CancellationError {
        } catch {
            if self.term == term { self.error = error.gxuError }
        }
    }

    private func apply(_ exams: [Exam]) {
        let now = Date.now
        sections = ExamSorting.sections(exams.map { ExamItem($0, now: now) })
    }
}

public struct ExamInfoView: View {
    @Environment(\.services) private var services

    public init() {}

    public var body: some View { Content(services: services) }

    private struct Content: View {
        @State private var model: ExamInfoViewModel
        @State private var selectedExam: GridExam?

        init(services: AppServices) {
            _model = State(initialValue: ExamInfoViewModel(services: services))
        }

        var body: some View {
            List {
                Section { TermMenu(years: model.years, year: yearBinding, term: termBinding) }
                errorSection(model.error, hasData: model.hasData) { Task { await model.load() } }
                if model.hasData {
                    section("即将开考", model.sections.notPast)
                    section("已结束", model.sections.past)
                } else if model.isLoading {
                    GxuLoadingView("正在查询考试安排…").gxuClearListRow(minHeight: 240)
                } else if model.error == nil {
                    GxuEmptyView("本学期暂无考试安排", systemImage: "calendar").gxuClearListRow()
                }
            }
            .navigationTitle("考试信息")
            .navigationBarTitleDisplayMode(.inline)
            .gxuHidesTabChrome()
            .task { await model.resolveInitialTerm() }
            .task(id: LoadKey(value: model.term, ready: model.hasResolvedInitialTerm)) { await model.load() }
            .refreshable { await model.load() }
            .sheet(item: $selectedExam) { ExamDetailSheet(exam: $0) }
        }

        private var yearBinding: Binding<Int> {
            Binding(get: { model.term.year }, set: { model.term = AcademicTerm(year: $0, term: model.term.term) })
        }

        private var termBinding: Binding<Int?> {
            Binding(get: { model.term.term }, set: { model.term = AcademicTerm(year: model.term.year, term: $0 ?? 1) })
        }

        private func detailExam(_ item: ExamItem) -> GridExam? {
            guard let start = item.date, let end = item.endsAt, end > start else { return nil }
            return GridExam(
                id: item.id, title: item.exam.course, location: item.exam.classroom,
                seat: item.exam.seatText, kind: item.exam.type, start: start, end: end
            )
        }

        @ViewBuilder
        private func section(_ title: String, _ items: [ExamItem]) -> some View {
            if !items.isEmpty {
                Section(title) {
                    ForEach(items) { item in
                        if let exam = detailExam(item) {
                            Button { selectedExam = exam } label: {
                                HStack {
                                    ExamRow(item: item)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("查看考试详情并添加到日历")
                        } else {
                            ExamRow(item: item)
                        }
                    }
                }
            }
        }
    }
}

private struct ExamRow: View {
    let item: ExamItem

    private var detail: String {
        [item.exam.classroom, item.status == .past ? "" : item.exam.seatText].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        let summary = item.displaySummary()
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.exam.course).font(.headline)
                Spacer()
                if item.status != .past, let countdown = summary.urgentCountdown {
                    Text(countdown).foregroundStyle(.red).font(.subheadline.bold())
                }
            }
            Text(summary.timeLine).font(.subheadline)
            if !detail.isEmpty {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .opacity(item.status == .past ? 0.6 : 1)
        .padding(.vertical, 2)
    }
}
