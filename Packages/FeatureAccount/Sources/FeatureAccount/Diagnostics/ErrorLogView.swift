import GxuDesign
import GxuFoundation
import SwiftUI

public struct ErrorLogView: View {
    private let log: ErrorLog
    @State private var text = ""
    @State private var chunks: [String] = []
    @State private var confirmsClear = false

    public init() { log = .shared }
    init(log: ErrorLog) { self.log = log }

    public var body: some View {
        ScrollView {
            if text.isEmpty {
                GxuEmptyView("没有错误记录", systemImage: "checkmark.shield", message: "出现网络或登录错误时，会在这里留下一条脱敏的记录，方便反馈问题。")
                    .padding(.top, 80)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(chunks.enumerated()), id: \.offset) { _, chunk in
                        Text(chunk)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
        }
        .navigationTitle("诊断日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !text.isEmpty {
                Menu {
                    ShareLink(item: text) { Label("分享日志", systemImage: "square.and.arrow.up") }
                    Button("清除日志", systemImage: "trash", role: .destructive) { confirmsClear = true }
                } label: {
                    Label("更多", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog("清除全部日志？", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                text = ""
                chunks = []
                Task.detached(priority: .userInitiated) { [log] in
                    log.clear()
                }
            }
        }
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        let log = self.log
        let loaded = await Task.detached(priority: .userInitiated) {
            let content = log.contents()
            return (content, Self.splitChunks(content))
        }.value
        guard !Task.isCancelled else { return }
        text = loaded.0
        chunks = loaded.1
    }

    private nonisolated static func splitChunks(_ content: String, linesPerChunk: Int = 50) -> [String] {
        guard !content.isEmpty else { return [] }
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false)
        var result: [String] = []
        result.reserveCapacity((lines.count + linesPerChunk - 1) / linesPerChunk)
        var index = 0
        while index < lines.count {
            let end = min(index + linesPerChunk, lines.count)
            result.append(lines[index..<end].joined(separator: "\n"))
            index = end
        }
        return result
    }
}
