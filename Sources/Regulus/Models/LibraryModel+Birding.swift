import Foundation
import RegulusCore

/// 「照片 / 观鸟」模式切换 / Switching between the Photos and Birding modes.
extension LibraryModel {
    /// 切换观鸟功能；分析进行中不切换。关掉时去掉搜索里的鸟类条件（只留日期）；打开时模型没装齐就提示下载
    /// Turn the birding features on or off; not during an analysis. Turning off drops the bird conditions from the
    /// search (dates stay); turning on with models missing prompts to download them.
    func setBirding(_ enabled: Bool) {
        guard enabled != birdingEnabled, !isAnalyzing else { return }
        birdingEnabled = enabled
        if enabled {
            isModelPromptPresented = !analyzer.missingFiles.isEmpty
        } else {
            let dates = photoFilter.tokens.filter { if case .date = $0 { true } else { false } }
            if dates != photoFilter.tokens { applySearch(dates) }
            if speciesCorrectionTargets != nil { speciesCorrectionTargets = nil }
        }
    }
}
