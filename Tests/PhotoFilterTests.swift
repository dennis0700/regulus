import Foundation
import Testing
@testable import RegulusCore

private let pondHeron = SpeciesInfo(zh: "池鹭", en: "Chinese Pond Heron", sci: "Ardeola bacchus", inChina: true,
                                    order: "鹈形目", family: "鹭科", genus: "池鹭属", iucn: "LC", rarity: 11.6)
private let egret = SpeciesInfo(zh: "白鹭", en: "Little Egret", sci: "Egretta garzetta", inChina: true,
                                order: "鹈形目", family: "鹭科", genus: "白鹭属", iucn: "LC", rarity: 3)
private let spoonbill = SpeciesInfo(zh: "勺嘴鹬", en: "Spoon-billed Sandpiper", sci: "Calidris pygmaea", inChina: true,
                                    order: "鸻形目", family: "鹬科", genus: "滨鹬属", iucn: "CR", rarity: 80)

private func photo(_ name: String, _ info: SpeciesInfo?, _ y: Int, _ m: Int, _ d: Int) -> PhotoFacts {
    PhotoFacts(name: name, title: info?.zh, info: info, day: DateComponents(year: y, month: m, day: d))
}

private let photos = [
    photo("DSC_0001", pondHeron, 2026, 10, 24),
    photo("DSC_0002", egret, 2026, 10, 25),
    photo("DSC_0003", spoonbill, 2026, 11, 2),
    photo("DSC_0004", nil, 2025, 10, 24),
]

private func names(_ filter: PhotoFilter) -> [String] {
    photos.filter(filter.matches).map(\.name)
}

@Test func dateSpansParseDaysMonthsYearsAndRanges() {
    #expect(DateSpan("2026-10-24") == DateSpan(start: 20261024, end: 20261024))
    #expect(DateSpan("20261024") == DateSpan(start: 20261024, end: 20261024))
    #expect(DateSpan("2026年10月24日") == DateSpan(start: 20261024, end: 20261024))
    #expect(DateSpan("2026.2") == DateSpan(start: 20260201, end: 20260228))
    #expect(DateSpan("2024/02") == DateSpan(start: 20240201, end: 20240229))
    #expect(DateSpan("2026") == DateSpan(start: 20260101, end: 20261231))
    #expect(DateSpan("2026-10-25 ~ 2026-10") == DateSpan(start: 20261001, end: 20261031))
    #expect(DateSpan("2026-11 至 2026-10-20") == DateSpan(start: 20261020, end: 20261130))
    for invalid in ["", "池鹭", "2026-13", "2026-02-30", "1800", "12345", "2026-10-24-1"] {
        #expect(DateSpan(invalid) == nil, "\(invalid)")
    }
}

@Test func dateSpanTitlesCollapseWholeMonthsAndYears() {
    #expect(DateSpan("2026-10-24")?.title == "2026-10-24")
    #expect(DateSpan("2026-10")?.title == "2026-10")
    #expect(DateSpan("2026")?.title == "2026")
    #expect(DateSpan("2026-10-01~2026-10-24")?.title == "2026-10-01 ~ 2026-10-24")
}

@Test func tokensOfOneKindAreOrAndKindsAreAnd() {
    #expect(names(PhotoFilter(tokens: [.taxon(.family, "鹭科")])) == ["DSC_0001", "DSC_0002"])
    #expect(names(PhotoFilter(tokens: [.species("池鹭"), .species("勺嘴鹬")])) == ["DSC_0001", "DSC_0003"])
    // 鸟种与目科属同属一类 / species and taxa are one kind
    #expect(names(PhotoFilter(tokens: [.species("勺嘴鹬"), .taxon(.genus, "白鹭属")])) == ["DSC_0002", "DSC_0003"])
    #expect(names(PhotoFilter(tokens: [.taxon(.family, "鹭科"), .date(DateSpan("2026-10-25")!)])) == ["DSC_0002"])
    #expect(names(PhotoFilter(tokens: [.date(DateSpan("2025")!), .date(DateSpan("2026-11")!)])) == ["DSC_0003", "DSC_0004"])
    #expect(names(PhotoFilter(tokens: [.iucn("CR")])) == ["DSC_0003"])
    #expect(names(PhotoFilter(tokens: [.rarity("常见"), .rarity("能见")])) == ["DSC_0001", "DSC_0002"])
    #expect(names(PhotoFilter(tokens: [.iucn("LC"), .rarity("能见")])) == ["DSC_0001"])
    #expect(names(PhotoFilter()).count == 4)
}

@Test func freeTextMatchesNamesTaxonomyAndDates() {
    #expect(names(PhotoFilter(text: "egret")) == ["DSC_0002"])
    #expect(names(PhotoFilter(text: "鹬")) == ["DSC_0003"])
    #expect(names(PhotoFilter(text: "0004")) == ["DSC_0004"])
    #expect(names(PhotoFilter(text: "2026-10")) == ["DSC_0001", "DSC_0002"])
    #expect(names(PhotoFilter(text: "cl", textSpecies: ["池鹭"])) == ["DSC_0001"])
    // 文字与标签同时生效 / text and tokens apply together
    #expect(names(PhotoFilter(tokens: [.taxon(.family, "鹭科")], text: "little")) == ["DSC_0002"])
}

@Test func pinyinMatchesNamesFromAnyCharacter() {
    #expect(SpeciesSearch.pinyinMatches("lk", name: "鹭科"))
    #expect(SpeciesSearch.pinyinMatches("luke", name: "鹭科"))
    #expect(SpeciesSearch.pinyinMatches("ke", name: "鹭科"))
    #expect(!SpeciesSearch.pinyinMatches("yk", name: "鹭科"))
    #expect(!SpeciesSearch.pinyinMatches("鹭", name: "鹭科"))
}

@Test func dateSpanBetweenTwoDaysIgnoresOrder() {
    let early = DateComponents(year: 2026, month: 10, day: 1), late = DateComponents(year: 2026, month: 10, day: 24)
    #expect(DateSpan(from: late, to: early) == DateSpan(start: 20261001, end: 20261024))
    #expect(DateSpan(from: early, to: early)?.title == "2026-10-01")
    #expect(DateSpan(from: DateComponents(year: 2026, month: 10), to: late) == nil)
}

@Test func dateSpanFromDayNumbersRejectsInvalidDays() {
    #expect(DateSpan(start: 20261024, end: 20261001) == DateSpan("2026-10-01 ~ 2026-10-24"))
    #expect(DateSpan(start: 20260230, end: 20260301) == nil)
}
