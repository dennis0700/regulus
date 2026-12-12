import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import RegulusCore

private func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("regulus-index-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// 生成一张带 EXIF 日期的 1×1 JPEG / A 1×1 JPEG with an EXIF date.
private func writeJPEG(_ url: URL, date: String) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let image = context.makeImage()!
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    let properties: [CFString: Any] = [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: date]]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
}

private func urls(_ root: URL) throws -> [LibraryPhoto] {
    try PhotoLibrary.scan(root).photos
}

@Test func indexBuildsFromFilesAndIsReusedOnNextScan() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = root.appendingPathComponent("2026/a.jpg")
    let b = root.appendingPathComponent("2026/b.jpg")
    try writeJPEG(a, date: "2026:10:24 08:00:00")
    try writeJPEG(b, date: "2026:10:25 08:00:00")

    let first = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(first.tags[a.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 24))
    #expect(first.tags[b.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 25))
    #expect(first.changed)
    PhotoSearchIndex(entries: first.entries).save(root: root)
    #expect(PhotoSearchIndex.load(root: root)?.entries.count == 2)

    // 文件没变：复用索引，不重新读 / unchanged files are reused, not read again
    let second = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(!second.changed)
    #expect(second.tags == first.tags)
}

@Test func indexDropsDeletedPhotosAndReadsNewOnes() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let a = root.appendingPathComponent("a.jpg")
    let b = root.appendingPathComponent("b.jpg")
    try writeJPEG(a, date: "2026:10:24 08:00:00")
    try writeJPEG(b, date: "2026:10:25 08:00:00")
    let first = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    PhotoSearchIndex(entries: first.entries).save(root: root)

    try FileManager.default.removeItem(at: a)
    let c = root.appendingPathComponent("c.jpg")
    try writeJPEG(c, date: "2026:10:26 08:00:00")
    let second = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(second.entries.map(\.path).sorted() == [b, c].map { $0.standardizedFileURL.path }.sorted())
    #expect(second.tags[b.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 25))
    #expect(second.tags[c.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 26))
    #expect(second.tags[a.standardizedFileURL] == nil)
    #expect(second.changed)
}

@Test func indexFollowsRenamedPhotoWithoutRereading() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let old = root.appendingPathComponent("old.jpg")
    try writeJPEG(old, date: "2026:10:24 08:00:00")
    let first = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    PhotoSearchIndex(entries: first.entries).save(root: root)

    let moved = root.appendingPathComponent("sub/new.jpg")
    try FileManager.default.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: old, to: moved)
    let second = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(second.entries.map(\.path) == [moved.standardizedFileURL.path])
    #expect(second.tags[moved.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 24))
    #expect(second.changed)
}

@Test func indexRereadsRewrittenFileEvenWhenModificationDateIsKept() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let photo = root.appendingPathComponent("a.jpg")
    try writeJPEG(photo, date: "2026:10:24 08:00:00")
    let first = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    PhotoSearchIndex(entries: first.entries).save(root: root)

    // 换成另一张同名照片，并把修改时间恢复成原来的值（像 App 的原子替换）
    // Replace it with a different photo of the same name and restore the modification time, as the app's atomic
    // rewrite does.
    let replacement = root.appendingPathComponent("replacement.jpg")
    try writeJPEG(replacement, date: "2026:10:30 08:00:00")
    let oldDates = try FileManager.default.attributesOfItem(atPath: photo.path)
        .filter { $0.key == .creationDate || $0.key == .modificationDate }
    try FileManager.default.setAttributes(oldDates, ofItemAtPath: replacement.path)
    _ = try FileManager.default.replaceItemAt(photo, withItemAt: replacement)

    let second = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(second.tags[photo.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 30))
    #expect(second.changed)
}

@Test func indexRereadsInPlaceRewriteEvenWhenModificationDateIsKept() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let photo = root.appendingPathComponent("a.jpg")
    try writeJPEG(photo, date: "2026:10:24 08:00:00")
    let first = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))

    // 原位改写（文件标识不变）后把修改时间和大小都恢复：只有 ctime 会变
    // Rewrite in place (same file id) and restore the modification time; only ctime changes.
    let original = try FileManager.default.attributesOfItem(atPath: photo.path)
    let replacement = root.appendingPathComponent("tmp.jpg")
    try writeJPEG(replacement, date: "2026:10:30 08:00:00")
    let handle = try FileHandle(forWritingTo: photo)
    try handle.truncate(atOffset: 0)
    try handle.write(contentsOf: Data(contentsOf: replacement))
    try handle.close()
    try FileManager.default.removeItem(at: replacement)
    try FileManager.default.setAttributes(original.filter { $0.key == .modificationDate }, ofItemAtPath: photo.path)

    let second = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root), known: first.entries)
    #expect(second.tags[photo.standardizedFileURL]?.captureDate == DateComponents(year: 2026, month: 10, day: 30))
}

