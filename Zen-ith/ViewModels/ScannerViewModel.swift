import AppKit
import Combine
import Foundation
import SwiftUI

struct CategoryGroup: Identifiable {
    let category: ScanCategoryType
    let items: [ScanItem]
    let totalBytes: Int64
    let selectedBytes: Int64
    let selectedCount: Int

    var id: String { category.id }

    /// 要注意でない項目のうち、すべて選択されているか
    let isCategoryChecked: Bool

    var isPartiallyChecked: Bool {
        selectedCount > 0 && !isCategoryChecked
    }
}

@MainActor
final class ScannerViewModel: ObservableObject {
    @Published private(set) var items: [ScanItem] = [] {
        didSet { refreshResults() }
    }
    @Published private(set) var dockerDiskInfos: [DockerDiskInfo] = [] {
        didSet { refreshResults() }
    }
    @Published private(set) var diskSpace: DiskSpaceMetrics = DirectorySizeCalculator.currentDiskSpaceMetrics()
    @Published var selectedPreset: SmartFilterPreset = .recommended
    @Published var sortOrder: ScanItemSortOrder = .size {
        didSet { refreshResults() }
    }
    @Published var searchQuery: String = "" {
        didSet { refreshResults() }
    }
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var isCleaning: Bool = false
    @Published private(set) var cleanupProgressFraction: Double = 0
    @Published private(set) var cleanupProgressText: String = ""
    @Published private(set) var lastScanDate: Date?
    @Published var bannerMessage: String?
    @Published var expandedCategories: Set<ScanCategoryType> = Set(ScanCategoryType.allCases)

    // スキップ・削除失敗レポート状態
    @Published private(set) var cleanupFailures: [String: CleanupFailureDetail] = [:]
    @Published var showingFailureReport: Bool = false
    @Published private(set) var copiedCommandText: String?

    // AIアドバイザー状態
    @Published var activeAIItemID: String?
    @Published private(set) var itemAnalyses: [String: AIItemAnalysis] = [:]
    @Published private(set) var itemChatHistories: [String: [AIChatMessage]] = [:]
    @Published var aiQuestionDraft: String = ""
    @Published private(set) var isAskingAI: Bool = false

    let settings: AppSettings
    private(set) var scanID = UUID().uuidString
    enum ScanRequest {
        case manual, scheduled

        struct Queue {
            private var pending: ScanRequest?

            mutating func enqueue(_ request: ScanRequest) {
                if pending != .manual { pending = request }
            }

            mutating func take() -> ScanRequest? {
                defer { pending = nil }
                return pending
            }
        }
    }

    private var pendingScans = ScanRequest.Queue()
    private var scanTask: Task<Void, Never>?
    private var periodicScanTask: Task<Void, Never>?
    private var lastAlertNotifiedDate: Date?

    init(settings: AppSettings, initialItems: [ScanItem]? = nil) {
        self.settings = settings
        self.diskSpace = DirectorySizeCalculator.currentDiskSpaceMetrics()
        if let initialItems {
            self.items = initialItems
        } else {
            startScan()
            reschedulePeriodicScan()
        }
    }

    // 表示中の再レイアウトではスキャン結果を走査しない。
    private(set) var totalReclaimableBytes: Int64 = 0
    private(set) var selectedBytes: Int64 = 0
    private(set) var selectedCount = 0
    private(set) var filteredItems: [ScanItem] = []
    private(set) var filteredTotalBytes: Int64 = 0
    private(set) var filteredSelectedBytes: Int64 = 0
    private(set) var filteredSelectedCount = 0
    private(set) var isAllChecked = false
    private(set) var canToggleAllSelection = false
    private(set) var categoryGroups: [CategoryGroup] = []

    var isSearchActive: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 表示中の全タイプ項目のうち、一部のみが選択されているか
    var isAllPartiallyChecked: Bool {
        filteredSelectedCount > 0 && !isAllChecked
    }

