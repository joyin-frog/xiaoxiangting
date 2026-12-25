import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import XiaoXiangTingCore

// MARK: - DataTransferView (iHour Screenshot OCR + Manual Stage Baseline + CSV/JSONL Export & Restore)

public struct DataTransferView: View {
    public let vm: AppViewModel

    @Environment(\.dismiss) private var dismiss

    // Photo Picker & OCR State
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var isRecognizingOCR: Bool = false
    @State private var ocrProgressText: String = ""

    // Sheets & Importers
    @State private var pendingImportReview: PendingBaselineImport? = nil
    @State private var showManualBaselineSheet: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var exportShareItem: ExportFileItem? = nil

    // Batch Management
    @State private var expandedBatchId: String? = nil
    @State private var editingBaselineLog: BaselineLogRecord? = nil
    @State private var pendingUndoBatch: BaselineBatchSummary? = nil

    public init(vm: AppViewModel) {
        self.vm = vm
    }

    private var palette: SkyPalette { vm.palette }

    public var body: some View {
        GeometryReader { outerGeo in
            let topInset = outerGeo.safeAreaInsets.top
            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                FixedSkyGradientBackdrop(mood: vm.currentMood, height: topInset + 220)
                ScrollingSkyDecorations(mood: vm.currentMood, height: topInset + 160)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 8)

                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 20) {
                            migrationSection
                            exportAndBackupSection
                            if !vm.baselineBatches.isEmpty {
                                baselineBatchesSection
                            }
                        }
                        .padding(.horizontal, AppSpacing.pageHorizontal)
                        .padding(.top, 8)
                        .padding(.bottom, AppSpacing.bottomScrollClearance)
                    }
                }
            }
        }
        .navigationBarHidden(true)
        .enableInteractivePopGesture()
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            runIHourOCR(items: newItems)
        }
        .sheet(item: $pendingImportReview) { pending in
            IHourImportReviewSheet(
                vm: vm,
                initialResult: pending.result,
                source: pending.source
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showManualBaselineSheet) {
            ManualBaselineSheet(vm: vm)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingBaselineLog) { log in
            EditBaselineLogSheet(vm: vm, log: log)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $exportShareItem) { item in
            ExportActivitySheet(url: item.url)
                .presentationDetents([.medium, .large])
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.commaSeparatedText, .json, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            handleBackupFileImport(result)
        }
        .alert(
            "撤销这批结转？",
            isPresented: Binding(
                get: { pendingUndoBatch != nil },
                set: { if !$0 { pendingUndoBatch = nil } }
            ),
            presenting: pendingUndoBatch
        ) { batch in
            Button("取消", role: .cancel) { pendingUndoBatch = nil }
            Button("撤销", role: .destructive) {
                Haptics.medium()
                vm.deleteBaselineLogs(batch.eventIds)
                pendingUndoBatch = nil
            }
        } message: { batch in
            Text("\(batch.source.displayName) · \(batch.itemCount) 项 · \(formatHours(batch.totalHours))h")
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        ZStack {
            Text("导入与导出")
                .font(.system(size: 16.5, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            HStack {
                Button {
                    Haptics.light()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 40, height: 40)
                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                }
                .appGlassButtonStyle()
                .accessibilityLabel("返回")

                Spacer()
            }
        }
    }

    // MARK: - Section 1: 历史迁移

    private var migrationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("历史迁移")

            VStack(spacing: 0) {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 8,
                    matching: .images
                ) {
                    HStack(spacing: 12) {
                        rowIcon("text.viewfinder")

                        Text("iHour 截图导入")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)

                        Spacer()

                        if isRecognizingOCR {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                if !ocrProgressText.isEmpty {
                                    Text(ocrProgressText)
                                        .font(.system(size: 12, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .disabled(isRecognizingOCR)

                rowDivider

                Button {
                    Haptics.light()
                    showManualBaselineSheet = true
                } label: {
                    actionRow(icon: "slider.horizontal.3", title: "手动填写阶段时长")
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Section 2: 备份与导出

    private var exportAndBackupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("备份与导出")

            VStack(spacing: 0) {
                Button {
                    Haptics.light()
                    if let url = vm.exportAllDataCSVFile() {
                        exportShareItem = ExportFileItem(url: url)
                    }
                } label: {
                    actionRow(icon: "tablecells", title: "导出表格 (CSV)")
                }
                .buttonStyle(.plain)

                rowDivider

                Button {
                    Haptics.light()
                    if let url = vm.exportEventsJSONLFile() {
                        exportShareItem = ExportFileItem(url: url)
                    }
                } label: {
                    actionRow(icon: "square.and.arrow.up", title: "导出备份 (JSONL)")
                }
                .buttonStyle(.plain)

                rowDivider

                Button {
                    Haptics.light()
                    showFileImporter = true
                } label: {
                    actionRow(icon: "square.and.arrow.down", title: "导入备份 (JSONL / CSV)")
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    // MARK: - Section 3: 已结转记录

    private var baselineBatchesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("已结转记录")
                Spacer()
                Text("\(formatHours(vm.totalBaselineHours))h")
                    .font(.system(size: 12.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 4)
            }

            VStack(spacing: 0) {
                ForEach(Array(vm.baselineBatches.enumerated()), id: \.element.id) { idx, batch in
                    if idx > 0 {
                        rowDivider
                    }
                    batchCardRow(batch)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    private func batchCardRow(_ batch: BaselineBatchSummary) -> some View {
        let isExpanded = expandedBatchId == batch.batchId
        let items = vm.baselineLogs(forBatch: batch.batchId)

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    Haptics.selection()
                    withAnimation(AppSpring.soft) {
                        expandedBatchId = isExpanded ? nil : batch.batchId
                    }
                } label: {
                    HStack(spacing: 10) {
                        rowIcon(batch.source == .ihourOCR ? "text.viewfinder" : (batch.source == .csv ? "tablecells" : "clock.arrow.circlepath"))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(batch.source.displayName)
                                .font(AppTypography.bodyCard)
                                .foregroundStyle(palette.textPrimary)
                            Text("\(batch.itemCount) 项 · \(formatHours(batch.totalHours))h")
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                        }

                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.light()
                    pendingUndoBatch = batch
                } label: {
                    Text("撤销")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.destructive)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(palette.destructive.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)

            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(items) { log in
                        Divider()
                            .overlay(palette.borderHairline)
                            .padding(.leading, 52)

                        Button {
                            Haptics.light()
                            editingBaselineLog = log
                        } label: {
                            HStack(spacing: 10) {
                                Text(vm.stage(id: log.stageId)?.name ?? log.stageId)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(palette.accentSoft))

                                Text(log.title)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)

                                Spacer()

                                Text("\(formatHours(log.durationHours))h")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: - Shared Row Components

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, 4)
    }

    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 16.5, weight: .medium))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 24)
    }

    private func actionRow(icon: String, title: String, trailing: String? = nil) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            Text(title)
                .font(AppTypography.bodyCard)
                .foregroundStyle(palette.textPrimary)
            Spacer()
            HStack(spacing: 4) {
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(palette.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private var rowDivider: some View {
        Divider()
            .overlay(palette.borderHairline)
            .padding(.leading, 52)
    }

    // MARK: - Actions

    private func runIHourOCR(items: [PhotosPickerItem]) {
        isRecognizingOCR = true
        ocrProgressText = "0/\(items.count)"

        Task {
            var dataList: [Data] = []
            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    dataList.append(data)
                }
            }
            let roadmap = vm.roadmap
            let defaultStageId = vm.settings.activeStageId
            let result = await IHourVisionRecognizer.recognize(
                imageDataList: dataList,
                roadmap: roadmap,
                defaultStageId: defaultStageId
            ) { current, total in
                Task { @MainActor in
                    ocrProgressText = "\(current)/\(total)"
                }
            }

            await MainActor.run {
                selectedPhotoItems = []
                isRecognizingOCR = false
                ocrProgressText = ""

                if result.allItems.isEmpty {
                    vm.showToast(result.warnings.first ?? "未识别到时长记录")
                } else {
                    pendingImportReview = PendingBaselineImport(result: result, source: .ihourOCR)
                }
            }
        }
    }

    private func handleBackupFileImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else {
            return
        }
        let ext = url.pathExtension.lowercased()
        if ext == "jsonl" || ext == "json" {
            _ = vm.importBackupJSONL(from: url)
            return
        }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            vm.showToast("文件无法读取")
            return
        }

        // Auto-detect JSONL vs CSV
        let firstLine = content.split(whereSeparator: \.isNewline).first?.trimmingCharacters(in: .whitespaces) ?? ""
        if firstLine.hasPrefix("{") {
            _ = vm.importBackupJSONL(from: url)
            return
        }

        let parsed = DataExportService.parseCSVForBaselineImport(
            content,
            roadmap: vm.roadmap,
            defaultStageId: vm.settings.activeStageId
        )
        if parsed.allItems.isEmpty {
            vm.showToast(parsed.warnings.first ?? "未识别到有效记录")
        } else {
            pendingImportReview = PendingBaselineImport(result: parsed, source: .csv)
        }
    }
}

// MARK: - Helper Wrapper Models

private struct PendingBaselineImport: Identifiable {
    let id = UUID()
    let result: IHourParseResult
    let source: BaselineSource
}

private struct ExportFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ExportActivitySheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - IHourImportReviewSheet (Preview, Edit & Confirm Imported Items)

private struct IHourImportReviewSheet: View {
    let vm: AppViewModel
    let source: BaselineSource

    @Environment(\.dismiss) private var dismiss
    @State private var sections: [IHourParsedStageSection]
    @State private var warnings: [String]
    @State private var editingTarget: EditingParsedItemTarget? = nil

    init(vm: AppViewModel, initialResult: IHourParseResult, source: BaselineSource) {
        self.vm = vm
        self.source = source
        self._sections = State(initialValue: initialResult.sections)
        self._warnings = State(initialValue: initialResult.warnings)
    }

    private var palette: SkyPalette { vm.palette }

    private var allItems: [IHourParsedItem] {
        sections.flatMap(\.items)
    }

    private var selectedItems: [IHourParsedItem] {
        allItems.filter(\.isSelected)
    }

    private var selectedTotalHours: Double {
        Double(selectedItems.reduce(0) { $0 + $1.durationMin }) / 60.0
    }

    var body: some View {
        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                sheetTopBar
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        summaryPill

                        ForEach(warnings, id: \.self) { warning in
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color(hex: "#F59E0B"))
                                Text(warning)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(hex: "#F59E0B").opacity(palette.isNight ? 0.18 : 0.12))
                            )
                        }

                        ForEach(Array(sections.enumerated()), id: \.element.id) { secIdx, section in
                            stageSectionCard(sectionIndex: secIdx, section: section)
                        }
                    }
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.top, 4)
                    .padding(.bottom, 32)
                }
            }
        }
        .sheet(item: $editingTarget) { target in
            if target.sectionIndex < sections.count,
               target.itemIndex < sections[target.sectionIndex].items.count {
                EditParsedItemSheet(
                    vm: vm,
                    item: sections[target.sectionIndex].items[target.itemIndex]
                ) { updated in
                    sections[target.sectionIndex].items[target.itemIndex] = updated
                }
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private var sheetTopBar: some View {
        ZStack {
            Text("确认导入")
                .font(.system(size: 16.5, weight: .bold))
                .foregroundStyle(palette.textPrimary)

            HStack {
                Button {
                    Haptics.light()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 40, height: 40)
                        .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                }
                .appGlassButtonStyle()
                .accessibilityLabel("关闭")

                Spacer()

                Button {
                    Haptics.medium()
                    _ = vm.commitBaselineImport(items: selectedItems, source: source)
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(selectedItems.isEmpty ? palette.textMuted : .white)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(selectedItems.isEmpty ? palette.cardNeutral : palette.accent)
                        )
                }
                .disabled(selectedItems.isEmpty)
                .accessibilityLabel("确认导入")
            }
        }
    }

    private var summaryPill: some View {
        HStack {
            Text("\(sections.count) 阶段 · \(selectedItems.count) 项")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Text("\(formatHours(selectedTotalHours)) 小时")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                .fill(palette.cardNeutral)
        )
    }

    private func stageSectionCard(sectionIndex: Int, section: IHourParsedStageSection) -> some View {
        let stageName = vm.stage(id: section.stageId)?.name ?? section.rawHeaderTitle
        let stages = vm.orderedStages.filter { !$0.isBrowseOnly }

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu {
                    ForEach(stages) { st in
                        Button(st.name) {
                            sections[sectionIndex].stageId = st.id
                            for i in sections[sectionIndex].items.indices {
                                sections[sectionIndex].items[i].stageId = st.id
                                let m = IHourOCRParser.matchSeriesAndCategory(
                                    title: sections[sectionIndex].items[i].resolvedTitle,
                                    stageId: st.id,
                                    roadmap: vm.roadmap
                                )
                                sections[sectionIndex].items[i].matchedSeriesId = m.seriesId
                                sections[sectionIndex].items[i].categoryKey = m.categoryKey
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(stageName)
                            .font(.system(size: 13.5, weight: .bold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(palette.accentSoft))
                }

                Spacer()

                Text("\(formatHours(section.totalHours))h")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(section.items.enumerated()), id: \.element.id) { itemIdx, item in
                    if itemIdx > 0 {
                        Divider()
                            .overlay(palette.borderHairline)
                            .padding(.leading, 48)
                    }
                    parsedItemRow(sectionIndex: sectionIndex, itemIndex: itemIdx, item: item)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                    .fill(palette.cardNeutral)
            )
        }
    }

    private func parsedItemRow(sectionIndex: Int, itemIndex: Int, item: IHourParsedItem) -> some View {
        let matchedSeriesName = item.matchedSeriesId.flatMap { vm.series(id: $0)?.name }

        return HStack(spacing: 10) {
            Button {
                Haptics.selection()
                sections[sectionIndex].items[itemIndex].isSelected.toggle()
            } label: {
                Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20))
                    .foregroundStyle(item.isSelected ? palette.accent : palette.textMuted)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            Button {
                Haptics.light()
                editingTarget = EditingParsedItemTarget(sectionIndex: sectionIndex, itemIndex: itemIndex)
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(item.resolvedTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(item.isSelected ? palette.textPrimary : palette.textMuted)
                                .lineLimit(1)

                            if item.confidenceWarning != nil {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color(hex: "#F59E0B"))
                            }
                        }

                        HStack(spacing: 6) {
                            Text(matchedSeriesName ?? item.categoryKey.displayName)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(matchedSeriesName != nil ? palette.qualifiedText : palette.textSecondary)
                                .lineLimit(1)

                            if let warning = item.confidenceWarning {
                                Text(warning)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color(hex: "#D97706"))
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                    Text("\(formatHours(Double(item.durationMin) / 60.0))h")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(item.isSelected ? palette.textPrimary : palette.textMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

private struct EditingParsedItemTarget: Identifiable {
    let id = UUID()
    let sectionIndex: Int
    let itemIndex: Int
}

// MARK: - EditParsedItemSheet (Quick Tweak Before Confirm)

private struct EditParsedItemSheet: View {
    let vm: AppViewModel
    let onSave: (IHourParsedItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var item: IHourParsedItem
    @State private var hoursText: String

    init(vm: AppViewModel, item: IHourParsedItem, onSave: @escaping (IHourParsedItem) -> Void) {
        self.vm = vm
        self.onSave = onSave
        self._item = State(initialValue: item)
        self._hoursText = State(initialValue: formatHours(Double(item.durationMin) / 60.0))
    }

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        let stages = vm.orderedStages.filter { !$0.isBrowseOnly }
        let stageSeries = vm.roadmap.stage(id: item.stageId)?.series ?? []

        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    Text("编辑条目")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 38, height: 38)
                                .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        }
                        .appGlassButtonStyle()

                        Spacer()

                        Button {
                            let parsed = Double(hoursText.trimmingCharacters(in: .whitespaces)) ?? item.parsedHours
                            let mins = max(1, Int((max(0.1, parsed) * 60.0).rounded()))
                            item.durationMin = mins
                            item.parsedHours = Double(mins) / 60.0
                            item.confidenceWarning = nil
                            item.externalFingerprint = IHourOCRParser.makeFingerprint(
                                stageId: item.stageId,
                                title: item.resolvedTitle,
                                durationMin: mins
                            )
                            onSave(item)
                            dismiss()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(palette.accent))
                        }
                    }
                }
                .padding(.top, 14)

                VStack(spacing: 0) {
                    HStack {
                        Text("名称")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        TextField("名称", text: $item.resolvedTitle)
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)

                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                    HStack {
                        Text("小时")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        TextField("小时", text: $hoursText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)

                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                    HStack {
                        Text("阶段")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        Picker("阶段", selection: $item.stageId) {
                            ForEach(stages) { st in
                                Text(st.name).tag(st.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                    HStack {
                        Text("系列")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        Picker("系列", selection: Binding(
                            get: { item.matchedSeriesId ?? "__custom__" },
                            set: { val in
                                if val == "__custom__" {
                                    item.matchedSeriesId = nil
                                } else {
                                    item.matchedSeriesId = val
                                    if let ser = vm.series(id: val) {
                                        item.categoryKey = ser.categoryKey
                                    }
                                }
                            }
                        )) {
                            Text("自定义").tag("__custom__")
                            ForEach(stageSeries) { ser in
                                Text(ser.name).tag(ser.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                    HStack {
                        Text("分类")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        Picker("分类", selection: $item.categoryKey) {
                            ForEach(CategoryKey.allCases) { cat in
                                Text(cat.displayName).tag(cat)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .fill(palette.cardNeutral)
                )

                Spacer()
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)
        }
    }
}

// MARK: - ManualBaselineSheet (Quick 7-Stage Carry-Over)

private struct ManualBaselineSheet: View {
    let vm: AppViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var stageHourInputs: [String: String] = [:]

    private var palette: SkyPalette { vm.palette }

    private var stages: [RoadmapStage] {
        vm.orderedStages.filter { !$0.isBrowseOnly }
    }

    private var parsedStageMinutes: [String: Int] {
        var out: [String: Int] = [:]
        for stage in stages {
            let text = (stageHourInputs[stage.id] ?? "").trimmingCharacters(in: .whitespaces)
            if let hrs = Double(text), hrs > 0 {
                out[stage.id] = max(1, Int((hrs * 60.0).rounded()))
            }
        }
        return out
    }

    var body: some View {
        let validMap = parsedStageMinutes

        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    Text("手动结转")
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundStyle(palette.textPrimary)

                    HStack {
                        Button {
                            Haptics.light()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 40, height: 40)
                                .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        }
                        .appGlassButtonStyle()

                        Spacer()

                        Button {
                            Haptics.medium()
                            _ = vm.commitManualStageBaselines(validMap)
                            dismiss()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(validMap.isEmpty ? palette.textMuted : .white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(validMap.isEmpty ? palette.cardNeutral : palette.accent))
                        }
                        .disabled(validMap.isEmpty)
                    }
                }
                .padding(.horizontal, AppSpacing.pageHorizontal)
                .padding(.top, 14)
                .padding(.bottom, 12)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(stages.enumerated()), id: \.element.id) { idx, stage in
                            if idx > 0 {
                                Divider()
                                    .overlay(palette.borderHairline)
                                    .padding(.leading, 16)
                            }
                            let goal = vm.targetHours(for: stage.id)
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(stage.themeStyle.dot)
                                    .frame(width: 8, height: 8)

                                Text(stage.name)
                                    .font(AppTypography.bodyCard)
                                    .foregroundStyle(palette.textPrimary)

                                Spacer()

                                Button {
                                    Haptics.selection()
                                    stageHourInputs[stage.id] = "\(goal)"
                                } label: {
                                    Text("\(goal)h")
                                        .font(.system(size: 12, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.accent)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(palette.accentSoft))
                                }
                                .buttonStyle(.plain)

                                TextField("0", text: Binding(
                                    get: { stageHourInputs[stage.id] ?? "" },
                                    set: { stageHourInputs[stage.id] = $0 }
                                ))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                                .frame(width: 62)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(palette.isNight ? Color.white.opacity(0.08) : Color.white)
                                )

                                Text("小时")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                            .fill(palette.cardNeutral)
                    )
                    .padding(.horizontal, AppSpacing.pageHorizontal)
                    .padding(.bottom, 32)
                }
            }
        }
    }
}

// MARK: - EditBaselineLogSheet (Edit or Delete an Existing Baseline Record)

private struct EditBaselineLogSheet: View {
    let vm: AppViewModel
    let log: BaselineLogRecord

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var hoursText: String
    @State private var stageId: String
    @State private var seriesId: String?
    @State private var categoryKey: CategoryKey

    init(vm: AppViewModel, log: BaselineLogRecord) {
        self.vm = vm
        self.log = log
        self._title = State(initialValue: log.title)
        self._hoursText = State(initialValue: formatHours(log.durationHours))
        self._stageId = State(initialValue: log.stageId)
        self._seriesId = State(initialValue: log.seriesId)
        self._categoryKey = State(initialValue: log.categoryKey)
    }

    private var palette: SkyPalette { vm.palette }

    var body: some View {
        let stages = vm.orderedStages.filter { !$0.isBrowseOnly }

        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            VStack(spacing: 16) {
                ZStack {
                    Text("编辑结转")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 38, height: 38)
                                .appLiquidGlass(in: Circle(), interactive: true, isNight: palette.isNight)
                        }
                        .appGlassButtonStyle()

                        Spacer()

                        Button {
                            let hrs = Double(hoursText.trimmingCharacters(in: .whitespaces)) ?? log.durationHours
                            let mins = max(1, Int((max(0.1, hrs) * 60.0).rounded()))
                            vm.updateBaselineLog(
                                eventId: log.eventId,
                                stageId: stageId,
                                seriesId: seriesId,
                                categoryKey: categoryKey,
                                durationMin: mins,
                                title: title
                            )
                            dismiss()
                        } label: {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(palette.accent))
                        }
                    }
                }
                .padding(.top, 14)

                VStack(spacing: 0) {
                    HStack {
                        Text("名称")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        TextField("名称", text: $title)
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)

                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                    HStack {
                        Text("小时")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        TextField("小时", text: $hoursText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)

                    Divider().overlay(palette.borderHairline).padding(.leading, 16)

                    HStack {
                        Text("阶段")
                            .font(AppTypography.bodyCard)
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 56, alignment: .leading)
                        Spacer()
                        Picker("阶段", selection: $stageId) {
                            ForEach(stages) { st in
                                Text(st.name).tag(st.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .background(
                    RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                        .fill(palette.cardNeutral)
                )

                Button(role: .destructive) {
                    Haptics.medium()
                    vm.deleteBaselineLogs([log.eventId])
                    dismiss()
                } label: {
                    Text("删除这条记录")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(palette.destructive)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: AppRadius.card, style: .continuous)
                                .fill(palette.destructive.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.horizontal, AppSpacing.pageHorizontal)
        }
    }
}
