import Foundation

/// 名录的分类级别 / A taxonomic rank in the checklist.
public enum TaxonRank: Int, Sendable, Hashable, CaseIterable {
    case order, family, genus

    /// 这个级别的中文名，名录里没有时为空 / The Chinese name at this rank; empty when the checklist has none.
    public func name(of info: SpeciesInfo) -> String {
        switch self {
        case .order: info.order
        case .family: info.family
        case .genus: info.genus
        }
    }
}

/// 拍摄日期的一段区间（含两端），可以是某天、某月、某年或任意两天之间
/// A span of shooting dates (both ends included): a day, a month, a year or any two days.
///
/// # Examples
/// ```
/// DateSpan("2026-10-24")?.title              // "2026-10-24"
/// DateSpan("2026.10")?.title                 // "2026-10"
/// DateSpan("20261001 ~ 20261024")?.title     // "2026-10-01 ~ 2026-10-24"
/// ```
public struct DateSpan: Hashable, Sendable {
    /// yyyyMMdd 形式的整数 / Integers of the form yyyyMMdd.
    public let start: Int
    public let end: Int

    private static let calendar = Calendar(identifier: .gregorian)
    private static let rangeSeparators = ["~", "～", "..", "至", "到", "—", "–"]
    /// 日期各段之间允许的字符 / Characters allowed between the parts of a date.
    private static let partSeparators = Set("-/.年月日号 ")

    /// 解析 yyyy、yyyy-MM、yyyy-MM-dd（分隔符可以是 - / . 或年月日，也可以不写，如 20261024），两个日期之间用 ~ 或「至」
    /// 连成区间；年份不在 1990–2100、日期不存在或不是日期时为 nil
    /// Parse yyyy, yyyy-MM or yyyy-MM-dd (separated by - / . or 年月日, or not at all as in 20261024); two dates joined
    /// by ~ or 至 make a range. nil when the year is outside 1990–2100, the date does not exist, or it is not a date.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        if let separator = Self.rangeSeparators.first(where: text.contains) {
            let parts = text.components(separatedBy: separator)
            guard parts.count == 2, let from = Self.point(parts[0]), let to = Self.point(parts[1]) else { return nil }
            self.init(start: min(from.start, to.start), end: max(from.end, to.end))
        } else {
            guard let point = Self.point(text) else { return nil }
            self = point
        }
    }

    /// 两个 yyyyMMdd 之间（含两端，顺序不限），不是有效日期时为 nil / Between two yyyyMMdd days (both included,
    /// in either order); nil when either is not a valid date.
    public init?(start: Int, end: Int) {
        let days = [start, end].map { DateComponents(year: $0 / 10000, month: $0 / 100 % 100, day: $0 % 100) }
        guard days.allSatisfy({ $0.isValidDate(in: Self.calendar) }) else { return nil }
        self.init(validStart: min(start, end), end: max(start, end))
    }

    private init(validStart start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    /// 两天之间（含两端，顺序不限）；缺年月日时为 nil / Between two days (both included, in either order); nil when
    /// a year, month or day is missing.
    ///
    /// # Examples
    /// ```
    /// DateSpan(from: DateComponents(year: 2026, month: 10, day: 24), to: DateComponents(year: 2026, month: 10, day: 1))
    /// // 2026-10-01 ~ 2026-10-24
    /// ```
    public init?(from: DateComponents, to: DateComponents) {
        guard let a = Self.value(from), let b = Self.value(to) else { return nil }
        self.init(start: a, end: b)
    }

    /// yyyyMMdd 形式的整数，缺年月日时为 nil / The day as yyyyMMdd; nil when a year, month or day is missing.
    public static func value(_ day: DateComponents) -> Int? {
        guard let year = day.year, let month = day.month, let date = day.day else { return nil }
        return year * 10000 + month * 100 + date
    }

    public func contains(_ day: DateComponents) -> Bool {
        Self.value(day).map((start...end).contains) ?? false
    }

    /// 显示用：整年 yyyy，整月 yyyy-MM，一天 yyyy-MM-dd，其余为「起 ~ 止」/ For display: yyyy for a whole year,
    /// yyyy-MM for a whole month, yyyy-MM-dd for one day, otherwise "start ~ end".
    public var title: String {
        let (year, month, day) = (start / 10000, start / 100 % 100, start % 100)
        if start == end { return Self.format(start) }
        if month == 1, day == 1, end == year * 10000 + 1231 { return String(year) }
        if day == 1, end == Self.lastDay(year: year, month: month) {
            return String(format: "%04d-%02d", year, month)
        }
        return "\(Self.format(start)) ~ \(Self.format(end))"
    }

    private static func format(_ value: Int) -> String {
        String(format: "%04d-%02d-%02d", value / 10000, value / 100 % 100, value % 100)
    }

    private static func lastDay(year: Int, month: Int) -> Int {
        let first = calendar.date(from: DateComponents(year: year, month: month, day: 1))
        let days = first.flatMap { calendar.range(of: .day, in: .month, for: $0)?.count } ?? 31
        return year * 10000 + month * 100 + days
    }

    /// 单个日期（年、月或日）对应的区间 / The span of a single year, month or day.
    private static func point(_ text: String) -> DateSpan? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.allSatisfy({ ($0.isASCII && $0.isNumber) || partSeparators.contains($0) })
        else { return nil }
        let groups = text.split { !($0.isASCII && $0.isNumber) }.map(String.init)
        var parts = groups.compactMap { Int($0) }
        if groups.count == 1 {
            let digits = groups[0]
            switch digits.count {
            case 4: break
            case 6: parts = [Int(digits.prefix(4))!, Int(digits.suffix(2))!]
            case 8: parts = [Int(digits.prefix(4))!, Int(digits.dropFirst(4).prefix(2))!, Int(digits.suffix(2))!]
            default: return nil
            }
        }
        guard (1...3).contains(parts.count), (1990...2100).contains(parts[0]) else { return nil }
        let year = parts[0]
        guard parts.count > 1 else { return DateSpan(start: year * 10000 + 101, end: year * 10000 + 1231) }
        let month = parts[1]
        guard (1...12).contains(month) else { return nil }
        guard parts.count > 2 else { return DateSpan(start: year * 10000 + month * 100 + 1,
                                                     end: lastDay(year: year, month: month)) }
        let day = parts[2]
        guard DateComponents(calendar: calendar, year: year, month: month, day: day).isValidDate else { return nil }
        let value = year * 10000 + month * 100 + day
        return DateSpan(start: value, end: value)
    }
}

