import GxuAuth
import GxuDesign
import GxuFoundation
import Observation
import SwiftUI

@MainActor @Observable
final class TeacherSearchModel {
    var draftQuery = ""
    private(set) var submittedQuery = ""
    private(set) var results: [TeacherSummary] = []
    private(set) var total = 0
    private(set) var page = 1
    private(set) var pages = 0
    private(set) var isSearching = false
    private(set) var isLoadingMore = false
    private(set) var searchError: String?
    private(set) var moreError: String?
    private var searchRevision = 0
    private let api: TeacherAPI

    init(services: AppServices) {
        api = TeacherAPI(backend: services.backend)
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-GxuTeacherKeyword"), i + 1 < args.count { draftQuery = args[i + 1] }
        #endif
    }

    var hasMore: Bool { page < pages }
    var hasSubmittedQuery: Bool { !submittedQuery.isEmpty }

    func search() async {
        let query = draftQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        clearState(submitted: query, searching: true)
        let requestRevision = searchRevision
        defer { if searchRevision == requestRevision { isSearching = false } }
        do {
            let first = try await api.search(query)
            guard searchRevision == requestRevision else { return }
            results = first.list
            pages = first.pages
            total = first.total
        } catch is CancellationError {
        } catch {
            guard searchRevision == requestRevision else { return }
            searchError = error.gxuUserMessage
        }
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore, !isSearching, moreError == nil else { return }
        searchRevision += 1
        let requestRevision = searchRevision
        isLoadingMore = true
        defer { if searchRevision == requestRevision { isLoadingMore = false } }
        do {
            let next = try await api.search(submittedQuery, page: page + 1)
            guard searchRevision == requestRevision else { return }
            results += next.list
            page += 1
            pages = next.pages
            total = next.total
        } catch is CancellationError {
        } catch {
            guard searchRevision == requestRevision else { return }
            moreError = error.gxuUserMessage
        }
    }

    func retryMore() async {
        moreError = nil
        await loadMore()
    }

    func reset() {
        draftQuery = ""
        clearState(submitted: "", searching: false)
    }

    private func clearState(submitted: String, searching: Bool) {
        searchRevision += 1
        submittedQuery = submitted
        results = []
        total = 0
        page = 1
        pages = 0
        searchError = nil
        moreError = nil
        isLoadingMore = false
        isSearching = searching
    }
}

public struct TeacherSearchView: View {
    @Environment(\.services) private var services

    public init() {}

    public var body: some View { Content(services: services) }

    private struct Content: View {
        @State private var model: TeacherSearchModel

        init(services: AppServices) { _model = State(initialValue: TeacherSearchModel(services: services)) }

        var body: some View {
            Group {
                if !model.hasSubmittedQuery && !model.isSearching {
                    GxuEmptyView("搜索教师信息", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemGroupedBackground))
                } else {
                    results
                }
            }
            .navigationTitle("教师查询")
            .navigationBarTitleDisplayMode(.inline)
            .gxuHidesTabChrome()
            .searchable(text: $model.draftQuery, prompt: "姓名 / 单位 / 职称 / 一级学科")
            .onSubmit(of: .search) { Task { await model.search() } }
            #if DEBUG
            .task { if !model.draftQuery.isEmpty { await model.search() } }
            #endif
            .onChange(of: model.draftQuery) { _, query in
                if query.isEmpty && model.hasSubmittedQuery { model.reset() }
            }
        }

        private var results: some View {
            List {
                if model.isSearching {
                    GxuLoadingView("正在查询教师信息…").gxuClearListRow(minHeight: 240)
                } else if let error = model.searchError {
                    GxuErrorView(error) { Task { await model.search() } }.gxuClearListRow()
                } else if model.results.isEmpty {
                    GxuEmptyView("暂无匹配教师", systemImage: "person.text.rectangle").gxuClearListRow()
                } else {
                    Section("共有 \(model.total) 个结果") {
                        ForEach(model.results) { teacher in
                            NavigationLink { TeacherDetailView(teacher: teacher) } label: {
                                TeacherRow(teacher: teacher)
                            }
                        }
                        if model.hasMore || model.moreError != nil { footer }
                    }
                }
            }
        }

        @ViewBuilder
        private var footer: some View {
            if let error = model.moreError {
                Button("\(error) 点按重试") { Task { await model.retryMore() } }.foregroundStyle(.red)
            } else {
                ProgressView().frame(maxWidth: .infinity).task { await model.loadMore() }
            }
        }
    }
}

public struct TeacherDetailView: View {
    @Environment(\.services) private var services
    let teacher: TeacherSummary
    let leader: SchoolLeader?

    public init(teacher: TeacherSummary) {
        self.teacher = teacher
        self.leader = nil
    }

    init(teacher: TeacherSummary, leader: SchoolLeader?) {
        self.teacher = teacher
        self.leader = leader
    }

    public var body: some View { Content(services: services, teacher: teacher, leader: leader) }

    private struct Content: View {
        @State private var model: TeacherDetailModel
        let teacher: TeacherSummary

