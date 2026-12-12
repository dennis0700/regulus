import Foundation
import RegulusCore

/// 「照片 / 观鸟」模式切换 / Switching between the Photos and Birding modes.
extension LibraryModel {
    /// 切换观鸟功能；分析进行中不切换。搜索里只留新模式下有的条件（日期两边都有）；打开时模型没装齐就提示下载
    /// Turn the birding features on or off; not during an analysis. The search keeps only the conditions the new
    /// mode offers (dates are in both); turning on with models missing prompts to download them.
    func setBirding(_ enabled: Bool) {
        guard enabled != birdingEnabled, !isAnalyzing else { return }
        birdingEnabled = enabled
        let kept = photoFilter.tokens.filter { $0.searchKind.isOffered(birding: enabled) }
        if kept != photoFilter.tokens { applySearch(kept) }
        if enabled {
            isModelPromptPresented = !analyzer.missingFiles.isEmpty
        } else if speciesCorrectionTargets != nil {
            speciesCorrectionTargets = nil
        }
    }
}
