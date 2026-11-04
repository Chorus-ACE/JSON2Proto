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
    func testCanvasBonusesJoinByRarityAndPreserveAbsence() throws {
        let canvases = data(#"[{"cardRarityType":"rarity_4","power1BonusFixed":0,"power2BonusFixed":20,"power3BonusFixed":30},{"cardRarityType":"rarity_3","power1BonusFixed":999,"power2BonusFixed":999,"power3BonusFixed":999}]"#)
        let card = try XCTUnwrap(convertCardArray(data: cards, rarities: rarity, lessons: lessons, episodes: episodes, canvases: canvases).first)
        XCTAssertTrue(card.statRules.hasMysekaiCanvasBonus)
        XCTAssertTrue(card.statRules.mysekaiCanvasBonus.hasPerformance)
        XCTAssertEqual(card.statRules.mysekaiCanvasBonus.performance, 0)
        XCTAssertEqual(card.statRules.mysekaiCanvasBonus.stamina, 20)
        XCTAssertEqual(card.statRules.mysekaiCanvasBonus.technique, 30)
        let withoutCanvas = try XCTUnwrap(convertCardArray(data: cards, rarities: rarity, lessons: lessons, episodes: episodes).first)
        XCTAssertFalse(withoutCanvas.statRules.hasMysekaiCanvasBonus)
        XCTAssertThrowsError(try convertCardArray(data: cards, rarities: rarity, lessons: lessons, episodes: episodes, canvases: data(#"[{"cardRarityType":"rarity_4","power1BonusFixed":500}]"#)))
        XCTAssertThrowsError(try convertCardArray(data: cards, rarities: rarity, lessons: lessons, episodes: episodes, canvases: data("{}")))
    }

    func testSharedPowerPreservesRegionalContentAndExclusiveCards() throws {
        let jp = _Card.with {
            $0.id = 7; $0.name = "JP"; $0.releaseAt = 100; $0.skillID = 1; $0.assetbundleName = "jp_asset"
            $0.cardParameters = [.with { $0.type = "param1"; $0.level = 1; $0.power = 100 }]
            $0.specialTrainingPower1BonusFixed = 10
            $0.specialTrainingPower2BonusFixed = 20
            $0.specialTrainingPower3BonusFixed = 30
            $0.statRules = .with {
                $0.normalMaxLevel = 50; $0.trainedMaxLevel = 60
                $0.mysekaiCanvasBonus = .with { $0.performance = 500; $0.stamina = 500; $0.technique = 500 }
            }
        }
        let en = _Card.with {
            $0.id = 7; $0.name = "EN"; $0.releaseAt = 200; $0.skillID = 2; $0.assetbundleName = "en_asset"
            $0.cardParameters = [.with { $0.type = "param1"; $0.level = 1; $0.power = 90 }]
            $0.statRules = .with { $0.normalMaxLevel = 40 }
        }
        var exclusive = en
        exclusive.id = 99
        let source = _CardList.with {
            $0.jp = [jp]; $0.en = [en, exclusive]; $0.tc = [en]; $0.cn = [en]; $0.kr = [en]
        }
        let result = normalizeCardPower(source)
        let decoded = try _CardList(serializedBytes: result.serializedData())
        for row in [decoded.jp[0], decoded.en[0], decoded.tc[0], decoded.cn[0], decoded.kr[0]] {
            XCTAssertEqual(row.statRules, jp.statRules)
            XCTAssertEqual(row.cardParameters, jp.cardParameters)
            XCTAssertEqual(row.specialTrainingPower1BonusFixed, 10)
            XCTAssertEqual(row.specialTrainingPower2BonusFixed, 20)
            XCTAssertEqual(row.specialTrainingPower3BonusFixed, 30)
        }
        XCTAssertEqual(decoded.en[0].name, "EN")
        XCTAssertEqual(decoded.en[0].releaseAt, 200)
        XCTAssertEqual(decoded.en[0].skillID, 2)
        XCTAssertEqual(decoded.en[0].assetbundleName, "en_asset")
        XCTAssertEqual(decoded.en[1], exclusive)
        XCTAssertEqual(normalizeCardPower(result), result)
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
