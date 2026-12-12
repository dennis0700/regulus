import Foundation

/// 照片文件当前版本的一个轻量签名：大小、修改时间、创建时间和系统文件标识。任一变化都说明文件被改过，
/// 包括 App 自己保留修改时间的元数据原子替换（替换后文件标识会变）。
/// A cheap signature of a photo file's current contents: size, modification/creation time and the file resource
/// identifier. Any change means the file was rewritten, including the app's own atomic metadata swaps, which keep the
/// dates but change the file identity.
public struct FileSignature: Codable, Sendable, Hashable {
    public var size: Int64
    /// `timeIntervalSinceReferenceDate` / `timeIntervalSinceReferenceDate`.
    public var modified: Double
    public var created: Double
    /// 属性修改时间（ctime）：文件内容或属性每次变化都由系统更新，不能手动设回，所以保留了修改时间的原位改写也能发现
    /// Attribute change time (ctime): the system bumps it on every content or attribute change and it cannot be set
    /// back, so even an in-place rewrite that restores the modification time is noticed.
    public var changed: Double
    /// `URLResourceKey.fileResourceIdentifierKey` 的原始数据；取不到时为 nil / Raw
    /// `URLResourceKey.fileResourceIdentifierKey`; nil when unavailable.
    public var fileID: Data?

    public init(size: Int64, modified: Double, created: Double, changed: Double, fileID: Data?) {
        self.size = size
        self.modified = modified
        self.created = created
        self.changed = changed
        self.fileID = fileID
    }

    /// 读不出属性时为 nil / nil when the file's attributes cannot be read.
    public init?(url: URL) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .creationDateKey,
                                         .attributeModificationDateKey, .fileResourceIdentifierKey]
        guard let values = try? url.resourceValues(forKeys: keys), let size = values.fileSize else { return nil }
        self.init(size: Int64(size), modified: values.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0,
                  created: values.creationDate?.timeIntervalSinceReferenceDate ?? 0,
                  changed: values.attributeModificationDate?.timeIntervalSinceReferenceDate ?? 0,
                  fileID: values.fileResourceIdentifier as? Data)
    }

    /// 是否和另一个签名是同一份内容（改名/移动后仍成立，前提是内容没被改）。改名会更新 ctime，所以这里不比较它
    /// Whether both signatures describe the same content (still true after a move or rename, as long as it was not
    /// rewritten). A rename bumps ctime, so it is not compared here.
    public func identifiesSameContent(as other: FileSignature) -> Bool {
        size == other.size && modified == other.modified && created == other.created
            && fileID != nil && fileID == other.fileID
    }
}

/// 搜索索引里的一条照片记录 / One photo's entry in the search index.
public struct PhotoIndexEntry: Codable, Sendable, Equatable {
    public var path: String
    public var signature: FileSignature
    public var tags: PhotoTags

    public init(path: String, signature: FileSignature, tags: PhotoTags) {
        self.path = path
        self.signature = signature
        self.tags = tags
    }
}

extension PhotoTags: Codable {
    private enum CodingKeys: String, CodingKey { case rating, flag, title, captureDate, shot }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(rating: try values.decodeIfPresent(Int.self, forKey: .rating),
                  flag: try values.decodeIfPresent(PhotoFlag.self, forKey: .flag),
                  title: try values.decodeIfPresent(String.self, forKey: .title),
                  captureDate: try values.decodeIfPresent(DateComponents.self, forKey: .captureDate),
                  shot: try values.decodeIfPresent(ShotInfo.self, forKey: .shot) ?? ShotInfo())
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(rating, forKey: .rating)
        try values.encodeIfPresent(flag, forKey: .flag)
        try values.encodeIfPresent(title, forKey: .title)
        try values.encodeIfPresent(captureDate, forKey: .captureDate)
        if shot != ShotInfo() { try values.encode(shot, forKey: .shot) }
    }
}

