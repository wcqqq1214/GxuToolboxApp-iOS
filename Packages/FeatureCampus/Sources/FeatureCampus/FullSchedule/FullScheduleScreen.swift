import Foundation
import GxuAuth
import GxuDesign
import GxuFoundation
import Observation
import ScheduleKit
import SwiftUI

public struct ClassMoment: Sendable, Hashable {
    public var week: Int
    public var weekday: Int
    public var period: Int

    public init(week: Int, weekday: Int, period: Int) {
        self.week = week
        self.weekday = weekday
        self.period = period
    }

    public static func now(term: TermCalendar, now: Date = .now) -> ClassMoment {
        let minutes = Double(ClassPeriods.position(at: now, calendar: term.calendar))
        let period = min(max(Int(minutes.rounded(.down)) + 1, 1), ClassPeriods.count)
        return ClassMoment(week: term.clampedWeek(at: now), weekday: term.weekday(of: now), period: period)
    }
}

public enum Occupancy {
    public static func course(in schedule: Schedule, at moment: ClassMoment) -> TheoryCourse? {
        schedule.theoryList.first {
            $0.isValid && $0.weekday == moment.weekday && $0.weeks.contains(moment.week)
                && ($0.begin...$0.end).contains(moment.period)
        }
    }
}

struct ClassInSession: Identifiable, Sendable {
    let info: ClassInfo
    let course: TheoryCourse
    var id: String { info.classId }
}

@MainActor @Observable
final class FullScheduleModel {
    enum Phase: Equatable {
        case idle
        case running
        case finished
        case failed(String)
    }

    private(set) var schools: [School] = []
    private(set) var phase: Phase = .idle
    private(set) var total = 0
    private(set) var checked = 0
    private(set) var failedCount = 0
    private(set) var results: [ClassInSession] = []
    private(set) var majorNames: [String: String] = [:]

    var term: AcademicTerm?
    var schoolId = ""
    var moment = ClassMoment(week: 1, weekday: 1, period: 1)

    private var api: CampusAPI?
    private var runTask: Task<Void, Never>?
    private var scanRevision = 0
    private nonisolated static let maxConcurrentScheduleRequests = 6

    func start(services: AppServices, context: CampusContext) async {
        guard api == nil else { return }
        let api = CampusAPI(backend: services.backend)
        self.api = api
        term = context.defaultTerm
        resetMoment(context: context)
        do {
            schools = try await api.schools().filter { $0.name.hasSuffix("学院") }
        } catch {
            phase = .failed(error.gxuUserMessage)
            return
        }
        let profile = await CampusContext.userProfile(services)
        schoolId = schools.first { $0.name == profile?.college }?.id ?? schools.first?.id ?? ""
        #if DEBUG
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-GxuCampusMoment"), i + 1 < args.count {
            let parts = args[i + 1].split(separator: ",").compactMap { Int($0) }
            if parts.count == 3 { moment = ClassMoment(week: parts[0], weekday: parts[1], period: parts[2]) }
        }
        if args.contains("-GxuCampusAutoRun") { run() }
        #endif
    }

    func resetMoment(context: CampusContext) {
        if let term, let calendar = context.termCalendar(for: term) { moment = .now(term: calendar) }
    }

    func cancel() {
        runTask?.cancel()
        runTask = nil
        if phase == .running { phase = .idle }
    }

    func run() {
        guard let api, let term, !schoolId.isEmpty else { return }
        runTask?.cancel()
        scanRevision += 1
        let requestRevision = scanRevision
        let (school, moment) = (schoolId, moment)
        results = []
        grouped = []
        total = 0
        checked = 0
        failedCount = 0
        phase = .running
        runTask = Task { [weak self] in
            do {
                async let majors = (try? await api.majors(grade: "", school: school)) ?? []
                let classes = try await api.classes(term: term, school: school)
                let names = Dictionary(uniqueKeysWithValues: (await majors).map { ($0.majorId, $0.majorName) })
                guard !Task.isCancelled, self?.scanRevision == requestRevision else { return }
                self?.total = classes.count
                self?.majorNames = names
                self?.rebuildGrouped()
                await Self.scan(classes: classes, term: term, moment: moment, api: api) { outcome in
                    self?.record(outcome, scanRevision: requestRevision)
                }
                if !Task.isCancelled, self?.scanRevision == requestRevision { self?.phase = .finished }
            } catch {
                if error.isCancellation || self?.scanRevision != requestRevision { return }
                self?.phase = .failed(error.gxuUserMessage)
            }
        }
    }

    enum Outcome: Sendable {
        case inSession(ClassInSession), free, failed
    }

    private func record(_ outcome: Outcome, scanRevision requestRevision: Int) {
        guard requestRevision == scanRevision else { return }
        checked += 1
        switch outcome {
        case .inSession(let item):
            results.append(item)
            rebuildGrouped()
        case .free: break
        case .failed: failedCount += 1
        }
    }

    private nonisolated static func scan(
        classes: [ClassInfo], term: AcademicTerm, moment: ClassMoment, api: CampusAPI,
        report: @escaping @Sendable @MainActor (Outcome) -> Void
    ) async {
        await withTaskGroup(of: Void.self) { group in
            var iterator = classes.makeIterator()
            func addNext() -> Bool {
                guard let info = iterator.next() else { return false }
                group.addTask {
                    if Task.isCancelled { return }
                    do {
                        let schedule = try await ClassScheduleCache.shared.schedule(term: term, of: info, api: api)
                        let outcome: Outcome = Occupancy.course(in: schedule, at: moment).map { .inSession(ClassInSession(info: info, course: $0)) } ?? .free
                        await report(outcome)
                    } catch {
                        if !error.isCancellation { await report(.failed) }
                    }
                }
                return true
            }
            for _ in 0..<maxConcurrentScheduleRequests where addNext() {}
            while await group.next() != nil {
                if Task.isCancelled { group.cancelAll(); break }
                _ = addNext()
            }
        }
    }

    private(set) var grouped: [(major: String, items: [ClassInSession])] = []

    private func rebuildGrouped() {
        grouped = Dictionary(grouping: results, by: \.info.majorId)
            .map { id, items in
                (major: majorNames[id] ?? "其他专业", items: items.sorted { $0.info.className < $1.info.className })
            }
            .sorted { $0.major < $1.major }
    }
}