/// ISO 的一档：含下限、不含上限；lower 为 nil 表示不设下限，upper 为 nil 表示不设上限
/// One ISO band: lower included, upper excluded; a nil lower or upper means unbounded on that side.
///
/// # Examples
/// ```
/// ValueRange(lower: 400, upper: 600).contains(600)   // false
/// ValueRange.isoBands.first { $0.contains(800) }?.title   // "800–1600"
/// ```
public struct ValueRange: Hashable, Sendable {
    public let lower: Int?
    public let upper: Int?

    public init(lower: Int?, upper: Int?) {
        self.lower = lower
        self.upper = upper
    }

    public func contains(_ value: Int) -> Bool {
        (lower.map { value >= $0 } ?? true) && (upper.map { value < $0 } ?? true)
    }

    /// ISO 分档，每档翻一倍 / ISO bands, doubling each step.
    public static let isoBands = bands([200, 400, 800, 1600, 3200, 6400, 12800])

    /// 由各档的分界点分出相邻不重叠的档：第一档无下限，最后一档无上限
    /// Adjacent, non-overlapping bands from their boundaries: the first has no lower bound, the last no upper.
    private static func bands(_ edges: [Int]) -> [ValueRange] {
        var result = [ValueRange(lower: nil, upper: edges[0])]
        for (lower, upper) in zip(edges, edges.dropFirst()) { result.append(ValueRange(lower: lower, upper: upper)) }
        result.append(ValueRange(lower: edges[edges.count - 1], upper: nil))
        return result
    }

    /// 显示用，不带单位："< 24"、"400–600"、"≥ 800" / For display, without a unit.
    public var title: String {
        switch (lower, upper) {
        case let (nil, upper?): "< \(upper)"
        case let (lower?, nil): "≥ \(lower)"
        case let (lower?, upper?): "\(lower)–\(upper)"
        case (nil, nil): "*"
        }
    }
}

/// 搜索栏里的一个标签 / One token in the search field.
public enum SearchToken: Hashable, Sendable, Identifiable {
    /// 照片标题里的中文鸟名 / The Chinese species name in the photo title.
    case species(String)
    case taxon(TaxonRank, String)
    case date(DateSpan)
    /// IUCN 等级代码，如 EN / IUCN category code, e.g. EN.
    case iucn(String)
    /// 罕见度档位，如「罕见」/ Rarity tier, e.g. 罕见.
    case rarity(String)
    /// 相机名，见 `ShotInfo.camera` / Camera name, see `ShotInfo.camera`.
    case camera(String)
    /// 实际焦距（毫米，四舍五入到整数）；nil 是读不到焦距的照片 / The actual focal length, rounded to whole millimetres;
    /// nil for photos without one.
    case focalLength(Int?)
    case iso(ValueRange)

    public var id: Self { self }