extension PhotoFlag: Codable {
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let flag = PhotoFlag(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
        }
        self = flag
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// 照片搜索索引的持久化格式。只保存从照片文件读出的原始标签；鸟种分类、IUCN、罕见度由名录在查询时解析，
/// 所以名录更新不需要重建索引。索引可以随时删除重建，不是用户数据。
/// The on-disk search index format. Only the tags read from the photo files are stored; taxonomy, IUCN and rarity are
/// resolved from the checklist at query time, so a checklist update never invalidates the index. It is disposable and
/// can always be rebuilt from the photos.
public struct PhotoSearchIndex: Codable, Sendable {
    /// 索引格式版本；不认识的版本按空索引处理。3 加了拍摄参数，旧索引会重建一次
    /// Format version; unknown versions are treated as an empty index. 3 added shooting details, so older indexes are
    /// rebuilt once.
    public static let version = 3
    /// 放在照片库根目录下的隐藏文件夹里；扫描和 `FolderWatcher` 都会忽略 / In a hidden folder under the library root;
    /// both the scan and `FolderWatcher` skip it.
    public static let directoryName = ".regulus"
    public static let fileName = "search-index.json"

    public var version: Int
    public var entries: [PhotoIndexEntry]

    public init(version: Int = PhotoSearchIndex.version, entries: [PhotoIndexEntry] = []) {
        self.version = version
        self.entries = entries
    }

    public static func fileURL(root: URL) -> URL {
        root.appendingPathComponent(directoryName, isDirectory: true).appendingPathComponent(fileName)
    }

    /// 读取索引；文件不存在、损坏或版本不认识时返回 nil / Read the index; nil when missing, corrupt or written by a
    /// newer format.
    public static func load(root: URL) -> PhotoSearchIndex? {
        guard let data = try? Data(contentsOf: fileURL(root: root)),
              let index = try? JSONDecoder().decode(PhotoSearchIndex.self, from: data),
              index.version == version else { return nil }
        return index
    }

    /// 原子写入；失败不影响搜索，下次扫描会重建 / Write atomically; failure only costs a rebuild on the next scan.
    public func save(root: URL) {
        let directory = root.appendingPathComponent(Self.directoryName, isDirectory: true)
        let sorted = PhotoSearchIndex(version: version, entries: entries.sorted { $0.path < $1.path })
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(sorted)
            try data.write(to: Self.fileURL(root: root), options: .atomic)
        } catch {
            // 索引只是缓存，写不进去就忽略 / a cache is not worth surfacing an error for
        }
    }
}

/// 扫描得到的照片和索引对账后的结果 / The result of reconciling the scanned photos with the stored index.
public struct PhotoIndexReconciliation: Sendable {
    public let entries: [PhotoIndexEntry]
    /// 当前每张照片的标签（视频和打不开的文件是空标签），键为扫描得到的照片 URL
    /// Tags of every current photo (empty for videos and unreadable files), keyed by the scanned photo URL.
    public let tags: [URL: PhotoTags]
    /// 索引是否有增删改，需要写回 / Whether the index changed and should be saved.
    public let changed: Bool
}

