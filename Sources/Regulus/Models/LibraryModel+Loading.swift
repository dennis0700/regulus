import Foundation
import RegulusCore

/// 读取照片库、监听外部改动
/// Loading the library and watching for outside changes.
extension LibraryModel {
    /// 重新扫描照片库并读取照片文件里的星级、旗标、标题和拍摄日期。root 为 nil 表示还没设置。
    /// 索引在 `.regulus/search-index.json`：没变的文件直接用索引里的标签，新增/改动的文件才读，消失的从索引里删除。
    /// Rescan the library and read the stars, flags, titles and shooting dates from the files. A nil root means it is
    /// not set yet. The index in `.regulus/search-index.json` supplies tags for unchanged files, so only new or changed
    /// files are read; entries of files that disappeared are dropped.
    func load(root: URL?) {
        generation += 1
        let current = generation
        let rootChanged = self.root != root
        self.root = root
        loadError = nil
        watch(root)
        guard let root else {
            snapshot = nil
            flags = [:]
            userRatings = [:]
            titles = [:]
            captureDates = [:]
            shotInfos = [:]
            indexEntries = [:]
            searchIndex = nil
            isLoading = false
            return
        }
        if rootChanged {
            indexEntries = [:]
            searchIndex = nil
        }
        isLoading = true
        let addedFolders = addedFolders
        let excludedFolders = excludedFolders
        Task {
            do {
                let scanned = try await Task.detached(priority: .userInitiated) {
                    try PhotoLibrary.scan(root, addedFolders: addedFolders, excludedFolders: excludedFolders)
                }.value
                guard current == generation else { return }
                snapshot = scanned
                dropMissingFolderSelection()
                selection = selection.filter { url in scanned.photos.contains { $0.url == url } }
                // 先显示网格；标签来自索引或后台读取，随后补上 / show the grid first; tags from the index or a
                // background read follow
                let table = speciesTable
                // 同一照片库再次扫描时直接用内存里的条目，不必重读索引文件 / a rescan of the same library uses the
                // entries in memory instead of re-reading the index file
                let known = indexEntries.isEmpty ? nil : Array(indexEntries.values)
                let reconciled = await Task.detached(priority: .userInitiated) {
                    PhotoSearchIndexer.reconcile(root: root, photos: scanned.photos, known: known)
                }.value
                guard current == generation else { return }
                var ratings: [URL: Int] = [:], flagged: [URL: PhotoFlag] = [:], named: [URL: String] = [:]
                var dates: [URL: DateComponents] = [:], shots: [URL: ShotInfo] = [:]
                for (url, tag) in reconciled.tags {
                    ratings[url] = tag.rating
                    flagged[url] = tag.flag
                    named[url] = tag.title
                    dates[url] = tag.captureDate
                    if tag.shot != ShotInfo() { shots[url] = tag.shot }
                }
                // 还在排队写入的评分和旗标以设置的值为准，否则会一张张跳回旧值；评分会覆盖排除，排除会清掉星级
                // ratings and flags still queued for writing keep the value set, otherwise they flip back photo by
                // photo; a rating replaces a reject, and a reject clears the stars
                for (url, stars) in pendingRatings {
                    ratings[url] = stars == 0 ? nil : stars
                    if flagged[url] == .rejected { flagged[url] = nil }
                }
                for (url, flag) in pendingFlags {
                    flagged[url] = flag
                    if flag == .rejected { ratings[url] = nil }
                }
                userRatings = ratings
                flags = flagged
                titles = named
                captureDates = dates
                shotInfos = shots
                indexEntries = Dictionary(reconciled.entries.map { ($0.path, $0) },
                                          uniquingKeysWith: { first, _ in first })
                // 内存索引用加载收尾时的最新界面状态，覆盖加载期间发生的写入 / build the in-memory index from the
                // current UI state at the end, so writes that landed during the load are included
                var finalTags: [URL: PhotoTags] = [:]
                for photo in scanned.photos {
                    finalTags[photo.url] = PhotoTags(rating: userRatings[photo.url], flag: flags[photo.url],
                                                     title: titles[photo.url], captureDate: captureDates[photo.url],
                                                     shot: shotInfos[photo.url] ?? ShotInfo())
                }
                let built = await Task.detached(priority: .userInitiated) {
                    Self.makeSearchIndex(photos: scanned.photos, tags: finalTags, table: table)
                }.value
                guard current == generation else { return }
                searchIndex = built
                if reconciled.changed {
                    scheduleIndexSave()
                }
            } catch {
                guard current == generation else { return }
                snapshot = nil
                loadError = error.localizedDescription
            }
            isLoading = false
        }
    }

