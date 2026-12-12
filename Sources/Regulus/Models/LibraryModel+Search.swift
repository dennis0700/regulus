import Foundation
import RegulusCore

/// 按标签搜索：鸟名、目科属、拍摄日期、IUCN 等级、罕见度、相机、焦距、ISO。在搜索面板里选好条件，点「搜索」后才筛选
/// Token search: species, order / family / genus, shooting date, IUCN category, rarity, camera, focal length, ISO.
/// Conditions are picked in the search popover and filter only after "Search".
extension LibraryModel {
    /// 搜索面板里的一类条件 / One kind of condition in the search popover.
    typealias SearchMode = PhotoSearchKind

    /// 面板列表里的一项：标签和当前侧边栏视图里符合的照片数 / A row in the popover list: the token and how many
    /// photos in the current sidebar view match it.
    struct SearchOption: Identifiable {
        let token: SearchToken
        let count: Int
        var id: SearchToken { token }
    }

    var isSearching: Bool { !photoFilter.isEmpty }

    /// 按这些标签筛选（面板里点「搜索」）/ Filter by these tokens ("Search" in the popover).
    func applySearch(_ tokens: [SearchToken]) {
        photoFilter = PhotoFilter(tokens: tokens)
    }

    /// 去掉筛选条上的一个标签，立即生效 / Remove one token from the filter bar, effective at once.
    func removeSearchToken(_ token: SearchToken) {
        applySearch(photoFilter.tokens.filter { $0 != token })
    }

    func clearSearch() {
        photoFilter = PhotoFilter()
    }

    func openSearch() {
        isSearchPresented = true
        prepareSpeciesSearch()
    }

    /// 拍摄日期：EXIF 里的，没有时（如视频）用文件修改时间，与导入时按日期分文件夹的规则一致
    /// Shooting date: from EXIF, else (e.g. videos) the file modification time, the same rule import uses for the
    /// date folders.
    func captureDate(for photo: LibraryPhoto) -> DateComponents? {
        if let indexed = searchIndex?.facts[photo.url]?.day { return indexed }
        return captureDates[photo.url]
            ?? photo.modified.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
    }

    func facts(for photo: LibraryPhoto) -> PhotoFacts {
        if let indexed = searchIndex?.facts[photo.url] { return indexed }
        // 与索引一致，不看模式 / as in the index, regardless of the mode
        return PhotoFacts(name: photo.name, title: titles[photo.url],
                          info: titles[photo.url].flatMap { speciesTable?.info(named: $0) },
                          day: captureDate(for: photo), shot: shotInfos[photo.url] ?? ShotInfo())
    }

    /// 当前侧边栏视图里最早和最晚的拍摄日期，日历打开时显示最晚那个月 / The earliest and latest shooting dates in
    /// the current sidebar view; the calendar opens on the latest month.
    var captureDateBounds: (first: DateComponents, last: DateComponents)? {
        let photos = sidebarPhotos
        if let searchIndex { return searchIndex.dateBounds(in: photos) }
        let days = photos.compactMap { photo in captureDate(for: photo).flatMap { day in
            DateSpan.value(day).map { ($0, day) } } }
        guard let first = days.min(by: { $0.0 < $1.0 }), let last = days.max(by: { $0.0 < $1.0 }) else { return nil }
        return (first.1, last.1)
    }

