import GxuAuth
import GxuDesign
import GxuFoundation
import SwiftUI

struct PracticeScreenConfig {
    let title: String
    let demoArg: String
    let needAccountMessage: String
    let loadingMessage: String
    let emptyTitle: String
    let emptySystemImage: String
    let emptyMessage: String
    let siteURL: URL
    let siteLabel: String
}

struct PracticeListView<Item: Identifiable, Content: View>: View {
    @Environment(\.services) private var services
    @State private var loadedUsername: String?
    @State private var items: [Item] = []
    @State private var updating = false
    @State private var error: GxuError?
    @State private var loadedOnce = false

    let config: PracticeScreenConfig
    let cached: @MainActor (AppServices, String) async -> [Item]
    let fetch: @MainActor (AppServices, String) async throws -> [Item]
    @ViewBuilder let sections: ([Item], Date) -> Content

    var body: some View {
        Group {
            if username == nil {
                GxuEmptyView(
                    "需要统一认证账号", systemImage: "person.crop.circle.badge.questionmark",
                    message: LocalizedStringKey(config.needAccountMessage)
                )
            } else if loadedUsername != username || (!loadedOnce && items.isEmpty) {
                GxuLoadingView(LocalizedStringKey(config.loadingMessage))
            } else if items.isEmpty {
                if let error {
                    GxuErrorView(error.userMessage) { Task { await refresh() } }
                } else {
                    GxuEmptyView(LocalizedStringKey(config.emptyTitle), systemImage: config.emptySystemImage, message: LocalizedStringKey(config.emptyMessage))
                }
            } else {
                List {
                    if let error {
                        Section { Label(error.userMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    }
                    sections(items, Calendar.current.startOfDay(for: .now))
                }
                .refreshable { await refresh() }
            }
        }
        .navigationTitle(config.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if updating {
                    ProgressView()
                } else {
                    Link(destination: config.siteURL) { Image(systemName: "safari") }.accessibilityLabel(config.siteLabel)
                }
            }
        }
        .task(id: username) { await load() }
    }

    private var username: String? {
        #if DEBUG
        if CommandLine.arguments.contains(config.demoArg) { return "demo" }
        #endif
        return services.accounts.unifiedUsername
    }

    private func load() async {
        loadedUsername = username
        items = []
        error = nil
        updating = false
        loadedOnce = false
        guard let username else { return }
        let stored = await cached(services, username)
        guard !Task.isCancelled, self.username == username else { return }
        items = stored
        loadedOnce = !stored.isEmpty
        await refresh()
        guard !Task.isCancelled, self.username == username else { return }
        loadedOnce = true
    }

    private func refresh() async {
        guard let username, !updating else { return }
        updating = true
        defer { if self.username == username { updating = false } }
        do {
            let fresh = try await fetch(services, username)
            guard !Task.isCancelled, self.username == username else { return }
            items = fresh
            error = nil
        } catch {
            guard !error.isCancellation, !Task.isCancelled, self.username == username else { return }
            self.error = error.gxuError
        }
    }
}

func practiceDateText(_ date: Date) -> String {
    date.formatted(.dateTime.year().month().day().weekday().locale(Locale(identifier: "zh_CN")))
}

extension View {
    func practiceRowStyle(isPast: Bool) -> some View {
        opacity(isPast ? 0.5 : 1)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isPast ? "已结束" : "")
    }
}
