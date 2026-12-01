import RegulusCore
import SwiftUI

/// 工具栏右侧的一个分析按钮：只显示图标，悬停提示要处理的照片；分析进行中变灰。
/// 含识别的任务在有地区名录时先弹出拍摄地点（默认为设置里的），可只为这一次改成别处
/// One analysis button on the toolbar's trailing side: icon only, the tooltip says which photos it will process;
/// greyed out while an analysis runs. Tasks that identify first pop up the shooting region (the default from
/// Settings) when the checklist is installed, so it can be changed for this run only.
struct AnalysisButton: View {
    let library: LibraryModel
    let tasks: AnalysisTasks
    let systemImage: String
    @State private var choosingRegion = false

    var body: some View {
        let count = library.analysisTargets.count
        Button {
            if tasks.contains(.identify), FileManager.default.fileExists(atPath: library.regionsURL.path) {
                choosingRegion = true
            } else {
                library.analyzeTargets(tasks)
            }
        } label: {
            // 无障碍仍读出按钮名称 / VoiceOver still reads the button name
            Label(tasks.title, systemImage: systemImage).labelStyle(.iconOnly)
        }
        .help(library.selection.isEmpty ? String(localized: "\(tasks.title)当前显示的 \(count) 张照片。")
              : String(localized: "\(tasks.title)所选的 \(count) 张照片。"))
        .disabled(library.isAnalyzing || count == 0)
        .popover(isPresented: $choosingRegion, arrowEdge: .bottom) {
            RegionPopover(url: library.regionsURL) { region in
                choosingRegion = false
                library.analyzeTargets(tasks, region: region)
            } onCancel: {
                choosingRegion = false
            }
        }
    }
}

/// 工具栏正中的「照片 / 观鸟」切换：照片模式只导入和浏览，观鸟模式多出 AI 评分、识别鸟种和鸟种信息
/// The Photos / Birding switch in the toolbar centre: Photos only imports and browses; Birding adds AI rating,
/// species ID and species info.
struct ModePicker: View {
    let library: LibraryModel

    var body: some View {
        Picker("模式", selection: Binding(get: { library.birdingEnabled }, set: { library.setBirding($0) })) {
            Text(String(localized: "modePhotos", defaultValue: "照片", comment: "「照片 / 观鸟」切换里的照片模式 / The Photos side of the mode switch")).tag(false)
            Text("观鸟").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("照片：导入、浏览和整理照片。观鸟：再加上 AI 评分、识别鸟种和鸟种信息（⌥⌘B）")
    }
}

/// 系统分享菜单。AirDrop 由 macOS 的分享服务提供，因此会随系统可用状态显示。
/// The system sharing menu. AirDrop is supplied by macOS and appears when it is available.
struct PhotoShareLink: View {
    let urls: [URL]

    var body: some View {
        ShareLink(items: urls) {
            Label("分享", systemImage: "square.and.arrow.up")
        }
        .help(urls.count == 1 ? String(localized: "分享所选照片。")
              : String(localized: "分享所选的 \(urls.count) 张照片。"))
        .disabled(urls.isEmpty)
    }
}

/// 工具栏正中：分析的进度和停止按钮，只在分析时出现 / Toolbar centre: analysis progress and Stop, shown only while running.
struct AnalysisProgressBar: View {
    let progress: LibraryModel.AnalysisProgress
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if progress.loadingModels {
                ProgressView().controlSize(.small)
                Text("正在加载模型…")
            } else {
                Text(progress.tasks.title)
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .frame(width: 160)
                    .accessibilityLabel("\(progress.tasks.title)进度")
                Text("\(progress.done)/\(progress.total)").monospacedDigit().foregroundStyle(.secondary)
            }
            Button(action: onStop) {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("停止（⌘.）")
            .accessibilityLabel("停止")
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .fixedSize()
    }
}