/// 用扫描结果和磁盘索引对账：没变的文件复用已读的标签，新增或改动的文件才读元数据，已消失的文件从索引里删除。
/// 调用方应放在后台任务里执行。
/// Reconcile a scan against the on-disk index: unchanged files reuse their tags, only new or changed files are read,
/// and entries for files that disappeared are dropped. Call it from a background task.
public enum PhotoSearchIndexer {
    /// known 是内存里已有的条目（同一照片库上一次加载的结果）；为 nil 时从磁盘读
    /// `known` holds the entries already in memory (from the previous load of the same library); nil reads the disk.
    public static func reconcile(root: URL, photos: [LibraryPhoto],
                                 known: [PhotoIndexEntry]? = nil) -> PhotoIndexReconciliation {
        let stored = known.map { PhotoSearchIndex(entries: $0) } ?? PhotoSearchIndex.load(root: root)
        var oldByPath: [String: PhotoIndexEntry] = [:]
        for entry in stored?.entries ?? [] { oldByPath[entry.path] = entry }
        let currentPaths = Set(photos.map { $0.url.standardizedFileURL.path })
        // 只有旧路径已经不在的条目才可能是移动/改名；还在原路径的不能拿去匹配新文件
        // Only entries whose old path disappeared can be moves/renames; an entry still at its path must not be reused
        // for a different file.
        var movedByFileID: [Data: PhotoIndexEntry] = [:]
        for entry in stored?.entries ?? [] where !currentPaths.contains(entry.path) {
            if let fileID = entry.signature.fileID { movedByFileID[fileID] = entry }
        }

        var entriesByPath: [String: PhotoIndexEntry] = [:]
        var toRead: [URL] = []
        for photo in photos {
            let url = photo.url.standardizedFileURL
            guard let signature = FileSignature(url: url) else { continue }
            if let old = oldByPath[url.path] {
                if old.signature == signature {
                    entriesByPath[url.path] = old
                } else {
                    // 同路径但内容变了：重新读 / same path, new contents: read again
                    entriesByPath[url.path] = PhotoIndexEntry(path: url.path, signature: signature, tags: PhotoTags())
                    toRead.append(photo.url)
                }
                continue
            }
            if let fileID = signature.fileID, let old = movedByFileID[fileID],
               old.signature.identifiesSameContent(as: signature) {
                // 移动/改名：标签跟着文件走 / a move or rename: the tags follow the file
                entriesByPath[url.path] = PhotoIndexEntry(path: url.path, signature: signature, tags: old.tags)
                continue
            }
            entriesByPath[url.path] = PhotoIndexEntry(path: url.path, signature: signature, tags: PhotoTags())
            toRead.append(photo.url)
        }

        // 只读新增和改动的文件；视频不读，和加载时一致。打不开的文件不写进索引，下次扫描再试；当前这次按空标签处理
        // Only new and changed files are read; videos are skipped, as when loading. Files that cannot be opened are
        // left out of the index so the next scan retries them; this scan treats them as having no tags.
        let readable = toRead.filter { !LibraryPhoto(url: $0).isVideo }
        let read = RatingFile.readAllForIndex(readable)
        for (url, tags) in read.tags {
            entriesByPath[url.standardizedFileURL.path]?.tags = tags
        }
        for url in read.failed { entriesByPath[url.standardizedFileURL.path] = nil }

        var tags: [URL: PhotoTags] = [:]
        for photo in photos {
            tags[photo.url] = entriesByPath[photo.url.standardizedFileURL.path]?.tags ?? PhotoTags()
        }
        let entries = photos.compactMap { entriesByPath[$0.url.standardizedFileURL.path] }
        let newByPath = Dictionary(entries.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = stored == nil || newByPath != oldByPath || entries.count != (stored?.entries.count ?? 0)
        return PhotoIndexReconciliation(entries: entries, tags: tags, changed: changed)
    }
}

/// 搜索面板里的一类条件 / One kind of condition in the search popover.
public enum PhotoSearchKind: Hashable, Sendable, CaseIterable {
    case species, taxon, date, iucn, rarity, camera, focalLength, iso
}

extension PhotoSearchKind {
    /// 这个模式下搜索面板提供的类别：观鸟模式是鸟类条件和日期，照片模式是日期和拍摄参数
    /// Whether the search popover offers this kind in the mode: Birding has the bird kinds and dates, Photos has dates
    /// and shooting details.
    public func isOffered(birding: Bool) -> Bool {
        switch self {
        case .date: true
        case .species, .taxon, .iucn, .rarity: birding
        case .camera, .focalLength, .iso: !birding
        }
    }
}

extension SearchToken {
    /// 这个标签在搜索面板里属于哪一类 / Which kind of the search popover this token belongs to.
    public var searchKind: PhotoSearchKind {
        switch self {
        case .species: .species
        case .taxon: .taxon
        case .date: .date
        case .iucn: .iucn
        case .rarity: .rarity
        case .camera: .camera
        case .focalLength: .focalLength
        case .iso: .iso
        }
    }
}

extension ShotInfo {
    /// 这张照片的相机、焦距（读不到时是 `.focalLength(nil)`）、ISO 档 / This photo's camera, focal length
    /// (`.focalLength(nil)` when missing) and ISO band.
    public var tokens: [SearchToken] {
        var tokens: [SearchToken] = []
        if let camera { tokens.append(.camera(camera)) }
        tokens.append(.focalLength(roundedFocalLength))
        if let iso, let band = ValueRange.isoBands.first(where: { $0.contains(iso) }) { tokens.append(.iso(band)) }
        return tokens
    }
}

/// 正在建的内存索引，按搜索条件的各类值分桶 / An in-memory index under construction, bucketed by the values each
/// search kind looks at.
public struct PhotoSearchIndexBuilder: Sendable {
    public private(set) var facts: [URL: PhotoFacts] = [:]
    /// 鸟种和目科属算同一类 / species and taxa are one kind.
    private var bird: [SearchToken: Set<URL>] = [:]
    private var iucn: [SearchToken: Set<URL>] = [:]
    private var rarity: [SearchToken: Set<URL>] = [:]
    private var days: [Int: Set<URL>] = [:]
    /// 相机、焦距、ISO 档 / Cameras, focal lengths and ISO bands.
    private var shot: [SearchToken: Set<URL>] = [:]