    /// 这一类里当前侧边栏视图出现过的条件（日期除外），query 不为空时只留相符的：鸟种按中文名、拼音、英文名或学名，
    /// 目科属按中文或拼音，相机按名字。鸟种、目科属、相机按照片数从多到少，IUCN 从濒危到无危，罕见度从常见到传奇，
    /// 焦距和 ISO 从小到大（没有焦距的最后）
    /// The conditions of this kind that occur in the current sidebar view (not for dates), narrowed by query when it
    /// is not empty: species by Chinese name, pinyin, English or scientific name, taxa by Chinese or pinyin, cameras by
    /// name. Species, taxa and cameras go by photo count, IUCN from threatened to least concern, rarity from common to
    /// legendary, focal length and ISO from low to high.
    func searchOptions(_ mode: SearchMode, rank: TaxonRank = .family, matching query: String = "") -> [SearchOption] {
        let photos = sidebarPhotos
        let counts: [SearchToken: Int]
        if let searchIndex {
            var dict: [SearchToken: Int] = [:]
            for (token, count) in searchIndex.options(in: photos, kind: mode) where mode != .taxon || token.isTaxon(rank) {
                dict[token] = count
            }
            counts = dict
        } else {
            var dict: [SearchToken: Int] = [:]
            for photo in photos {
                let facts = facts(for: photo)
                let token: SearchToken? = switch mode {
                case .species: facts.title.flatMap { title in facts.info.map { _ in .species(title) } }
                case .taxon: facts.info.map { rank.name(of: $0) }.flatMap { $0.isEmpty ? nil : .taxon(rank, $0) }
                case .iucn: facts.info?.iucn.map { .iucn($0) }
                case .rarity: facts.info?.rarityTier.map { .rarity($0) }
                case .camera, .focalLength, .iso:
                    photo.isVideo ? nil : facts.shot.tokens.first { $0.searchKind == mode }
                case .date: nil
                }
                if let token { dict[token, default: 0] += 1 }
            }
            counts = dict
        }
        let text = query.trimmingCharacters(in: .whitespaces)
        let species = mode == .species && !text.isEmpty ? speciesNames(matching: text) : []
        let options = counts.map { SearchOption(token: $0.key, count: $0.value) }.filter { option in
            guard !text.isEmpty else { return true }
            switch option.token {
            case let .species(name): return species.contains(name) || name.contains(text)
            case let .taxon(_, name): return name.contains(text) || SpeciesSearch.pinyinMatches(text, name: name)
            case let .camera(name): return name.localizedCaseInsensitiveContains(text)
            default: return true
            }
        }
        switch mode {
        case .iucn:
            return options.sorted { Self.position($0.token, in: SpeciesInfo.iucnCodes) < Self.position($1.token, in: SpeciesInfo.iucnCodes) }
        case .rarity:
            return options.sorted { Self.position($0.token, in: SpeciesInfo.rarityTiers) < Self.position($1.token, in: SpeciesInfo.rarityTiers) }
        case .focalLength, .iso:
            // 从小到大，没有焦距的放最后 / smallest first, photos without a focal length last
            return options.sorted { ($0.token.sortValue ?? .max) < ($1.token.sortValue ?? .max) }
        default:
            return options.sorted { a, b in
                a.count != b.count ? a.count > b.count
                    : a.token.title.localizedStandardCompare(b.token.title) == .orderedAscending
            }
        }
    }

    /// 当前侧边栏视图里有照片的日子（yyyyMMdd），日历上标出来 / Days with photos in the current sidebar view
    /// (yyyyMMdd), marked in the calendar.
    var photoDays: Set<Int> {
        let photos = sidebarPhotos
        if let searchIndex { return searchIndex.daySet(in: photos) }
        return Set(photos.compactMap { captureDate(for: $0).flatMap(DateSpan.value) })
    }

    /// 当前侧边栏视图里在这段日期拍的照片数 / Photos in the current sidebar view shot within this span.
    func photoCount(in span: DateSpan) -> Int {
        let photos = sidebarPhotos
        if let searchIndex { return searchIndex.count(in: span, photos: photos) }
        return photos.filter { captureDate(for: $0).map(span.contains) ?? false }.count
    }

    private static func position(_ token: SearchToken, in order: [String]) -> Int {
        let key: String? = switch token {
        case let .iucn(code): code
        case let .rarity(tier): tier
        default: nil
        }
        return key.flatMap(order.firstIndex) ?? order.count
    }

    /// 按拼音、英文名或学名与 text 相符的鸟名；拼音索引还没建好时为空 / Species names matching text by pinyin,
    /// English or scientific name; empty until the pinyin index is built.
    private func speciesNames(matching text: String) -> Set<String> {
        guard let speciesSearch else { return [] }
        return Set(speciesSearch.ids(matching: text, limit: .max).compactMap { speciesTable?[$0]?.zh })
    }

    /// 打开搜索面板时在后台建拼音索引（约 0.2 秒），与更正鸟种共用 / Build the pinyin index in the background
    /// (about 0.2 s) when the search popover opens; shared with species correction.
    private func prepareSpeciesSearch() {
        guard speciesSearch == nil, !isBuildingSpeciesSearch, let table = speciesTable else { return }
        isBuildingSpeciesSearch = true
        Task {
            let search = await Task.detached(priority: .userInitiated) { SpeciesSearch(table: table) }.value
            isBuildingSpeciesSearch = false
            if speciesSearch == nil { speciesSearch = search }
        }
    }

    /// 搜索条件变了后，选择里不再显示的照片去掉；预览中的那张被筛掉就回到网格
    /// After the search changes, drop photos no longer shown from the selection; back to the grid if the previewed
    /// photo is filtered out.
    func dropHiddenSelection() {
        guard !selection.isEmpty || previewURL != nil else { return }
        let visible = Set(visiblePhotos.map(\.url))
        if let url = previewURL, !visible.contains(url) { previewURL = nil }
        selection.formIntersection(visible)
    }
}

private extension SearchToken {
    /// 焦距、ISO 档下限，排序用；没有焦距和最低一档 ISO 为 nil / Focal length or ISO band lower bound, for
    /// sorting; nil for no focal length and the lowest ISO band.
    var sortValue: Int? {
        switch self {
        case let .focalLength(value): value
        case let .iso(range): range.lower ?? .min
        default: nil
        }
    }
}