    var allSelectionCheckboxIconName: String {
        if filteredItems.isEmpty || !canToggleAllSelection {
            return "square.dotted"
        } else if isAllChecked {
            return "checkmark.square.fill"
        } else if isAllPartiallyChecked {
            return "minus.square.fill"
        } else {
            return "square"
        }
    }

    var isOverAlertThreshold: Bool {
        guard settings.alertThresholdGB > 0 else { return false }
        let thresholdBytes = Int64(settings.alertThresholdGB) * 1_000_000_000
        return totalReclaimableBytes >= thresholdBytes
    }

    /// 検索結果をカテゴリの合計サイズ順にまとめ、各カテゴリ内に指定の並び順を適用する。
    private func refreshResults() {
        let selected = items.filter(\.isSelected)
        selectedBytes = selected.reduce(0) { $0 + $1.sizeBytes }
        selectedCount = selected.count
        totalReclaimableBytes = items.reduce(0) { $0 + $1.sizeBytes }

        filteredItems = isSearchActive ? items.filter { $0.matchesSearchQuery(searchQuery) } : items
        let visibleSelected = filteredItems.filter(\.isSelected)
        filteredSelectedCount = visibleSelected.count
        filteredSelectedBytes = visibleSelected.reduce(0) { $0 + $1.sizeBytes }
        filteredTotalBytes = filteredItems.reduce(0) { $0 + $1.sizeBytes }
        let selectable = filteredItems.filter { !$0.isCaution }
        isAllChecked = selectable.isEmpty ? !visibleSelected.isEmpty : selectable.allSatisfy(\.isSelected)
        canToggleAllSelection = !selectable.isEmpty || !visibleSelected.isEmpty

        let grouped = Dictionary(grouping: filteredItems, by: \.category)
        var result: [CategoryGroup] = []
        let showDockerDisk = !isSearchActive || "docker".localizedStandardContains(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))

        for category in ScanCategoryType.allCases {
            let categoryItems = grouped[category] ?? []
            if categoryItems.isEmpty && !(category == .docker && !dockerDiskInfos.isEmpty && showDockerDisk) {
                continue
            }
            let sortedItems = categoryItems.sorted(by: sortOrder.precedes)
            let total = sortedItems.reduce(0) { $0 + $1.sizeBytes }
            let selected = sortedItems.filter(\.isSelected)
            let selBytes = selected.reduce(0) { $0 + $1.sizeBytes }

            let selectableItems = sortedItems.filter { !$0.isCaution }
            let checked = selectableItems.isEmpty
                ? !sortedItems.isEmpty && selected.count == sortedItems.count
                : selectableItems.allSatisfy(\.isSelected)
            result.append(
                CategoryGroup(
                    category: category,
                    items: sortedItems,
                    totalBytes: total,
                    selectedBytes: selBytes,
                    selectedCount: selected.count,
                    isCategoryChecked: checked
                )
            )
        }

