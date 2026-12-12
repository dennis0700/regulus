import RegulusCore
import SwiftUI

/// 工具栏上的搜索按钮：点开搜索面板，按类别（鸟名、科属、日期、IUCN、罕见度、相机、焦距、ISO）选条件，点「搜索」后筛选
/// The search button in the toolbar: opens the search popover to pick conditions by kind (species, taxa, date,
/// IUCN, rarity, camera, focal length, ISO); "Search" applies them.
struct SearchButton: View {
    @Bindable var library: LibraryModel

    var body: some View {
        Button { library.openSearch() } label: {
            Label("搜索", systemImage: "magnifyingglass")
        }
        // 正在筛选时图标着色，提醒当前不是全部照片；平时和旁边的按钮同色 / tinted while a search is in effect,
        // otherwise the same colour as the buttons beside it
        .foregroundStyle(library.isSearching ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
        .help(library.birdingEnabled ? "按鸟名、科属、拍摄日期等搜索（⌘F）" : "按拍摄日期、相机、焦距、ISO 搜索（⌘F）")
        .keyboardShortcut("f", modifiers: .command)
        .popover(isPresented: $library.isSearchPresented, arrowEdge: .bottom) {
            SearchPopover(library: library)
        }
    }
}

/// 搜索面板：上面切换类别，中间选条件，下面是已选的条件；不同类之间「且」，同类之间「或」
/// The search popover: the kind on top, conditions in the middle and the chosen ones below; different kinds are
/// AND-ed, the same kind OR-ed.
private struct SearchPopover: View {
    let library: LibraryModel
    @State private var mode: LibraryModel.SearchMode
    @State private var rank = TaxonRank.family
    @State private var query = ""
    /// 面板里已选、还没生效的条件 / Conditions chosen in the popover, not applied yet.
    @State private var draft: [SearchToken] = []
    /// 日历上选的区间（yyyyMMdd）/ The span picked in the calendar (yyyyMMdd).
    @State private var start: Int?
    @State private var end: Int?