        init(services: AppServices, teacher: TeacherSummary, leader: SchoolLeader?) {
            self.teacher = teacher
            _model = State(initialValue: TeacherDetailModel(services: services, teacher: teacher, leader: leader))
        }

        var body: some View {
            List {
                if model.isLoading {
                    GxuLoadingView("正在加载…").gxuClearListRow(minHeight: 240)
                } else if let error = model.error {
                    GxuErrorView(error) { Task { await model.load() } }.gxuClearListRow()
                } else {
                    Section {
                        TeacherHeaderCard(
                            info: model.headerInfo,
                            name: model.headerInfo?.name ?? teacher.name,
                            unit: teacher.unit,
                            photo: model.photoURL
                        )
                    }
                    if let leader = model.leader {
                        let duties = ([leader.position].filter { !$0.isEmpty } + leader.duties).joined(separator: "\n")
                        if !duties.isEmpty { Section("职务与分工") { Text(duties) } }
                    }
                    ForEach(model.sections) { TeacherSectionView(section: $0) }
                }
            }
            .navigationTitle("教师信息")
            .navigationBarTitleDisplayMode(.inline)
            .gxuHidesTabChrome()
            .task { await model.load() }
        }
    }
}

@MainActor @Observable
final class TeacherDetailModel {
    private(set) var headerInfo: TeacherHeader?
    private(set) var photoURL: URL?
    private(set) var sections: [TeacherSection] = []
    private(set) var isLoading = true
    private(set) var error: String?
    private let api: TeacherAPI
    private let teacher: TeacherSummary
    let leader: SchoolLeader?

    init(services: AppServices, teacher: TeacherSummary, leader: SchoolLeader? = nil) {
        api = TeacherAPI(backend: services.backend)
        self.teacher = teacher
        self.leader = leader
        self.photoURL = teacher.avatarURL
    }

    func load() async {
        isLoading = true
        error = nil
        headerInfo = nil
        photoURL = teacher.avatarURL
        sections = []
        defer { isLoading = false }
        do {
            guard let detail = try await api.profile(name: teacher.name, unit: teacher.unit) else {
                if leader == nil { error = "暂无教师信息" }
                return
            }
            headerInfo = TeacherHeader.make(detail, fallbackName: teacher.name)
            photoURL = TeacherAvatarURL.url(detail.base.pic) ?? teacher.avatarURL
            sections = TeacherSections.build(detail)
        } catch is CancellationError {
        } catch {
            if leader == nil { self.error = error.gxuUserMessage }
        }
    }
}

private struct TeacherAvatar: View {
    let url: URL?
    let name: String
    var size: CGSize = CGSize(width: 56, height: 56)
    var cornerRadius: CGFloat = 8

    var body: some View {
        ZStack {
            Color.accentColor.opacity(0.15)
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)))
                .font(.system(size: size.width * 0.42, weight: .semibold)).foregroundStyle(Color.accentColor)
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct TeacherRow: View {
    let teacher: TeacherSummary

    var body: some View {
        HStack(spacing: 14) {
            TeacherAvatar(url: teacher.avatarURL, name: teacher.name, size: CGSize(width: 52, height: 68), cornerRadius: 8)
            VStack(alignment: .leading, spacing: 4) {
                Text(teacher.name).font(.headline)
                if !teacher.unit.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "building.2").imageScale(.small)
                        Text(teacher.unit).lineLimit(2)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct TeacherHeaderCard: View {
    let info: TeacherHeader?
    let name: String
    let unit: String
    let photo: URL?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            TeacherAvatar(url: photo, name: name, size: CGSize(width: 100, height: 136), cornerRadius: 10)
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.title2.bold()).foregroundStyle(Color.accentColor)
                if !unit.isEmpty { Text(unit).font(.subheadline).foregroundStyle(.secondary) }
                if let info {
                    if !info.badges.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(info.badges, id: \.self) { badge in
                                Text(badge)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                            }
                        }
                    }
                    if !info.infoLine.isEmpty { Text(info.infoLine.joined(separator: " · ")).font(.subheadline) }
                    if !info.address.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Image(systemName: "mappin.and.ellipse").imageScale(.small)
                            Text(info.address)
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    if !info.updatedAt.isEmpty {
                        Text("更新于 \(info.updatedAt)").font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }
}

private struct TeacherSectionView: View {
    let section: TeacherSection

    private var rows: [(label: String, value: String)]? {
        guard section.id == "education" || section.id == "contact" else { return nil }
        let lines = section.text.split(separator: "\n", omittingEmptySubsequences: true)
        let parsed = lines.compactMap { line -> (label: String, value: String)? in
            guard let separator = line.range(of: "：") else { return nil }
            return (String(line[..<separator.lowerBound]), String(line[separator.upperBound...]))
        }
        return parsed.count == lines.count && !parsed.isEmpty ? parsed : nil
    }

    var body: some View {
        Section(section.title) {
            if let rows {
                ForEach(rows, id: \.label) { row in
                    LabeledContent(row.label) {
                        Text(row.value).multilineTextAlignment(.trailing).textSelection(.enabled)
                    }
                }
            } else {
                Text(section.text).lineSpacing(4).textSelection(.enabled)
            }
        }
    }
}
