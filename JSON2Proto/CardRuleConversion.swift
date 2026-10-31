import Foundation
import SwiftyJSON
import SwiftProtobuf

/// Pre-index regional tables once, rather than scanning them for every card.
struct CardRuleSource {
    let rarities: [String: JSON]
    let lessons: [String: [JSON]]
    let episodes: [Int: [JSON]]

    init(rarities: Data, lessons: Data, episodes: Data) throws {
        let rarityRows = try jsonRows(rarities, table: "cardRarities")
        var indexed: [String: JSON] = [:]
        for row in rarityRows {
            guard let key = row["cardRarityType"].string, indexed.updateValue(row, forKey: key) == nil else {
                throw ConversionError.invalidRecord("cardRarities", 0, "Missing or duplicate rarity")
            }
        }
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
        let partOrder: [String: Int32] = ["first_part": 1, "second_part": 2]
        func order(_ row: JSON) -> Int32? { row["seq"].int32 ?? partOrder[row["cardEpisodePartType"].stringValue] }
        result.episodeBonuses = try (episodes[id] ?? []).sorted {
            (order($0) ?? 0) < (order($1) ?? 0)
        }.map { row in
            guard let episodeID = row["id"].int32, let sequence = order(row),
                  sequences.insert(sequence).inserted else { throw invalid("Missing episode ID or unknown/duplicate episode order") }
            var entry = _CardEpisodeBonus(); entry.episodeID = episodeID
            if let sequence = row["seq"].int32 { entry.sequence = sequence }
            if let type = row["cardEpisodePartType"].string { entry.partType = type }
            entry.bonus = try bonus(row); return entry
        }
        return result
    }
}