struct FullScheduleView: View {
    @Environment(\.services) private var services
    @State private var context = CampusContext()
    @State private var model = FullScheduleModel()
    @State private var editingFilters = false

    var body: some View {
        Group {
            if let failure = context.failure {
                GxuErrorView(failure) { Task { await context.load(services: services) } }
            } else if context.terms.isEmpty {
                GxuLoadingView("正在加载…")
            } else {
                list
            }
        }
        .navigationTitle("全校课表")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await context.load(services: services)
            await model.start(services: services, context: context)
        }
        .onDisappear { model.cancel() }
    }

    private var list: some View {
        List {
            if showFilters {
                Section {
                    Picker("学院", selection: $model.schoolId) {
                        ForEach(model.schools) { Text($0.name).tag($0.id) }
                    }
                    momentPickers
                } header: {
                    Text("查询条件")
                } footer: {
                    Text("查看这一刻这个学院有哪些班级正在上课。需要逐个读取班级课表，学院班级多时要等一会儿，读取过的班级课表会缓存。")
                }

                Section {
                    Button("开始查询", systemImage: "magnifyingglass") {
                        editingFilters = false
                        model.run()
                    }
                    .disabled(model.schoolId.isEmpty)
                }
            } else {
                Section {
                    Button { editingFilters = true } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.schools.first { $0.id == model.schoolId }?.name ?? "").foregroundStyle(Color.primary)
                                Text(momentSummary).font(.footnote).foregroundStyle(Color.secondary)
                            }
                            Spacer()
                            if model.phase == .running {
                                Button("停止", role: .destructive) { model.cancel() }.buttonStyle(.borderless)
                            } else {
                                Text("修改").font(.subheadline)
                            }
                        }
                    }
                }
            }

            resultSections
        }
    }

    private var showFilters: Bool {
        editingFilters || (model.phase != .running && model.phase != .finished)
    }

    private var momentSummary: String {
        "\(model.term?.displayName ?? "") · 第 \(model.moment.week) 周 \(WeekdayName.full(model.moment.weekday)) 第 \(model.moment.period) 节"
    }

    @ViewBuilder
    private var resultSections: some View {
        switch model.phase {
        case .idle:
            EmptyView()
        case .failed(let message):
            Section { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        case .running, .finished:
            Section {
                if model.total > 0 {
                    VStack(alignment: .leading, spacing: GxuDesign.Spacing.s) {
                        ProgressView(value: Double(model.checked), total: Double(max(model.total, 1)))
                        Text(progressText).font(.footnote).foregroundStyle(.secondary)
                    }
                } else if model.phase == .running {
                    HStack { ProgressView(); Text("正在获取班级列表…").foregroundStyle(.secondary) }
                }
            }
            if model.phase == .finished, model.results.isEmpty {
                Section { Text("这个时刻没有班级上课").foregroundStyle(.secondary) }
            }
            ForEach(model.grouped, id: \.major) { group in
                Section("\(group.major)（\(group.items.count)）") {
                    ForEach(group.items) { item in
                        NavigationLink {
                            ClassScheduleDetailView(info: item.info, term: model.term ?? context.terms[0], context: context)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.info.className)
                                Text([item.course.courseName, item.course.venueName].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    private var progressText: String {
        var text = "已查询 \(model.checked) / \(model.total) 个班级，\(model.results.count) 个班正在上课"
        if model.failedCount > 0 { text += "，\(model.failedCount) 个班级读取失败" }
        return text
    }

    @ViewBuilder
    private var momentPickers: some View {
        Picker("学期", selection: Binding(get: { model.term }, set: { model.term = $0; model.resetMoment(context: context) })) {
            ForEach(context.terms, id: \.self) { Text($0.displayName).tag(Optional($0)) }
        }
        let weekCount = model.term.flatMap { context.termCalendar(for: $0)?.weekCount } ?? 20
        Picker("周次", selection: $model.moment.week) {
            ForEach(1...weekCount, id: \.self) { Text("第 \($0) 周").tag($0) }
        }
        Picker("星期", selection: $model.moment.weekday) {
            ForEach(1...7, id: \.self) { Text(WeekdayName.full($0)).tag($0) }
        }
        Picker("节次", selection: $model.moment.period) {
            ForEach(ClassPeriods.all, id: \.number) { Text("第 \($0.number) 节  \($0.startText)").tag($0.number) }
        }
        Button("回到现在", systemImage: "clock.arrow.circlepath") { model.resetMoment(context: context) }
    }
}