    public init() {}

    /// 加入一张照片；名录解析结果由调用方传入，避免在这里依赖名录表 / Add one photo; the caller resolves the checklist
    /// info so the builder does not depend on the table.
    public mutating func add(url: URL, name: String, tags: PhotoTags, info: SpeciesInfo?,
                             fallbackDate: DateComponents?) {
        let day = tags.captureDate ?? fallbackDate
        facts[url] = PhotoFacts(name: name, title: tags.title, info: info, day: day, shot: tags.shot)
        var birdTokens: Set<SearchToken> = []
        if let title = tags.title, info != nil { birdTokens.insert(.species(title)) }
        if let info {
            for rank in TaxonRank.allCases {
                let taxon = rank.name(of: info)
                if !taxon.isEmpty { birdTokens.insert(.taxon(rank, taxon)) }
            }
            if let code = info.iucn { iucn[.iucn(code), default: []].insert(url) }
            if let tier = info.rarityTier { rarity[.rarity(tier), default: []].insert(url) }
        }
        for token in birdTokens { bird[token, default: []].insert(url) }
        if let value = day.flatMap(DateSpan.value) { days[value, default: []].insert(url) }
        // 视频不读 EXIF，不算进「没有焦距」/ videos have no EXIF read, so they don't count as "no focal length"
        if !LibraryPhoto(url: url).isVideo {
            for token in tags.shot.tokens { shot[token, default: []].insert(url) }
        }
    }

    public func build() -> PhotoSearchIndexData {
        PhotoSearchIndexData(facts: facts, bird: bird, iucn: iucn, rarity: rarity, days: days, shot: shot)
    }
}

/// 一张照片在内存索引里要更新成的值 / The values to update one photo to in the in-memory index.
public struct PhotoIndexUpdate: Sendable {
    public let url: URL
    public let name: String
    public let tags: PhotoTags
    public let info: SpeciesInfo?
    public let fallbackDate: DateComponents?

    public init(url: URL, name: String, tags: PhotoTags, info: SpeciesInfo?, fallbackDate: DateComponents?) {
        self.url = url
        self.name = name
        self.tags = tags
        self.info = info
        self.fallbackDate = fallbackDate
    }
}

/// 建好的内存搜索索引，供查询与选项统计使用 / The finished in-memory search index used for filtering and counts.
public struct PhotoSearchIndexData: Sendable {
    public private(set) var facts: [URL: PhotoFacts]
    private(set) var bird: [SearchToken: Set<URL>]
    private(set) var iucn: [SearchToken: Set<URL>]
    private(set) var rarity: [SearchToken: Set<URL>]
    private(set) var days: [Int: Set<URL>]
    private(set) var shot: [SearchToken: Set<URL>]