@Test func reconcileUsesInMemoryEntriesWithoutTheIndexFile() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let photo = root.appendingPathComponent("a.jpg")
    try writeJPEG(photo, date: "2026:10:24 08:00:00")
    let first = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    // 没有写索引文件，也能靠内存条目判断没变 / no index file saved; the in-memory entries still say unchanged
    let second = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root), known: first.entries)
    #expect(!second.changed)
    #expect(second.tags == first.tags)
}

@Test func indexIgnoresVideosButKeepsThemInEntries() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let video = root.appendingPathComponent("clip.mp4")
    try Data("video".utf8).write(to: video)
    let result = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(result.entries.map(\.path) == [video.standardizedFileURL.path])
    #expect(result.tags[video.standardizedFileURL] == PhotoTags())
}

@Test func inMemoryIndexFiltersAndCountsLikeTheBruteForceSearch() throws {
    let pond = SpeciesInfo(zh: "池鹭", en: "Chinese Pond Heron", sci: "Ardeola bacchus", inChina: true,
                           order: "鹈形目", family: "鹭科", genus: "池鹭属", iucn: "LC", rarity: 11.6)
    let spoon = SpeciesInfo(zh: "勺嘴鹬", en: "Spoon-billed Sandpiper", sci: "Calidris pygmaea", inChina: true,
                            order: "鸻形目", family: "鹬科", genus: "滨鹬属", iucn: "CR", rarity: 80)
    let table = SpeciesInfoTable(entries: [pond, spoon])
    let a = URL(fileURLWithPath: "/photos/a.jpg")
    let b = URL(fileURLWithPath: "/photos/b.jpg")
    let c = URL(fileURLWithPath: "/photos/c.jpg")
    let photos = [a, b, c].map { LibraryPhoto(url: $0, modified: Date(timeIntervalSinceReferenceDate: 0)) }
    let tags: [URL: PhotoTags] = [
        a: PhotoTags(rating: 3, title: "池鹭", captureDate: DateComponents(year: 2026, month: 10, day: 24)),
        b: PhotoTags(title: "勺嘴鹬", captureDate: DateComponents(year: 2026, month: 11, day: 2)),
        c: PhotoTags(),
    ]
    var builder = PhotoSearchIndexBuilder()
    for photo in photos {
        let tag = tags[photo.url] ?? PhotoTags()
        builder.add(url: photo.url, name: photo.name, tags: tag,
                    info: tag.title.flatMap { table.info(named: $0) },
                    fallbackDate: DateComponents(year: 2026, month: 10, day: 20))
    }
    let index = builder.build()
    let filter = PhotoFilter(tokens: [.taxon(.family, "鹭科"), .date(DateSpan("2026-10")!)])
    #expect(index.matching(filter, in: photos).map(\.url) == [a])
    #expect(index.matching(PhotoFilter(tokens: [.iucn("CR")]), in: photos).map(\.url) == [b])
    #expect(Set(index.options(in: photos, kind: .species).map(\.token)) == Set([.species("池鹭"), .species("勺嘴鹬")]))
    #expect(index.daySet(in: photos) == [20261020, 20261024, 20261102])
    #expect(index.count(in: DateSpan("2026-10")!, photos: photos) == 2)

    // 写入后更新：把 c 改成池鹭 / after writing a new title the index follows
    let updated = index.updating(url: c, name: "c", tags: PhotoTags(title: "池鹭"), info: pond,
                                 fallbackDate: DateComponents(year: 2026, month: 10, day: 20))
    #expect(updated.matching(PhotoFilter(tokens: [.species("池鹭")]), in: photos).map(\.url) == [a, c])
    #expect(updated.options(in: photos, kind: .species).first { $0.token == .species("池鹭") }?.count == 2)
}