    /// 后台建立内存搜索索引；鸟种信息按名录解析。与「照片 / 观鸟」模式无关：模式只决定界面上能选哪些条件
    /// Build the in-memory index off the main actor; species info comes from the checklist. It does not depend on the
    /// Photos / Birding mode, which only decides which conditions the UI offers.
    nonisolated static func makeSearchIndex(photos: [LibraryPhoto], tags: [URL: PhotoTags],
                                            table: SpeciesInfoTable?) -> PhotoSearchIndexData {
        var builder = PhotoSearchIndexBuilder()
        let calendar = Calendar.current
        for photo in photos {
            let tag = tags[photo.url] ?? PhotoTags()
            let info = tag.title.flatMap { table?.info(named: $0) }
            let fallback = photo.modified.map { calendar.dateComponents([.year, .month, .day], from: $0) }
            builder.add(url: photo.url, name: photo.name, tags: tag, info: info, fallbackDate: fallback)
        }
        return builder.build()
    }

    /// 在 App 改写了照片的评分、旗标或标题后更新索引；失败回滚后也调用。内存索引按当前界面状态更新，搜索立即生效；
    /// 磁盘索引只记文件实际读回的标签和新签名（在后台读），下次扫描就不用重读这些文件
    /// Update the index after the app rewrites photos; also called after a rollback. The in-memory index follows the
    /// current UI state so search updates at once; the on-disk index records the tags actually read back and the new
    /// signature (read in the background), so the next scan need not re-read these files.
    func syncIndexAfterEdits(_ urls: [URL]) async {
        guard let root, !urls.isEmpty else { return }
        // 照片库换过了（这些照片不在当前索引里）就不动 / skip photos that are not in the current library's index
        let urls = urls.filter { indexEntries[$0.standardizedFileURL.path] != nil }
        guard !urls.isEmpty else { return }
        let updates = urls.map { url in
            let tags = PhotoTags(rating: userRatings[url], flag: flags[url], title: titles[url],
                                 captureDate: captureDates[url], shot: shotInfos[url] ?? ShotInfo())
            return PhotoIndexUpdate(url: url, name: url.deletingPathExtension().lastPathComponent, tags: tags,
                                    info: tags.title.flatMap { speciesTable?.info(named: $0) },
                                    fallbackDate: searchIndex?.facts[url]?.day)
        }
        searchIndex?.update(updates)
        let read = await Task.detached(priority: .utility) {
            let tags = RatingFile.readAllForIndex(urls).tags
            return urls.compactMap { url in
                tags[url].flatMap { tags in FileSignature(url: url).map { (url, $0, tags) } }
            }
        }.value
        guard self.root == root else { return }
        for (url, signature, tags) in read {
            let path = url.standardizedFileURL.path
            guard indexEntries[path] != nil else { continue }
            indexEntries[path] = PhotoIndexEntry(path: path, signature: signature, tags: tags)
        }
        if !read.isEmpty { scheduleIndexSave() }
    }