    /// 这些照片里符合条件的。索引里暂时没有的照片（如刚导入、还没对账的）用 fallback 取信息
    /// Of these photos, the ones matching the filter. Photos not in the index yet (e.g. just imported, not reconciled)
    /// use `fallback` for their facts.
    public func matching(_ filter: PhotoFilter, in photos: [LibraryPhoto],
                         fallback: (LibraryPhoto) -> PhotoFacts) -> [LibraryPhoto] {
        guard !filter.isEmpty else { return photos }
        let candidates = filter.candidateURLs(in: self)
        return photos.filter { photo in
            guard let facts = facts[photo.url] else { return filter.matches(fallback(photo)) }
            guard candidates?.contains(photo.url) ?? true else { return false }
            return filter.matches(facts)
        }
    }

    /// 同上，fallback 用文件名和文件修改时间 / As above, falling back to the file name and modification date.
    public func matching(_ filter: PhotoFilter, in photos: [LibraryPhoto]) -> [LibraryPhoto] {
        matching(filter, in: photos) { photo in
            let day = photo.modified.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
            return PhotoFacts(name: photo.name, title: nil, info: nil, day: day)
        }
    }

    /// 当前范围里每个出现过的条件（日期除外）和照片数 / Tokens of this kind occurring in these photos and their counts.
    public func options(in photos: [LibraryPhoto], kind: PhotoSearchKind) -> [(token: SearchToken, count: Int)] {
        let index: [SearchToken: Set<URL>] = switch kind {
        case .species, .taxon: bird
        case .iucn: iucn
        case .rarity: rarity
        case .camera, .focalLength, .iso: shot
        case .date: [:]
        }
        guard !index.isEmpty else { return [] }
        let urls = Set(photos.map(\.url))
        var result: [(SearchToken, Int)] = []
        for (token, set) in index {
            // 鸟种和目科属共用一个桶，按类别拆开 / species and taxa share a bucket; split them by kind
            switch kind {
            case .species: guard case .species = token else { continue }
            case .taxon: guard case .taxon = token else { continue }
            case .camera: guard case .camera = token else { continue }
            case .focalLength: guard case .focalLength = token else { continue }
            case .iso: guard case .iso = token else { continue }
            default: break
            }
            let count = set.intersection(urls).count
            if count > 0 { result.append((token, count)) }
        }
        return result
    }

    /// 当前范围内的拍摄日（yyyyMMdd）/ Shooting days in these photos (yyyyMMdd).
    public func daySet(in photos: [LibraryPhoto]) -> Set<Int> {
        var result: Set<Int> = []
        for photo in photos {
            if let day = facts[photo.url]?.day.flatMap(DateSpan.value) { result.insert(day) }
        }
        return result
    }

    /// 当前范围内最早和最晚的拍摄日期 / Earliest and latest shooting days in these photos.
    public func dateBounds(in photos: [LibraryPhoto]) -> (first: DateComponents, last: DateComponents)? {
        var first: (Int, DateComponents)?
        var last: (Int, DateComponents)?
        for photo in photos {
            guard let day = facts[photo.url]?.day, let value = DateSpan.value(day) else { continue }
            if first == nil || value < first!.0 { first = (value, day) }
            if last == nil || value > last!.0 { last = (value, day) }
        }
        guard let first, let last else { return nil }
        return (first.1, last.1)
    }

    /// 当前范围内某段日期里的照片数 / Photos in these photos shot within a span.
    public func count(in span: DateSpan, photos: [LibraryPhoto]) -> Int {
        var count = 0
        for photo in photos where facts[photo.url]?.day.map(span.contains) ?? false { count += 1 }
        return count
    }

