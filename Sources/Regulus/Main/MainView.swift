import RegulusCore
import SwiftUI

/// 主窗口：左侧照片库 / 文件夹，右侧缩略图网格或单张预览 / Main window: library and folders on the left, the grid or a preview on the right.
struct MainView: View {
    @Bindable var library: LibraryModel
    let importModel: ImportModel
    @Bindable var updates: UpdateModel
    @AppStorage("thumbnailSize") private var thumbnailSize = 220.0
    /// 预览时右侧信息栏是否展开 / Whether the info panel right of the preview is open.
    @AppStorage("showsPreviewInfo") private var showsInfo = false
    @AppStorage(SettingsView.tabKey) private var settingsTab = SettingsView.Tab.general.rawValue
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            Sidebar(library: library)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 360)
        } detail: {
            detail
                .navigationTitle(library.previewPhoto?.name ?? library.title)
                .navigationSubtitle("\(library.visiblePhotos.count) 张照片")
                // 正在筛选时网格上方显示条件 / the conditions in effect, above the grid
                .safeAreaInset(edge: .top, spacing: 0) {
                    if library.isSearching, importModel.destination != nil { SearchFilterBar(library: library) }
                }
                .toolbar {
                    ToolbarItem(placement: .navigation) { navigationItem }
                        .hidingSharedBackground()
                    // 正中：分析时是进度条；不在预览时是「照片 / 观鸟」切换（预览时正中放的是预览控制）
                    // Centre: the progress bar while analysing; otherwise the Photos / Birding switch, except in the
                    // preview, whose controls sit there
                    if let progress = library.analysis {
                        ToolbarItem(placement: .principal) {
                            AnalysisProgressBar(progress: progress) { library.cancelAnalysis() }
                        }
                    } else if library.previewPhoto == nil {
                        ToolbarItem(placement: .principal) { ModePicker(library: library) }
                    }
                    // 右侧按钮放进一个项里，不要 macOS 26 的玻璃胶囊外框，各视图都一样
                    // The trailing buttons share one item without the macOS 26 glass capsule, in every view
                    ToolbarItem(placement: .primaryAction) { trailingButtons }
                        .hidingSharedBackground()
                }
        }
        // 信息栏挂在整个分栏视图上：挂在 detail 上时，工具栏项要么在信息栏那一列重复一份，要么被挤到中间
        // The inspector hangs off the whole split view: on the detail column the toolbar items were either repeated in
        // its column or pushed to the centre
        .inspector(isPresented: Binding(get: { showsInfo && inspectedPreviewPhoto != nil },
                                        set: { showsInfo = $0 })) {
            if let photo = inspectedPreviewPhoto {
                InfoInspector(library: library, photo: photo)
                    .inspectorColumnWidth(min: 220, ideal: 260, max: 360)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .alert("提示", isPresented: Binding(get: { library.alertMessage != nil },
                                           set: { if !$0 { library.alertMessage = nil } })) {
            Button("好") { library.alertMessage = nil }
        } message: {
            Text(library.alertMessage ?? "")
        }
        .alert("观鸟功能需要下载模型", isPresented: $library.isModelPromptPresented) {
            Button("打开设置") {
                settingsTab = SettingsView.Tab.models.rawValue
                openSettings()
            }
            .keyboardShortcut(.defaultAction)
            Button("以后再说", role: .cancel) {}
        } message: {
            Text("AI 评分和识别鸟种要用到模型，可以在「设置 › 模型」中下载。")
        }
        .sheet(isPresented: $library.isImportPresented) {
            ImportView(model: importModel) { library.isImportPresented = false }
        }
        .sheet(isPresented: Binding(get: { library.speciesCorrectionTargets != nil },
                                    set: { if !$0 { library.speciesCorrectionTargets = nil } })) {
            if let targets = library.speciesCorrectionTargets {
                SpeciesCorrectionSheet(library: library, targets: targets)
            }
        }
        // 导入面板开着时先不弹，关掉后再显示 / held back while the import sheet is open, shown once it closes
        .sheet(isPresented: Binding(get: { updates.isPresented && !library.isImportPresented },
                                    set: { if !$0 { updates.close() } }),
               onDismiss: { updates.didDismiss() }) {
            UpdateView(model: updates, canInstall: !library.isAnalyzing && !importModel.isTransferring)
        }
        .task { await updates.checkAutomatically() }
        .onChange(of: importModel.destination, initial: true) {
            library.load(root: importModel.destination)
        }
        .onChange(of: importModel.phase) { _, phase in
            guard phase == .finished else { return }
            library.load(root: importModel.destination)
            library.showImported(importModel.importedURLs)
        }
    }

    /// 工具栏分享只处理当前选择；预览时进入预览会自动选中该照片。
    /// The toolbar shares the current selection; opening a preview selects that photo.
    private var selectedPhotoURLs: [URL] {
        library.visiblePhotos.map(\.url).filter(library.selection.contains)
    }

    /// 信息栏只跟着照片预览出现，视频预览和网格里没有 / The info panel only accompanies a photo preview.
    private var inspectedPreviewPhoto: LibraryPhoto? {
        guard importModel.destination != nil, let photo = library.previewPhoto, !photo.isVideo else { return nil }
        return photo
    }

    @ViewBuilder
    private var detail: some View {
        if importModel.destination == nil {
            ContentUnavailableView {
                Label("尚未设置照片库", systemImage: "photo.stack")
            } description: {
                Text("导入照片时选择的文件夹就是照片库。")
            } actions: {
                Button("导入照片…") { library.isImportPresented = true }
            }
        } else if let error = library.loadError {
            ContentUnavailableView("无法读取照片库", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if library.snapshot == nil && library.isLoading {
            ProgressView("正在读取照片库…")
        } else if let photo = library.previewPhoto {
            // 视频铺满主窗口，不显示胶片栏 / videos fill the main window, without the filmstrip
            if photo.isVideo {
                VideoPreview(library: library, photo: photo)
            } else {
                VStack(spacing: 0) {
                    PhotoPreview(library: library, photo: photo)
                    Divider()
                    Filmstrip(library: library, current: photo.url)
                }
            }
        } else if library.visiblePhotos.isEmpty && library.isSearching {
            ContentUnavailableView {
                Label("没有符合条件的照片", systemImage: "magnifyingglass")
            } description: {
                Text("在「\(library.title)」里没有找到。")
            } actions: {
                Button("清除搜索") { library.clearSearch() }
            }
        } else if library.visiblePhotos.isEmpty {
            ContentUnavailableView("没有照片", systemImage: "photo",
                                   description: Text("可以通过「文件 › 导入…」（⇧⌘I）导入照片。"))
        } else {
            PhotoGrid(library: library, side: thumbnailSize)
        }
    }

    private var trailingButtons: some View {
        HStack(spacing: 14) {
            if library.birdingEnabled {
                AnalysisButton(library: library, tasks: .rate, systemImage: "star")
                AnalysisButton(library: library, tasks: .identify, systemImage: "bird")
                AnalysisButton(library: library, tasks: .all, systemImage: "sparkles")
            }
            PhotoShareLink(urls: selectedPhotoURLs)
            SearchButton(library: library)
            if inspectedPreviewPhoto != nil {
                Button { showsInfo.toggle() } label: { Label("信息", systemImage: "sidebar.right") }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help(showsInfo ? "隐藏信息（⌥⌘I）" : "显示直方图和拍摄信息（⌥⌘I）")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(.trailing, 8)
    }

    /// 预览时是返回按钮（Esc 也可以），否则是缩略图大小滑块 / The Back button (or Esc) while previewing, else the size slider.
    @ViewBuilder
    private var navigationItem: some View {
        if library.previewPhoto != nil {
            Button { library.closePreview() } label: {
                Label("返回", systemImage: "chevron.backward")
                    .labelStyle(.titleAndIcon)
            }
            .keyboardShortcut(.cancelAction)
            .help("返回网格（Esc）")
        } else {
            sizeSlider
        }
    }

    private var sizeSlider: some View {
        Slider(value: $thumbnailSize, in: 120...480) {
            Text("缩略图大小")
        } minimumValueLabel: {
            Image(systemName: "minus").font(.caption).foregroundStyle(.secondary)
        } maximumValueLabel: {
            Image(systemName: "plus").font(.caption).foregroundStyle(.secondary)
        }
        .labelsHidden()
        .frame(width: 150)
        // 左侧多留一些，「−」不贴着侧边栏 / more room on the left so − doesn't hug the sidebar
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .help("缩略图大小")
    }
}

private extension ToolbarContent {
    /// macOS 26 会给工具栏项加一个圆角玻璃背景，这里不要 / macOS 26 wraps toolbar items in a glass capsule; hide it
    @ToolbarContentBuilder
    func hidingSharedBackground() -> some ToolbarContent {
        if #available(macOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}
