import Foundation
import SwiftyJSON
import SwiftProtobuf

/// Pre-index regional tables once, rather than scanning them for every card.
struct CardRuleSource {
    let rarities: [String: JSON]
    let lessons: [String: [JSON]]
    let episodes: [Int: [JSON]]
    let canvases: [String: JSON]

    init(rarities: Data, lessons: Data, episodes: Data, canvases: Data) throws {
        let rarityRows = try jsonRows(rarities, table: "cardRarities")
        var indexed: [String: JSON] = [:]
        for row in rarityRows {
            guard let key = row["cardRarityType"].string, indexed.updateValue(row, forKey: key) == nil else {
                throw ConversionError.invalidRecord("cardRarities", 0, "Missing or duplicate rarity")
            }
        }
        var canvasRows: [String: JSON] = [:]
        for row in try jsonRows(canvases, table: "cardMysekaiCanvasBonuses") {
            guard let key = row["cardRarityType"].string, canvasRows.updateValue(row, forKey: key) == nil else {
                throw ConversionError.invalidRecord("cardMysekaiCanvasBonuses", 0, "Missing or duplicate rarity")
            }
        }
        self.canvases = canvasRows
        self.rarities = indexed
        self.lessons = Dictionary(grouping: try jsonRows(lessons, table: "masterLessons")) { $0["cardRarityType"].stringValue }
        self.episodes = Dictionary(grouping: try jsonRows(episodes, table: "cardEpisodes")) { $0["cardId"].intValue }
    }

    func rules(for card: JSON) throws -> _CardStatRules {
        let id = card["id"].intValue
        func invalid(_ detail: String) -> ConversionError { .invalidRecord("card stat rules", id, detail) }
        guard let type = card["cardRarityType"].string, let rarity = rarities[type],
              let maximum = rarity["maxLevel"].int32, maximum > 0 else { throw invalid("Missing rarity or maxLevel") }
        func bonus(_ row: JSON) throws -> _CardFixedBonus {
            guard let p1 = row["power1BonusFixed"].int32, let p2 = row["power2BonusFixed"].int32,
                  let p3 = row["power3BonusFixed"].int32 else { throw invalid("Incomplete fixed bonus") }
            return .with { $0.performance = p1; $0.stamina = p2; $0.technique = p3 }
        }
        var result = _CardStatRules()
        result.normalMaxLevel = maximum
        if let canvas = canvases[type] { result.mysekaiCanvasBonus = try bonus(canvas) }
        if rarity["trainingMaxLevel"].exists() {
            guard let maximum = rarity["trainingMaxLevel"].int32, maximum > 0 else { throw invalid("Invalid trainingMaxLevel") }
            result.trainedMaxLevel = maximum
        }
        var ranks = Set<Int32>()
        result.masterBonuses = try (lessons[type] ?? []).map { row in
            guard let rank = row["masterRank"].int32, rank >= 0, ranks.insert(rank).inserted else { throw invalid("Invalid or duplicate master rank") }
            var entry = _CardMasterBonus(); entry.rank = rank; entry.bonus = try bonus(row); return entry
        }.sorted { $0.rank < $1.rank }
        var sequences = Set<Int32>()
        result.episodeBonuses = try (episodes[id] ?? []).sorted {
            (cardEpisodeOrder($0) ?? 0) < (cardEpisodeOrder($1) ?? 0)
        }.map { row in
            guard let episodeID = row["id"].int32, let sequence = cardEpisodeOrder(row),
                  sequences.insert(sequence).inserted else { throw invalid("Missing episode ID or unknown/duplicate episode order") }
            var entry = _CardEpisodeBonus(); entry.episodeID = episodeID
            if let sequence = row["seq"].int32 { entry.sequence = sequence }
            if let type = row["cardEpisodePartType"].string { entry.partType = type }
            entry.bonus = try bonus(row); return entry
        }
        return result
    }
}

/// Use a single power configuration for each card, regardless of regional feature rollout.
/// Prefer JP, then the first available record in a fixed order for regional exclusives.
/// Only power fields are shared; names, releases, skills and assets stay regional.
func normalizeCardPower(_ source: _CardList) -> _CardList {
    var canonical: [Int32: _Card] = [:]
    for card in source.jp + source.en + source.tc + source.cn + source.kr {
        if canonical[card.id] == nil { canonical[card.id] = card }
    }
    func normalize(_ cards: [_Card]) -> [_Card] {
        cards.map { card in
            guard let shared = canonical[card.id] else { return card }
            var card = card
            card.cardParameters = shared.cardParameters
            card.specialTrainingPower1BonusFixed = shared.specialTrainingPower1BonusFixed
            card.specialTrainingPower2BonusFixed = shared.specialTrainingPower2BonusFixed
            card.specialTrainingPower3BonusFixed = shared.specialTrainingPower3BonusFixed
            if shared.hasStatRules { card.statRules = shared.statRules } else { card.clearStatRules() }
            return card
        }
    }
    var result = source
    result.jp = normalize(source.jp)
    result.en = normalize(source.en)
    result.tc = normalize(source.tc)
    result.cn = normalize(source.cn)
    result.kr = normalize(source.kr)
    return result
}

func cardEpisodeOrder(_ row: JSON) -> Int32? {
    if let sequence = row["seq"].int32 { return sequence }
    switch row["cardEpisodePartType"].string {
    case "first_part": return 1
    case "second_part": return 2
    default: return nil
    }
}