        categoryGroups = result.sorted { $0.totalBytes > $1.totalBytes }
    }

    // MARK: - AIアドバイザー操作

    func toggleAIAdvisor(for item: ScanItem) {
        if activeAIItemID == item.id {
            activeAIItemID = nil
        } else {
            activeAIItemID = item.id
            aiQuestionDraft = ""
            if itemAnalyses[item.id] == nil {
                itemAnalyses[item.id] = AIAdvisorService.generateInstantAnalysis(for: item)
            }
        }
    }

    func askAIQuestion(for item: ScanItem, presetQuestion: String? = nil) {
        let questionText = (presetQuestion ?? aiQuestionDraft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !questionText.isEmpty, !isAskingAI else { return }

        if presetQuestion == nil {
            aiQuestionDraft = ""
        }

        let userMsg = AIChatMessage(isUser: true, text: questionText)
        itemChatHistories[item.id, default: []].append(userMsg)
        isAskingAI = true

        let provider = settings.aiProvider
        let localCLI = settings.localCLITool
        let ollamaModel = settings.ollamaModel
        let geminiKey = settings.geminiAPIKey
        let openAIKey = settings.openAIAPIKey

        Task {
            let responseMsg = await AIAdvisorService.askAdvisor(
                item: item,
                question: questionText,
                provider: provider,
                localCLI: localCLI,
                ollamaModel: ollamaModel,
                geminiAPIKey: geminiKey,
                openAIAPIKey: openAIKey
            )
            self.itemChatHistories[item.id, default: []].append(responseMsg)
            self.isAskingAI = false
        }
    }

    // MARK: - スキャン・クリーンアップ操作

    /// 定期スキャンタイマーを再構成する
    func reschedulePeriodicScan() {
        periodicScanTask?.cancel()
        guard let intervalSeconds = settings.scanScheduleInterval.timeIntervalSeconds else {
            periodicScanTask = nil
            return
        }

        periodicScanTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(intervalSeconds))
                if Task.isCancelled { break }
                guard let self else { break }
                if !self.isScanning && !self.isCleaning {
                    self.startScan(isBackgroundScheduled: true)
                }
            }
        }
    }

    func startScan(isBackgroundScheduled: Bool = false) {
        if isCleaning {
            // 複数の要求は最新設定で一度だけ処理し、手動・設定変更を優先する。
            pendingScans.enqueue(isBackgroundScheduled ? .scheduled : .manual)
            return
        }
        scanTask?.cancel()
        isScanning = true
        if !isBackgroundScheduled {
            bannerMessage = nil
            cleanupFailures.removeAll()
            showingFailureReport = false
        }

        let downloadDirs = settings.targetDownloadDirectories
        let workspaceDirs = settings.workspaceDirectories
        let workspaceOpts = settings.workspaceScanOptions
        let shouldScanDocker = settings.enableDockerScan
        let activePreset = selectedPreset

        scanTask = Task {
            async let globalItemsTask = GlobalCacheScanner.scanAll()
            async let downloadItemsTask = DownloadsSmartScanner.scanDirectories(downloadDirs)
            async let workspaceItemsTask = WorkspaceDeepScanner.scanWorkspaces(
                rootDirectories: workspaceDirs,
                options: workspaceOpts
            )
            async let dockerResultTask: DockerScanResult = shouldScanDocker
                ? await DockerScanner.scanDockerEnvironment()
                : DockerScanResult(items: [], diskInfos: [], isDaemonRunning: false)

            let (fetchedGlobal, fetchedDownloads, fetchedWorkspace, dockerResult) = await (
                globalItemsTask,
                downloadItemsTask,
                workspaceItemsTask,
                dockerResultTask
            )
            if Task.isCancelled { return }

            let now = Date()
            var combined = fetchedDownloads + fetchedWorkspace + dockerResult.items + fetchedGlobal
            combined.sort { $0.sizeBytes > $1.sizeBytes }

            for index in combined.indices {
                combined[index].isSelected = combined[index].matchesFilter(activePreset, now: now)
            }

            self.scanID = UUID().uuidString
            self.items = combined
            self.dockerDiskInfos = dockerResult.diskInfos
            self.diskSpace = DirectorySizeCalculator.currentDiskSpaceMetrics()
            self.lastScanDate = now
            self.isScanning = false

            self.evaluateCapacityAlertNotification(now: now)
        }
    }

    private func evaluateCapacityAlertNotification(now: Date) {
        let total = totalReclaimableBytes
        let thresholdGB = settings.alertThresholdGB

        if !isOverAlertThreshold {
            lastAlertNotifiedDate = nil
            return
        }

        if NotificationAndLaunchService.shouldSendCapacityAlert(
            totalBytes: total,
            thresholdGB: thresholdGB,
            lastNotifiedDate: lastAlertNotifiedDate,
            now: now
        ) {
            lastAlertNotifiedDate = now
            let topCategory = categoryGroups.first?.category.title
            NotificationAndLaunchService.sendCapacityAlertNotification(
                totalBytes: total,
                thresholdGB: thresholdGB,
                topCategoryTitle: topCategory
            )
        }
    }

    func applySmartFilter(_ preset: SmartFilterPreset) {
        selectedPreset = preset
        let now = Date()
        var updated = items
        for index in updated.indices {
            updated[index].isSelected = updated[index].matchesFilter(preset, now: now)
        }
        items = updated
    }

    func toggleItemSelection(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isSelected.toggle()
    }

    func toggleCategorySelection(_ category: ScanCategoryType) {
        guard let group = categoryGroups.first(where: { $0.category == category }) else {
            return
        }
        let targetState = !group.isCategoryChecked
        let visibleIDs = Set(group.items.map(\.id))

        setSelection(targetState, for: visibleIDs)
    }

    /// 表示中のすべてのタイプの項目を一括ON / OFFする（ON時は要注意項目を除外、OFF時は全項目を解除）
    func toggleAllSelection() {
        let currentItems = filteredItems
        guard !currentItems.isEmpty else { return }
        let targetState = !isAllChecked
        let visibleIDs = Set(currentItems.map(\.id))

        setSelection(targetState, for: visibleIDs)
    }

    private func setSelection(_ selected: Bool, for ids: Set<String>) {
        var updated = items
        for index in updated.indices where ids.contains(updated[index].id) {
            if selected && updated[index].isCaution { continue }
            updated[index].isSelected = selected
        }
        items = updated
    }

    func revealInFinder(_ item: ScanItem) {
        guard item.isFileSystemItem else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func revealURLInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func cleanSingleItem(_ item: ScanItem) {
        guard !isCleaning else { return }
        performItemsCleanup(targets: [item], singleItemName: item.name)
    }

    func cleanSelectedItems() {
        let targets = items.filter(\.isSelected)
        guard !targets.isEmpty, !isCleaning else { return }
        performItemsCleanup(targets: targets, singleItemName: nil)
    }

    var failureList: [CleanupFailureDetail] {
        cleanupFailures.values.sorted { $0.itemName.localizedStandardCompare($1.itemName) == .orderedAscending }
    }

    var canRetryAnyFailureWithAdmin: Bool {
        cleanupFailures.values.contains(where: \.canRetryWithAdmin)
    }

    func dismissFailure(id: String) {
        cleanupFailures.removeValue(forKey: id)
        if cleanupFailures.isEmpty {
            showingFailureReport = false
        }
    }

    func clearAllFailures() {
        cleanupFailures.removeAll()
        showingFailureReport = false
    }

    func copyTerminalCommand(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copiedCommandText = command
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.copiedCommandText == command {
                self?.copiedCommandText = nil
            }
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func retryFailureWithAdmin(_ detail: CleanupFailureDetail) {
        guard !isCleaning else { return }
        performAdminRetry(for: [detail])
    }

    func retryAllFailuresWithAdmin() {
        let targets = failureList.filter(\.canRetryWithAdmin)
        guard !targets.isEmpty, !isCleaning else { return }
        performAdminRetry(for: targets)
    }

    private func finishCleanup() {
        isCleaning = false
        if let request = pendingScans.take() {
            startScan(isBackgroundScheduled: request == .scheduled)
        }
    }

    private func removeCleanedItems(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        scanID = UUID().uuidString
        items.removeAll { ids.contains($0.id) }
    }

    private func performAdminRetry(for failures: [CleanupFailureDetail]) {
        isCleaning = true
        cleanupProgressFraction = 0.5
        cleanupProgressText = "管理者権限の確認ダイアログを待機中..."

        let itemsMap = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        Task {
            defer { self.finishCleanup() }
            let summary = await CleanupService.performAdminCleanup(
                failures: failures,
                itemsByID: itemsMap
            )

            if let activeID = self.activeAIItemID, summary.deletedItemIDs.contains(activeID) {
                self.activeAIItemID = nil
            }
            for deletedID in summary.deletedItemIDs {
                self.cleanupFailures.removeValue(forKey: deletedID)
            }
            for failed in summary.failedItems {
                self.cleanupFailures[failed.itemID] = failed
            }
            self.removeCleanedItems(summary.deletedItemIDs)
            self.diskSpace = DirectorySizeCalculator.currentDiskSpaceMetrics()
            self.cleanupProgressFraction = 0
            self.cleanupProgressText = ""

            if self.cleanupFailures.isEmpty {
                self.showingFailureReport = false
            }

            if !summary.deletedItemIDs.isEmpty {
                let freedStr = ByteFormatter.string(fromBytes: summary.freedBytes)
                if self.cleanupFailures.isEmpty {
                    self.bannerMessage = "✅ 管理者権限で \(freedStr)（\(summary.deletedItemIDs.count)項目）をクリーンアップしました"
                } else {
                    self.bannerMessage = "⚠️ 管理者権限で \(freedStr) 完了（残り\(self.cleanupFailures.count)項目がスキップ中）"
                }
            }
        }
    }

    private func performItemsCleanup(targets: [ScanItem], singleItemName: String?) {
        isCleaning = true
        cleanupProgressFraction = 0
        cleanupProgressText = "クリーンアップ準備中..."
        bannerMessage = nil

        for target in targets {
            cleanupFailures.removeValue(forKey: target.id)
        }

        let mode = settings.deletionMode
        let preset = selectedPreset

        Task {
            defer { self.finishCleanup() }
            let summary = await CleanupService.performCleanup(
                items: targets,
                deletionMode: mode,
                activePreset: preset
            ) { [weak self] current, total, itemName in
                await MainActor.run {
                    guard let self else { return }
                    self.cleanupProgressFraction = Double(current) / Double(max(1, total))
                    self.cleanupProgressText = "クリーンアップ中 (\(current)/\(total)): \(itemName)"
                }
            }

            if let activeID = self.activeAIItemID, summary.deletedItemIDs.contains(activeID) {
                self.activeAIItemID = nil
            }
            for deletedID in summary.deletedItemIDs {
                self.cleanupFailures.removeValue(forKey: deletedID)
            }
            for failed in summary.failedItems {
                self.cleanupFailures[failed.itemID] = failed
                self.expandedCategories.insert(failed.category)
            }
            if !summary.failedItems.isEmpty {
                self.showingFailureReport = true
            }

            self.removeCleanedItems(summary.deletedItemIDs)
            self.diskSpace = DirectorySizeCalculator.currentDiskSpaceMetrics()
            self.cleanupProgressFraction = 0
            self.cleanupProgressText = ""

            if !self.isOverAlertThreshold {
                self.lastAlertNotifiedDate = nil
            }

            let freedStr = ByteFormatter.string(fromBytes: summary.freedBytes)
            if summary.failedItems.isEmpty {
                if let singleName = singleItemName {
                    self.bannerMessage = "✅ \(singleName)（\(freedStr)）をクリーンアップしました"
                } else {
                    self.bannerMessage = "✅ \(freedStr)（\(summary.deletedItemIDs.count)項目）をクリーンアップしました"
                }
            } else {
                self.bannerMessage = "⚠️ \(freedStr) 完了（\(summary.failedItems.count)項目がスキップされました — 理由と対処法を表示中）"
            }
        }
    }

    func trashFromMCP(_ targets: [ScanItem]) async -> (moved: [String], failed: [String]) {
        isCleaning = true
        defer { finishCleanup() }
        let result = await Task.detached {
            var moved = [String]()
            var failed = [String]()
            for item in targets {
                guard item.isFileSystemItem, !item.isCaution,
                      let identity = item.fileIdentity, identity == ScanFileIdentity(item.url) else {
                    failed.append(item.id)
                    continue
                }
                do {
                    try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                    moved.append(item.id)
                } catch {
                    failed.append(item.id)
                }
            }
            return (moved, failed)
        }.value
        let removed = Set(result.0)
        removeCleanedItems(removed)
        for id in removed { cleanupFailures.removeValue(forKey: id) }
        if let activeAIItemID, removed.contains(activeAIItemID) { self.activeAIItemID = nil }
        diskSpace = DirectorySizeCalculator.currentDiskSpaceMetrics()
        bannerMessage = "MCPでゴミ箱に移動: \(removed.count)件、失敗: \(result.1.count)件"
        return result
    }
}
