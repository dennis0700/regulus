import RegulusCore
import SwiftUI

/// 选日期区间的日历：并排显示相邻两个月，先点开始日、再点结束日（点在开始日之前会对调）；选好后再点就重新开始。
/// 选结束日时，鼠标悬停处到开始日之间预先高亮；有照片的日子下面有个小点
/// A calendar for picking a date span: two adjacent months side by side; click the start day, then the end day
/// (clicking before the start swaps them); another click starts over. While picking the end, the days up to the
/// hovered one are highlighted; days with photos have a small dot.
struct RangeCalendar: View {
    /// yyyyMMdd；end 为 nil 时只选了一天 / yyyyMMdd; a nil end means only one day is picked.
    @Binding var start: Int?
    @Binding var end: Int?
    /// 有照片的日子（yyyyMMdd）/ Days with photos (yyyyMMdd).
    let photoDays: Set<Int>
    /// 左边那个月的第一天 / The first day of the left month.
    @State private var month: Date
    @State private var hovered: Int?

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }()

    /// initialDay 所在的月显示在右边，方便往前选 / The month of initialDay shows on the right, so earlier days are in
    /// view.
    init(start: Binding<Int?>, end: Binding<Int?>, photoDays: Set<Int>, initialDay: Int?) {
        _start = start
        _end = end
        self.photoDays = photoDays
        let day = initialDay.flatMap(Self.date) ?? Date()
        let first = Self.calendar.date(from: Self.calendar.dateComponents([.year, .month], from: day)) ?? day
        _month = State(initialValue: Self.calendar.date(byAdding: .month, value: -1, to: first) ?? first)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            monthView(month, leading: true)
            monthView(Self.calendar.date(byAdding: .month, value: 1, to: month) ?? month, leading: false)
        }
        .onHover { if !$0 { hovered = nil } }
    }

    private func monthView(_ first: Date, leading: Bool) -> some View {
        VStack(spacing: 6) {
            HStack {
                if leading { stepButton(-1, systemImage: "chevron.left", help: "上个月") }
                Spacer()
                Text(first.formatted(.dateTime.year().month(.wide))).font(.headline)
                Spacer()
                if !leading { stepButton(1, systemImage: "chevron.right", help: "下个月") }
            }
            .frame(height: 22)
            Grid(horizontalSpacing: 0, verticalSpacing: 2) {
                GridRow {
                    // 英文的单字母星期有重复（S、T），按位置区分 / English one-letter weekdays repeat (S, T), so key by position
                    ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol).font(.caption).foregroundStyle(.secondary).frame(width: 32, height: 18)
                    }
                }
                ForEach(weeks(of: first), id: \.self) { week in
                    GridRow {
                        ForEach(0..<7, id: \.self) { index in
                            if let day = week[index] { dayCell(day) } else { Color.clear.frame(width: 32, height: 28) }
                        }
                    }
                }
            }
        }
        .frame(width: 224)
    }

    private func stepButton(_ delta: Int, systemImage: String, help: LocalizedStringKey) -> some View {
        Button {
            month = Self.calendar.date(byAdding: .month, value: delta, to: month) ?? month
        } label: {
            Image(systemName: systemImage)
        }
        .buttonStyle(.borderless)
        .help(help)
    }

    private func dayCell(_ day: Int) -> some View {
        let range = highlightedRange
        let isEnd = day == range?.lowerBound || day == range?.upperBound
        let inRange = range?.contains(day) ?? false
        return Button { pick(day) } label: {
            VStack(spacing: 1) {
                Text("\(day % 100)").monospacedDigit()
                Circle().frame(width: 4, height: 4).opacity(photoDays.contains(day) ? 1 : 0)
            }
            .foregroundStyle(isEnd ? Color.white : day == Self.today ? Color.accentColor : Color.primary)
            .frame(width: 32, height: 28)
            .background {
                // 区间连成一条，两端是实心圆角 / the span is one band, with solid rounded ends
                if isEnd {
                    RoundedRectangle(cornerRadius: 6).fill(Color.accentColor)
                } else if inRange {
                    Rectangle().fill(Color.accentColor.opacity(0.18))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { hovered = day } }
        .accessibilityLabel(Self.date(day).map { $0.formatted(date: .long, time: .omitted) } ?? "")
        .accessibilityAddTraits(inRange ? .isSelected : [])
    }

    /// 选好了是选中的区间；只点了开始日时是它到悬停处 / The picked span, or from the start day to the hovered one
    /// while picking the end.
    private var highlightedRange: ClosedRange<Int>? {
        guard let start else { return nil }
        let other = end ?? hovered ?? start
        return min(start, other)...max(start, other)
    }

    private func pick(_ day: Int) {
        if let start, end == nil {
            self.start = min(start, day)
            end = max(start, day)
        } else {
            start = day
            end = nil
        }
    }

    /// 一个月按周排，不属于这个月的位置为 nil / The month laid out by week; slots outside the month are nil.
    private func weeks(of first: Date) -> [[Int?]] {
        let calendar = Self.calendar
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let base = calendar.component(.year, from: first) * 10000 + calendar.component(.month, from: first) * 100
        let slots: [Int?] = Array(repeating: nil, count: offset) + (1...count).map { base + $0 }
        let padded = slots + Array(repeating: nil, count: (7 - slots.count % 7) % 7)
        return stride(from: 0, to: padded.count, by: 7).map { Array(padded[$0..<$0 + 7]) }
    }

    private var weekdaySymbols: [String] {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let first = Self.calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private static var today: Int {
        DateSpan.value(calendar.dateComponents([.year, .month, .day], from: Date())) ?? 0
    }

    static func date(_ day: Int) -> Date? {
        calendar.date(from: DateComponents(year: day / 10000, month: day / 100 % 100, day: day % 100))
    }
}