    /// 名录更新后按当前照片和内存里的标签重建搜索索引（鸟种对应的分类、IUCN、罕见度可能变了）
    /// Rebuild the in-memory search index after a checklist update (taxonomy, IUCN and rarity may have changed).
    func rebuildSearchIndex() {
        // 旧索引里的鸟种信息已经不对，先回退到按当前状态逐张判断 / the old index has stale species info; fall back
        // to per-photo matching until the new one is ready
        searchIndex = nil
        guard let snapshot else { return }
        let photos = snapshot.photos
        var tags: [URL: PhotoTags] = [:]
        for photo in photos {
            tags[photo.url] = PhotoTags(rating: userRatings[photo.url], flag: flags[photo.url],
                                        title: titles[photo.url], captureDate: captureDates[photo.url],
                                        shot: shotInfos[photo.url] ?? ShotInfo())
        }
        let table = speciesTable
        let current = generation
        Task { await self.applySearchIndex(photos: photos, tags: tags, table: table, generation: current) }
    }

    /// 后台建好后回主线程赋值；显式拆开避免把主线程捕获的值直接送进 detached 闭包
    /// Build off the main actor and apply on it; split so main-actor values aren't sent straight into the detached
    /// closure.
    private func applySearchIndex(photos: [LibraryPhoto], tags: [URL: PhotoTags], table: SpeciesInfoTable?,
                                  generation current: Int) async {
        let built = await Self.buildSearchIndex(photos: photos, tags: tags, table: table)
        guard current == generation else { return }
        searchIndex = built
    }

    nonisolated private static func buildSearchIndex(photos: [LibraryPhoto], tags: [URL: PhotoTags],
                                                     table: SpeciesInfoTable?) async -> PhotoSearchIndexData {
        await Task.detached(priority: .userInitiated) {
            makeSearchIndex(photos: photos, tags: tags, table: table)
        }.value
    }

    /// 合并短时间内的多次保存，最后一次改动 0.5 秒后写一次；保存依次进行，旧内容不会后写完覆盖新内容。
    /// 要写的条目在调用时取好，照片库切换后也写回原来的库
    /// Coalesce saves: write once 0.5 s after the last change. Saves run one after another so an older snapshot never
    /// lands last. The entries are taken at call time, so a save still goes to its own library after a switch.
    func scheduleIndexSave() {
        guard let root else { return }
        let entries = Array(indexEntries.values)
        let previous = indexSaveTask
        previous?.cancel()
        indexSaveTask = Task {
            await previous?.value
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await Task.detached(priority: .utility) {
                PhotoSearchIndex(entries: entries).save(root: root)
            }.value
        }
    }

    /// 导入完成后显示这次导入的照片 / Show the photos of the import that just finished.
    func showImported(_ urls: [URL]) {
        recentImport = urls.map { LibraryPhoto(url: $0.standardizedFileURL) }
        sidebarSelection = .recentImport
    }

    /// 照片库或手动添加的文件夹变了才重建监听（每次重新扫描都会调用）
    /// Rebuild the watcher only when the library or the added folders change (called on every rescan).
    private func watch(_ root: URL?) {
        let folders = root.map { [$0] + addedFolders } ?? []
        let paths = folders.map(\.path)
        guard paths != watchedPaths else { return }
        watchedPaths = paths
        watcher = folders.isEmpty ? nil : FolderWatcher(folders) { [weak self] in
            Task { @MainActor in self?.rescanAfterOutsideChange() }
        }
    }

    /// 在 Finder 等 App 外改动了文件或文件夹：重新扫描；分析进行中就等它结束再扫，免得每写一张照片就重扫一次
    /// Files or folders changed outside the app: rescan, or wait for a running analysis to end rather than rescanning
    /// after every photo it writes.
    private func rescanAfterOutsideChange() {
        guard root != nil else { return }
        if isAnalyzing {
            rescanAfterAnalysis = true
        } else {
            load(root: root)
        }
    }

    func rescanIfPending() {
        guard rescanAfterAnalysis else { return }
        rescanAfterAnalysis = false
        load(root: root)
    }

    private func dropMissingFolderSelection() {
        guard case let .folder(url) = sidebarSelection else { return }
        if !FileManager.default.fileExists(atPath: url.path) { sidebarSelection = .all }
    }
}