    /// 是否是指定级别的分类标签 / Whether this is a taxon token of the given rank.
    public func isTaxon(_ rank: TaxonRank) -> Bool {
        if case let .taxon(tokenRank, _) = self { return tokenRank == rank }
        return false
    }

    /// 同一类的标签之间是「或」，不同类之间是「且」；鸟种和目科属算同一类
    /// Tokens of one kind are OR-ed and different kinds AND-ed; species and taxa count as one kind.
    enum Kind: CaseIterable { case bird, date, iucn, rarity, camera, focalLength, iso }

    var kind: Kind {
        switch self {
        case .species, .taxon: .bird
        case .date: .date
        case .iucn: .iucn
        case .rarity: .rarity
        case .camera: .camera
        case .focalLength: .focalLength
        case .iso: .iso
        }
    }

    public func matches(_ photo: PhotoFacts) -> Bool {
        switch self {
        case let .species(name): photo.title == name
        case let .taxon(rank, name): photo.info.map { rank.name(of: $0) == name } ?? false
        case let .date(span): photo.day.map(span.contains) ?? false
        case let .iucn(code): photo.info?.iucn == code
        case let .rarity(tier): photo.info?.rarityTier == tier
        case let .camera(name): photo.shot.camera == name
        case let .focalLength(value): photo.shot.roundedFocalLength == value
        case let .iso(range): photo.shot.iso.map(range.contains) ?? false
        }
    }
}

/// 判断一张照片是否符合搜索条件要用到的信息 / What the search needs to know about one photo.
public struct PhotoFacts: Sendable {
    /// 不带扩展名的文件名 / File name without extension.
    public let name: String
    /// 照片标题 `dc:title` / The photo title `dc:title`.
    public let title: String?
    /// 标题对应的名录信息 / Checklist info for the title.
    public let info: SpeciesInfo?
    /// 拍摄日期（年月日）/ Shooting date (y/m/d).
    public let day: DateComponents?
    /// 相机、焦距、ISO / Camera, focal length and ISO.
    public let shot: ShotInfo

    public init(name: String, title: String?, info: SpeciesInfo?, day: DateComponents?, shot: ShotInfo = ShotInfo()) {
        self.name = name
        self.title = title
        self.info = info
        self.day = day
        self.shot = shot
    }
}

/// 搜索条件：标签加上还没变成标签的文字 / Search criteria: the tokens plus text not yet turned into a token.
///
/// # Examples
/// ```
/// let filter = PhotoFilter(tokens: [.taxon(.family, "鹭科"), .species("池鹭"), .date(DateSpan("2026-10")!)])
/// // (鹭科 或 池鹭) 且 拍摄于 2026 年 10 月 / (鹭科 or 池鹭) and shot in October 2026
/// filter.matches(facts)
/// ```
public struct PhotoFilter: Sendable {
    public let tokens: [SearchToken]
    public let text: String
    /// 按拼音、英文名或学名与文字匹配的鸟名（由 `SpeciesSearch` 查出）/ Species names matching the text by pinyin,
    /// English or scientific name (looked up with `SpeciesSearch`).
    public let textSpecies: Set<String>
    private let textSpan: DateSpan?

    public init(tokens: [SearchToken] = [], text: String = "", textSpecies: Set<String> = []) {
        self.tokens = tokens
        self.text = text.trimmingCharacters(in: .whitespaces)
        self.textSpecies = textSpecies
        textSpan = DateSpan(self.text)
    }

    public var isEmpty: Bool { tokens.isEmpty && text.isEmpty }

    /// 每类标签至少满足一个，文字（若有）匹配文件名、鸟名、分类或拍摄日期之一
    /// At least one token of each kind matches, and the text (if any) matches the file name, species, taxonomy or
    /// shooting date.
    public func matches(_ photo: PhotoFacts) -> Bool {
        for kind in SearchToken.Kind.allCases {
            let group = tokens.filter { $0.kind == kind }
            if !group.isEmpty, !group.contains(where: { $0.matches(photo) }) { return false }
        }
        return text.isEmpty || matchesText(photo)
    }

    private func matchesText(_ photo: PhotoFacts) -> Bool {
        if photo.name.localizedCaseInsensitiveContains(text) { return true }
        if let title = photo.title, textSpecies.contains(title) || title.localizedCaseInsensitiveContains(text) {
            return true
        }
        if let info = photo.info, [info.en, info.sci, info.order, info.family, info.genus]
            .contains(where: { !$0.isEmpty && $0.localizedCaseInsensitiveContains(text) }) {
            return true
        }
        if let camera = photo.shot.camera, camera.localizedCaseInsensitiveContains(text) { return true }
        if let textSpan, let day = photo.day { return textSpan.contains(day) }
        return false
    }
}
