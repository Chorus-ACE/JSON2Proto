import Foundation
import XCTest
import SwiftProtobuf
@testable import JSON2Proto

final class CardRuleConversionTests: XCTestCase {
    private func data(_ value: String) -> Data { Data(value.utf8) }
    private let cards = Data(#"[{"id":7,"cardRarityType":"rarity_4"}]"#.utf8)
    private let rarity = Data(#"[{"cardRarityType":"rarity_4","maxLevel":50,"trainingMaxLevel":60}]"#.utf8)
    private let lessons = Data(#"[{"cardRarityType":"rarity_4","masterRank":1,"power1BonusFixed":0,"power2BonusFixed":10,"power3BonusFixed":20}]"#.utf8)
    private let episodes = Data(#"[{"id":2,"cardId":7,"seq":2,"power1BonusFixed":200,"power2BonusFixed":200,"power3BonusFixed":200},{"id":1,"cardId":7,"seq":1,"power1BonusFixed":100,"power2BonusFixed":100,"power3BonusFixed":100},{"id":3,"cardId":8,"seq":1,"power1BonusFixed":999,"power2BonusFixed":999,"power3BonusFixed":999}]"#.utf8)

    func testJoinedRulesPreserveZeroAndSortEpisodesBySequence() throws {
        let converted = try XCTUnwrap(convertCardArray(data: cards, rarities: rarity, lessons: lessons, episodes: episodes).first)
        let card = try _Card(serializedBytes: converted.serializedData())
        XCTAssertTrue(card.hasStatRules)
        XCTAssertEqual(card.statRules.normalMaxLevel, 50)
        XCTAssertEqual(card.statRules.trainedMaxLevel, 60)
        XCTAssertTrue(card.statRules.masterBonuses[0].bonus.hasPerformance)
        XCTAssertEqual(card.statRules.masterBonuses[0].bonus.performance, 0)
        XCTAssertEqual(card.statRules.masterBonuses[0].bonus.stamina, 10)
        XCTAssertEqual(card.statRules.masterBonuses[0].bonus.technique, 20)
        XCTAssertEqual(card.statRules.episodeBonuses.map(\.episodeID), [1, 2])
    }
    func testCompactRegionalEpisodesUsePartTypeWithoutInventingSequence() throws {
        let compact = data(#"[{"id":2,"cardId":7,"cardEpisodePartType":"second_part","power1BonusFixed":200,"power2BonusFixed":200,"power3BonusFixed":200},{"id":1,"cardId":7,"cardEpisodePartType":"first_part","power1BonusFixed":100,"power2BonusFixed":100,"power3BonusFixed":100}]"#)
        let card = try XCTUnwrap(convertCardArray(data: cards, rarities: rarity, lessons: lessons, episodes: compact).first)
        XCTAssertEqual(card.statRules.episodeBonuses.map(\.episodeID), [1, 2])
        XCTAssertFalse(card.statRules.episodeBonuses[0].hasSequence)
        XCTAssertEqual(card.statRules.episodeBonuses[0].partType, "first_part")
    }
    func testEmptyBonusesAndInvalidSources() throws {
        let noBonuses = try XCTUnwrap(convertCardArray(data: cards, rarities: rarity, lessons: data("[]"), episodes: data("[]")).first)
        XCTAssertTrue(noBonuses.hasStatRules)
        XCTAssertTrue(noBonuses.statRules.episodeBonuses.isEmpty)
        XCTAssertThrowsError(try convertCardArray(data: cards, rarities: data("[]"), lessons: lessons, episodes: episodes))
        XCTAssertThrowsError(try convertCardArray(data: cards, rarities: rarity, lessons: data(#"[{"cardRarityType":"rarity_4","masterRank":1,"power1BonusFixed":0}]"#), episodes: episodes))
    }
    func testFullRegionalCardRulesWhenFixturesAreProvided() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SEKAI_CARD_RULE_FIXTURES"] else { throw XCTSkip("Full upstream fixtures are optional") }
        let root = URL(filePath: folder)
        let output = root.appending(path: "generated/card.proto")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await convertCardList(to: output, source: MasterDataSource(inputFolder: root))
        let list = try _CardList(serializedBytes: Data(contentsOf: output))
        for rows in [list.jp, list.en, list.tc, list.cn, list.kr] {
            XCTAssertFalse(rows.isEmpty)
            XCTAssertTrue(rows.allSatisfy { $0.hasStatRules && $0.statRules.hasNormalMaxLevel })
        }
    }
}
