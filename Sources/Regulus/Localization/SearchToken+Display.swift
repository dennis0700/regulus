import Foundation
import RegulusCore

extension SearchToken {
    /// 搜索栏里标签上的文字 / The text on a token in the search field.
    var title: String {
        switch self {
        case let .species(name), let .taxon(_, name): name
        case let .date(span): span.title
        case let .iucn(code): "\(code) \(localizedCoreText(SpeciesInfo.iucnTitle(code)))"
        case let .rarity(tier): localizedCoreText(tier)
        case let .camera(name): name
        case let .focalLength(value): value.map { "\($0) mm" } ?? "None"
        case let .iso(range): "ISO \(range.title)"
        }
    }

    /// 建议列表里说明标签类别的文字 / What kind of token it is, shown in the suggestion list.
    var kindTitle: String {
        switch self {
        case .species: String(localized: "鸟种")
        case .taxon(.order, _): String(localized: "目")
        case .taxon(.family, _): String(localized: "科")
        case .taxon(.genus, _): String(localized: "属")
        case .date: String(localized: "拍摄日期")
        case .iucn: String(localized: "IUCN 等级")
        case .rarity: String(localized: "罕见度")
        case .camera: String(localized: "相机")
        case .focalLength: String(localized: "焦距")
        case .iso: "ISO"
        }
    }

    var systemImage: String {
        switch self {
        case .species: "bird"
        case .taxon: "tree"
        case .date: "calendar"
        case .iucn: "exclamationmark.shield"
        case .rarity: "sparkle"
        case .camera: "camera"
        case .focalLength: "scope"
        case .iso: "camera.aperture"
        }
    }
}
