import Foundation
import GxuAuth
import GxuFoundation
import Observation

struct OAFileReadReceipt: Equatable, Sendable {
    let account: String
    let fileID: Int
}

@MainActor @Observable
final class OAFilesModel {
    private(set) var rows: [OAFileRow] = []
    private(set) var isLoading = false
    private(set) var error: GxuError?
    private(set) var hasMore = false
    var typeId = 0
    var keyword = ""

    private var readIDs: [String: Set<Int>] = [:]
    private var account: String?
    private var page = 1
    private var listRevision = 0
    private let services: AppServices

    init(services: AppServices) {
        self.services = services
    }

    private(set) var isDemo = false
    var hasAccount: Bool { isDemo || services.accounts.states[.oa] != .noAccount }

    static func demo(services: AppServices) -> OAFilesModel {
        let model = OAFilesModel(services: services)
        model.isDemo = true
        model.rows = [
            OAFileRow(id: 1, title: "关于做好 2026 年秋季学期期末考试工作的通知", fileNum: "西大教〔2026〕31号", typeName: "行政文件", department: "教务处", date: "2026-11-03", isUrgent: true, isRead: false),
            OAFileRow(id: 2, title: "关于召开学校第十二次党代会的通知", fileNum: "西大党〔2026〕27号", typeName: "党委文件", department: "党委办公室", date: "2026-11-02", isUrgent: false, isRead: false),
            OAFileRow(id: 3, title: "2026 年度大学生创新创业训练计划项目申报通知", fileNum: "西大教〔2026〕29号", typeName: "行政文件", department: "教务处", date: "2026-10-28", isUrgent: false, isRead: true),
        ]
        return model
    }

    func didRead(_ receipt: OAFileReadReceipt) {
        readIDs[receipt.account, default: []].insert(receipt.fileID)
        guard account == receipt.account, services.accounts.savedUsername(.oa) == receipt.account else { return }
        for index in rows.indices where rows[index].id == receipt.fileID { rows[index].isRead = true }
    }

    func reload() async {
        guard hasAccount, let oa = services.accounts.oa else { error = .notLoggedIn(.oa); return }
        let currentAccount = services.accounts.savedUsername(.oa)
        if account != currentAccount { rows = []; hasMore = false }
        account = currentAccount
        listRevision += 1
        page = 1
        await load(OAFilesAPI(session: oa), reset: true)
    }

    func loadMoreIfNeeded(current row: OAFileRow) async {
        guard row.id == rows.last?.id || account != services.accounts.savedUsername(.oa) else { return }
        await loadMore()
    }

    func loadMore() async {
        guard account == services.accounts.savedUsername(.oa) else { await reload(); return }
        guard hasMore, !isLoading, let oa = services.accounts.oa else { return }
        await load(OAFilesAPI(session: oa), reset: false)
    }

    private func load(_ api: OAFilesAPI, reset: Bool) async {
        let requestRevision = listRevision
        let requestAccount = account
        isLoading = true
        defer { if requestRevision == listRevision { isLoading = false } }
        do {
            let result = try await api.list(page: page, typeId: typeId, keyword: keyword)
            guard requestRevision == listRevision, requestAccount == services.accounts.savedUsername(.oa) else { return }
            let readSet = requestAccount.flatMap { readIDs[$0] } ?? []
            var seen = Set(reset ? [] : rows.map(\.id))
            var incoming = reset ? result.rows : result.rows.filter { seen.insert($0.id).inserted }
            if !readSet.isEmpty {
                for index in incoming.indices where readSet.contains(incoming[index].id) {
                    incoming[index].isRead = true
                }
            }
            if reset { rows = incoming } else { rows.append(contentsOf: incoming) }
            hasMore = result.hasNext
            page += 1
            error = nil
        } catch is CancellationError {
            return
        } catch {
            guard requestRevision == listRevision, requestAccount == services.accounts.savedUsername(.oa) else { return }
            if reset, error is GxuError { rows = [] }
            self.error = error.gxuError
        }
    }
}

@MainActor @Observable
final class OAFileDetailModel {
    private(set) var detail: OAFileDetail?
    private(set) var viewerToken: String?
    private(set) var readReceipt: OAFileReadReceipt?
    var isReadRecorded: Bool { readReceipt != nil }
    private(set) var readError: String?
    private(set) var isRecordingRead = false
    private(set) var isLoading = true
    private(set) var error: GxuError?
    private(set) var isPreparingPreview = false
    var previewURL: URL?
    private(set) var previewError: String?

    static func demo(row: OAFileRow, services: AppServices) -> OAFileDetailModel {
        let model = OAFileDetailModel(row: row, services: services)
        model.detail = OAFileDetail(
            id: row.id, title: row.title, fileNum: row.fileNum, typeName: row.typeName, department: row.department, date: row.date,
            html: "<p>各学院（部）：</p><p>为做好本学期期末考试工作，现将有关事项通知如下……</p><table border=\"1\" cellpadding=\"6\"><tr><td>考试时间</td><td>2027 年 1 月 11 日—1 月 22 日</td></tr></table>",
            pdfURL: URL(string: "https://oa.gxu.edu.cn/f/1.pdf"), docxURL: nil
        )
        model.isLoading = false
        return model
    }

    let row: OAFileRow
    private let account: String?
    private let onRead: (OAFileReadReceipt) -> Void
    private let services: AppServices

    init(row: OAFileRow, services: AppServices, onRead: @escaping (OAFileReadReceipt) -> Void = { _ in }) {
        self.row = row
        self.onRead = onRead
        self.account = services.accounts.savedUsername(.oa)
        self.services = services
    }

    private var isSameAccount: Bool { account != nil && account == services.accounts.savedUsername(.oa) }

    func load() async {
        guard isSameAccount, let oa = services.accounts.oa else {
            error = .notLoggedIn(.oa)
            isLoading = false
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let detail = try await OAFilesAPI(session: oa).detail(id: row.id)
            let token = try await oa.documentViewerToken()
            guard isSameAccount else { return }
            self.detail = detail
            viewerToken = token
            error = nil
            await Task { await self.recordRead() }.value
        } catch is CancellationError {
            return
        } catch {
            self.error = error.gxuError
        }
    }

    func recordRead() async {
        guard let account, isSameAccount else {
            readError = "账号已切换，请返回列表重新打开文件。"
            return
        }
        guard detail != nil, !isReadRecorded, !isRecordingRead, let oa = services.accounts.oa else { return }
        isRecordingRead = true
        readError = nil
        defer { isRecordingRead = false }
        do {
            try await OAFilesAPI(session: oa).recordRead(id: row.id)
            guard isSameAccount else { return }
            let receipt = OAFileReadReceipt(account: account, fileID: row.id)
            readReceipt = receipt
            onRead(receipt)
        } catch is CancellationError {
            return
        } catch {
            readError = "已读状态同步失败，请重试。"
        }
    }

    func preview(_ url: URL, preferredExtension: String?) async {
        guard let oa = services.accounts.oa, !isPreparingPreview else { return }
        isPreparingPreview = true
        previewError = nil
        defer { isPreparingPreview = false }
        do {
            previewURL = try await OAFilesAPI(session: oa).localFile(for: url, preferredExtension: preferredExtension)
        } catch is CancellationError {
            return
        } catch {
            previewError = error.gxuUserMessage
        }
    }
}