    /// 用一批照片的新值原地更新索引；用于 App 自己写完评分、旗标、标题之后。只动这些照片所在的桶
    /// Update the index in place with new values for a batch of photos; used after the app writes ratings, flags or
    /// titles. Only the buckets holding these photos are touched.
    public mutating func update(_ updates: [PhotoIndexUpdate]) {
        for update in updates {
            if let old = facts[update.url] {
                if let info = old.info, let title = old.title {
                    bird[.species(title)]?.remove(update.url)
                    for rank in TaxonRank.allCases {
                        let taxon = rank.name(of: info)
                        if !taxon.isEmpty { bird[.taxon(rank, taxon)]?.remove(update.url) }
                    }
                    if let code = info.iucn { iucn[.iucn(code)]?.remove(update.url) }
                    if let tier = info.rarityTier { rarity[.rarity(tier)]?.remove(update.url) }
                }
                if let day = old.day.flatMap(DateSpan.value) { days[day]?.remove(update.url) }
                for token in old.shot.tokens { shot[token]?.remove(update.url) }
            }
            let day = update.tags.captureDate ?? update.fallbackDate
            facts[update.url] = PhotoFacts(name: update.name, title: update.tags.title, info: update.info, day: day,
                                           shot: update.tags.shot)
            if !LibraryPhoto(url: update.url).isVideo {
                for token in update.tags.shot.tokens { shot[token, default: []].insert(update.url) }
            }
            if let title = update.tags.title, let info = update.info {
                bird[.species(title), default: []].insert(update.url)
                for rank in TaxonRank.allCases {
                    let taxon = rank.name(of: info)
                    if !taxon.isEmpty { bird[.taxon(rank, taxon), default: []].insert(update.url) }
                }
                if let code = info.iucn { iucn[.iucn(code), default: []].insert(update.url) }
                if let tier = info.rarityTier { rarity[.rarity(tier), default: []].insert(update.url) }
            }
            if let value = day.flatMap(DateSpan.value) { days[value, default: []].insert(update.url) }
        }
    }

    /// 返回更新后的副本 / A copy with the updates applied.
    public func updating(_ updates: [PhotoIndexUpdate]) -> PhotoSearchIndexData {
        var copy = self
        copy.update(updates)
        return copy
    }

    /// 单张照片的便捷写法 / Convenience for one photo.
    public func updating(url: URL, name: String, tags: PhotoTags, info: SpeciesInfo?,
                         fallbackDate: DateComponents?) -> PhotoSearchIndexData {
        updating([PhotoIndexUpdate(url: url, name: name, tags: tags, info: info, fallbackDate: fallbackDate)])
    }
}

/// 搜索条件能直接用索引收窄的候选集合 / The candidate set a filter can narrow to directly with the index.
/// 文字匹配仍要逐张判断，这里只处理标签 / Text matching is still checked per photo; only the tokens are used here.
private extension PhotoFilter {
    func candidateURLs(in index: PhotoSearchIndexData) -> Set<URL>? {
        var candidates: Set<URL>?
        for kind in SearchToken.Kind.allCases {
            let group = tokens.filter { $0.kind == kind }
            guard !group.isEmpty else { continue }
            var union = Set<URL>()
            for token in group {
                switch token {
                case let .date(span):
                    for (day, urls) in index.days where span.start <= day && day <= span.end {
                        union.formUnion(urls)
                    }
                case .species, .taxon:
                    if let set = index.bird[token] { union.formUnion(set) }
                case .iucn:
                    if let set = index.iucn[token] { union.formUnion(set) }
                case .rarity:
                    if let set = index.rarity[token] { union.formUnion(set) }
                case .camera, .focalLength, .iso:
                    if let set = index.shot[token] { union.formUnion(set) }
                }
            }
            candidates = candidates.map { $0.intersection(union) } ?? union
        }
        return candidates
    }
}