@Test func indexFileRoundTripsAndRejectsUnknownVersion() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let photo = root.appendingPathComponent("a.jpg")
    try writeJPEG(photo, date: "2026:10:24 08:00:00")
    let result = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    PhotoSearchIndex(entries: result.entries).save(root: root)
    #expect(PhotoSearchIndex.load(root: root)?.entries == result.entries)

    let url = PhotoSearchIndex.fileURL(root: root)
    var json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    json["version"] = PhotoSearchIndex.version + 1
    try JSONSerialization.data(withJSONObject: json).write(to: url)
    #expect(PhotoSearchIndex.load(root: root) == nil)
}
@Test func shootingDetailsFilterByCameraFocalLengthAndISO() {
    let a = URL(fileURLWithPath: "/photos/a.jpg")
    let b = URL(fileURLWithPath: "/photos/b.jpg")
    let c = URL(fileURLWithPath: "/photos/c.jpg")
    let photos = [a, b, c].map { LibraryPhoto(url: $0) }
    let shots: [URL: ShotInfo] = [
        a: ShotInfo(camera: "SONY ILCE-1", focalLength: 600, iso: 800),
        b: ShotInfo(camera: "Canon EOS R5", focalLength: 399.6, iso: 3200),
        c: ShotInfo(),
    ]
    var builder = PhotoSearchIndexBuilder()
    for photo in photos {
        builder.add(url: photo.url, name: photo.name, tags: PhotoTags(shot: shots[photo.url]!), info: nil,
                    fallbackDate: nil)
    }
    let index = builder.build()
    #expect(index.matching(PhotoFilter(tokens: [.camera("SONY ILCE-1")]), in: photos).map(\.url) == [a])
    #expect(index.matching(PhotoFilter(tokens: [.focalLength(600)]), in: photos).map(\.url) == [a])
    // 399.6 四舍五入为 400；读不到焦距的单独一项 / 399.6 rounds to 400; photos without one get their own option
    #expect(index.matching(PhotoFilter(tokens: [.focalLength(400)]), in: photos).map(\.url) == [b])
    #expect(index.matching(PhotoFilter(tokens: [.focalLength(nil)]), in: photos).map(\.url) == [c])
    #expect(Set(index.options(in: photos, kind: .focalLength).map(\.token))
        == [.focalLength(600), .focalLength(400), .focalLength(nil)])
    // 同类「或」，不同类「且」/ OR within a kind, AND across kinds
    let filter = PhotoFilter(tokens: [.camera("SONY ILCE-1"), .camera("Canon EOS R5"), .iso(ValueRange(lower: 3200, upper: 6400))])
    #expect(index.matching(filter, in: photos).map(\.url) == [b])
    #expect(index.matching(PhotoFilter(text: "canon"), in: photos).map(\.url) == [b])
    #expect(Set(index.options(in: photos, kind: .camera).map(\.token))
        == [.camera("SONY ILCE-1"), .camera("Canon EOS R5")])
    #expect(index.options(in: photos, kind: .iso).map(\.token).count == 2)

    let updated = index.updating(url: a, name: "a", tags: PhotoTags(shot: ShotInfo(camera: "Canon EOS R5")),
                                 info: nil, fallbackDate: nil)
    #expect(updated.matching(PhotoFilter(tokens: [.camera("SONY ILCE-1")]), in: photos).isEmpty)
    #expect(updated.matching(PhotoFilter(tokens: [.focalLength(600)]), in: photos).isEmpty)
    #expect(updated.matching(PhotoFilter(tokens: [.focalLength(nil)]), in: photos).map(\.url) == [a, c])
}

@Test func valueBandsCoverEveryValueOnce() {
    for value in [50, 199, 200, 6400, 12800, 102400] {
        #expect(ValueRange.isoBands.filter { $0.contains(value) }.count == 1, "\(value)")
    }
    #expect(ValueRange.isoBands.first?.title == "< 200")
    #expect(ValueRange.isoBands.last?.title == "≥ 12800")
    #expect(ValueRange(lower: 400, upper: 600).title == "400–600")
}

@Test func shotInfoRoundTripsThroughTheIndexFile() throws {
    let tags = PhotoTags(rating: 2, shot: ShotInfo(camera: "SONY ILCE-1", focalLength: 600, iso: 800))
    let data = try JSONEncoder().encode(tags)
    #expect(try JSONDecoder().decode(PhotoTags.self, from: data) == tags)
    let empty = try JSONEncoder().encode(PhotoTags(rating: 2))
    #expect(!String(decoding: empty, as: UTF8.self).contains("shot"))
    #expect(try JSONDecoder().decode(PhotoTags.self, from: empty) == PhotoTags(rating: 2))
}

@Test func reconcileReadsShootingDetailsFromTheFile() throws {
    let root = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: root) }
    let photo = root.appendingPathComponent("a.jpg")
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let destination = CGImageDestinationCreateWithURL(photo as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    let properties: [CFString: Any] = [
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "SONY", kCGImagePropertyTIFFModel: "ILCE-1"],
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifFocalLength: 600.0,
                                         kCGImagePropertyExifISOSpeedRatings: [1600]] as [CFString: Any],
    ]
    CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    let result = PhotoSearchIndexer.reconcile(root: root, photos: try urls(root))
    #expect(result.tags[photo.standardizedFileURL]?.shot == ShotInfo(camera: "SONY ILCE-1", focalLength: 600, iso: 1600))
}