    /// 照片模式下直接打开日期 / Photos mode opens straight on dates.
    init(library: LibraryModel) {
        self.library = library
        _mode = State(initialValue: library.birdingEnabled ? .species : .date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 观鸟模式是鸟类条件和日期，照片模式是日期和拍摄参数 / Birding: bird kinds and dates; Photos: dates and
            // shooting details
            Picker("类别", selection: $mode) {
                ForEach(modes, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            content
                .frame(height: 300)
            Divider()
            chosen
            HStack {
                Button("清除全部") { draft = [] }
                    .disabled(draft.isEmpty)
                Spacer()
                Button("取消") { library.isSearchPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("搜索") {
                    library.applySearch(draft)
                    library.isSearchPresented = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 520)
        .onAppear {
            draft = library.photoFilter.tokens
        }
        .onChange(of: mode) { query = "" }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .species:
            VStack(spacing: 8) {
                TextField("中文名、拼音或首字母、英文名", text: $query)
                    .textFieldStyle(.roundedBorder)
                optionList(library.searchOptions(.species, matching: query))
            }
        case .taxon:
            VStack(spacing: 8) {
                HStack {
                    Picker("级别", selection: $rank) {
                        ForEach(TaxonRank.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    TextField("中文或拼音，如 lk（鹭科）", text: $query)
                        .textFieldStyle(.roundedBorder)
                }
                optionList(library.searchOptions(.taxon, rank: rank, matching: query))
            }
        case .date:
            dateContent
        case .iucn:
            optionList(library.searchOptions(.iucn))
        case .rarity:
            optionList(library.searchOptions(.rarity))
        case .camera:
            VStack(spacing: 8) {
                TextField("相机型号", text: $query)
                    .textFieldStyle(.roundedBorder)
                optionList(library.searchOptions(.camera, matching: query))
            }
        case .focalLength:
            optionList(library.searchOptions(.focalLength))
        case .iso:
            optionList(library.searchOptions(.iso))
        }
    }

    private var modes: [LibraryModel.SearchMode] {
        LibraryModel.SearchMode.allCases.filter { $0.isOffered(birding: library.birdingEnabled) }
    }

    /// 可多选的条件列表，右侧是照片数 / A multi-select list of conditions with photo counts on the right.
    private func optionList(_ options: [LibraryModel.SearchOption]) -> some View {
        List(options) { option in
            Toggle(isOn: Binding(get: { draft.contains(option.token) }, set: { toggle(option.token, on: $0) })) {
                HStack {
                    Text(option.token.title)
                    Spacer()
                    Text(option.count, format: .number).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .toggleStyle(.checkbox)
        }
        .listStyle(.bordered)
        .alternatingRowBackgrounds()
        .overlay {
            if options.isEmpty {
                Text(emptyText).foregroundStyle(.secondary)
            }
        }
    }

    private var dateContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            RangeCalendar(start: $start, end: $end, photoDays: library.photoDays,
                          initialDay: library.captureDateBounds.flatMap { DateSpan.value($0.last) })
            HStack {
                if let span {
                    Text(span.title).monospacedDigit()
                    Text("\(library.photoCount(in: span)) 张照片").foregroundStyle(.secondary)
                } else {
                    Text("点开始日，再点结束日；带点的日子有照片").foregroundStyle(.secondary)
                }
                Spacer()
                Button("添加这段日期") {
                    if let span { toggle(.date(span), on: true) }
                }
                .disabled(span.map { draft.contains(.date($0)) } ?? true)
            }
        }
    }

    /// 已选的条件，点 ⓧ 去掉 / The chosen conditions; ⓧ removes one.
    private var chosen: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                if draft.isEmpty {
                    Text("还没有选择条件，点「搜索」显示全部照片").foregroundStyle(.secondary)
                }
                ForEach(draft) { token in
                    TokenChip(token: token) { toggle(token, on: false) }
                }
            }
        }
        .scrollIndicators(.never)
        .frame(height: 26)
    }

    private var emptyText: LocalizedStringKey {
        if !query.isEmpty { return "没有找到" }
        return mode.isOffered(birding: false) ? "当前视图里的照片没有这项拍摄信息" : "当前视图里没有已识别鸟种的照片"
    }

    /// 只点了一天时就是那一天 / A single clicked day is a one-day span.
    private var span: DateSpan? {
        start.flatMap { DateSpan(start: $0, end: end ?? $0) }
    }

    private func toggle(_ token: SearchToken, on: Bool) {
        if on {
            if !draft.contains(token) { draft.append(token) }
        } else {
            draft.removeAll { $0 == token }
        }
    }
}

/// 网格上方的筛选条：列出正在生效的条件，可以逐个去掉或全部清除
/// The filter bar above the grid: the conditions in effect, removable one by one or all at once.
struct SearchFilterBar: View {
    let library: LibraryModel

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(library.photoFilter.tokens) { token in
                        TokenChip(token: token) { library.removeSearchToken(token) }
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            Button("编辑…") { library.openSearch() }
            Button("清除") { library.clearSearch() }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// 一个条件的小标签，带去掉按钮 / A small tag for one condition, with a remove button.
private struct TokenChip: View {
    let token: SearchToken
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: token.systemImage).foregroundStyle(.secondary)
            Text(token.title).lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("去掉 \(token.title)")
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(.quaternary, in: Capsule())
        .help(token.kindTitle)
    }
}

private extension LibraryModel.SearchMode {
    var title: String {
        switch self {
        case .species: String(localized: "鸟名")
        case .taxon: String(localized: "目科属")
        case .date: String(localized: "拍摄日期")
        case .iucn: String(localized: "IUCN 等级")
        case .rarity: String(localized: "罕见度")
        case .camera: String(localized: "相机")
        case .focalLength: String(localized: "焦距")
        case .iso: "ISO"
        }
    }
}

private extension TaxonRank {
    var title: String {
        switch self {
        case .order: String(localized: "目")
        case .family: String(localized: "科")
        case .genus: String(localized: "属")
        }
    }
}
