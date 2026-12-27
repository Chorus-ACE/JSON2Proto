import Foundation
import SwiftyJSON
import SwiftProtobuf

extension _SongList: RegionalList {}
extension _VocalistList: RegionalList {}
extension _StickerList: RegionalList {}
extension _ComicList: RegionalList {}
extension _FixtureList: RegionalList {}
extension _SkillList: RegionalList {}
extension _ReleaseConditionList: RegionalList {}
extension _EpisodeList: RegionalList {}
extension _Character2DList: RegionalList {}

func convertRows<Message: SwiftProtobuf.Message>(_ data: Data, table: String, as: Message.Type) throws -> [Message] {
    let rows = try jsonRows(data, table: table)
    _ = try indexed(rows, key: "id", table: table)
    return try rows.map { try decode($0, as: Message.self) }
}

func convertFixtureArray(fixtures: Data, genres: Data, subgenres: Data, blueprints: Data, costs: Data, materials: Data, dialogueRules: Data = Data("[]".utf8), fixtureGroups: Data = Data("[]".utf8), tweetGroups: Data = Data("[]".utf8), tweets: Data = Data("[]".utf8), characterUnits: Data = Data("[]".utf8)) throws -> [_Fixture] {
    let rows = try jsonRows(fixtures, table: "mysekaiFixtures")
    _ = try indexed(rows, key: "id", table: "mysekaiFixtures")
    let genres = try indexed(jsonRows(genres, table: "mysekaiFixtureMainGenres"), key: "id", table: "mysekaiFixtureMainGenres")
    let subgenres = try indexed(jsonRows(subgenres, table: "mysekaiFixtureSubGenres"), key: "id", table: "mysekaiFixtureSubGenres")
    let blueprintRows = try jsonRows(blueprints, table: "mysekaiBlueprints")
    _ = try indexed(blueprintRows, key: "id", table: "mysekaiBlueprints")
    let grouped = Dictionary(grouping: blueprintRows.filter { $0["mysekaiCraftType"].string == "mysekai_fixture" }) { $0["craftTargetId"].intValue }
    let costs = try Dictionary(grouping: jsonRows(costs, table: "mysekaiBlueprintMysekaiMaterialCosts")) { $0["mysekaiBlueprintId"].intValue }
    let materials = try indexed(jsonRows(materials, table: "mysekaiMaterials"), key: "id", table: "mysekaiMaterials")
    let rules = try jsonRows(dialogueRules, table: "mysekaiCharacterTalkFixtureCommons")
    let fixtureGroups = try Dictionary(grouping: jsonRows(fixtureGroups, table: "mysekaiCharacterTalkFixtureCommonMysekaiFixtureGroups")) { $0["groupId"].intValue }
    let tweetGroups = try Dictionary(grouping: jsonRows(tweetGroups, table: "mysekaiCharacterTalkFixtureCommonTweetGroups")) { $0["groupId"].intValue }
    let tweets = try indexed(jsonRows(tweets, table: "mysekaiCharacterTalkTweets"), key: "id", table: "mysekaiCharacterTalkTweets")
    let characterUnits = try indexed(jsonRows(characterUnits, table: "gameCharacterUnits"), key: "id", table: "gameCharacterUnits")
    var dialogues: [Int: [_FixtureDialogue]] = [:]
    for rule in rules {
        let entries: [_FixtureDialogue] = try (tweetGroups[rule["mysekaiCharacterTalkFixtureCommonTweetGroupId"].intValue] ?? []).map { entry in
            let id = entry["mysekaiCharacterTalkTweetId"].intValue
            guard let tweet = tweets[id], let text = tweet["text"].string else {
                throw ConversionError.invalidRecord("fixture dialogues", id, "Missing tweet text")
            }
            var dialogue = try decode(tweet, as: _FixtureDialogue.self)
            dialogue.gameCharacterUnitID = rule["gameCharacterUnitId"].int32Value
            if let unit = characterUnits[Int(dialogue.gameCharacterUnitID)] {
                if let id = unit["gameCharacterId"].int32 { dialogue.characterID = id }
                if let name = unit["unit"].string { dialogue.unit = name }
            }
            dialogue.reactionType = rule["mysekaiCharacterTalkFixtureCommonType"].stringValue
            dialogue.text = text
            return dialogue
        }
        for entry in fixtureGroups[rule["mysekaiCharacterTalkFixtureCommonMysekaiFixtureGroupId"].intValue] ?? [] {
            dialogues[entry["mysekaiFixtureId"].intValue, default: []].append(contentsOf: entries)
        }
    }
    return try rows.map { row in
        var result = try decode(row, as: _Fixture.self)
        result.dialogues = dialogues[result.id.int] ?? []
        if let id = row["mysekaiFixtureMainGenreId"].int, let name = genres[id]?["name"].string { result.mainGenre = name }
        if let id = row["mysekaiFixtureSubGenreId"].int, let name = subgenres[id]?["name"].string { result.subGenre = name }
        result.blueprints = try (grouped[result.id.int] ?? []).map { blueprint in
            var result = try decode(blueprint, as: _FixtureBlueprint.self)
            result.materials = try (costs[result.id.int] ?? []).map { cost in
                guard let id = cost["mysekaiMaterialId"].int, let quantity = cost["quantity"].int32 else {
                    throw ConversionError.invalidRecord("fixture materials", result.id.int, "Missing material or quantity")
                }
                return .with {
                    $0.id = Int32(id); $0.quantity = quantity
                    if let name = materials[id]?["name"].string { $0.name = name }
                    if let value = materials[id]?["iconAssetbundleName"].string { $0.assetbundleName = value }
                    if let value = cost["seq"].int32 { $0.seq = value }
                }
            }
            return result
        }
        return result
    }
}

private extension Int32 { var int: Int { Int(self) } }

func songFocusByID(focus: [Int: EventFocus], musics: Data) throws -> [Int: EventFocus] {
    var candidates: [Int: Set<EventFocus>] = [:]
    for row in try jsonRows(musics, table: "eventMusics") {
        if let value = focus[row["eventId"].intValue] {
            candidates[row["musicId"].intValue, default: []].insert(value)
        }
    }
    // A song tied to several distinct focus rotations has no single label.
    return candidates.compactMapValues { $0.count == 1 ? $0.first : nil }
}

func convertSongArray(musics: Data, tags: Data, charts: Data, artists: Data, vocals: Data, outside: Data, characters: Data, conditions: Data, categories: Data = Data("[]".utf8), originals: Data = Data("[]".utf8), variants: Data = Data("[]".utf8), focus: [Int: EventFocus] = [:]) throws -> [_Song] {
    let rows = try jsonRows(musics, table: "musics")
    _ = try indexed(rows, key: "id", table: "musics")
    let tags = try Dictionary(grouping: jsonRows(tags, table: "musicTags")) { $0["musicId"].intValue }
    let charts = try Dictionary(grouping: jsonRows(charts, table: "musicDifficulties")) { $0["musicId"].intValue }
    let artists = try indexed(jsonRows(artists, table: "musicArtists"), key: "id", table: "musicArtists")
    let vocalRows = try jsonRows(vocals, table: "musicVocals")
    _ = try indexed(vocalRows, key: "id", table: "musicVocals")
    let vocals = Dictionary(grouping: vocalRows) { $0["musicId"].intValue }
    let outside = try indexed(jsonRows(outside, table: "outsideCharacters"), key: "id", table: "outsideCharacters")
    let characters = try indexed(jsonRows(characters, table: "gameCharacters"), key: "id", table: "gameCharacters")
    let conditions = try indexed(jsonRows(conditions, table: "releaseConditions"), key: "id", table: "releaseConditions")
    let categories = try Dictionary(grouping: jsonRows(categories, table: "musicCategories")) { $0["musicId"].intValue }
    let originals = try Dictionary(grouping: jsonRows(originals, table: "musicOriginals")) { $0["musicId"].intValue }
    let variants = try Dictionary(grouping: jsonRows(variants, table: "musicAssetVariants")) { $0["musicVocalId"].intValue }
    return try rows.map { source in
        var row = source
        // Older regional tables store text credits in infos and media as objects.
        if let info = row["infos"].array?.first {
            for key in ["title", "creator", "composer", "arranger", "lyricist"] { row[key] = info[key] }
        } else { row["creator"] = artists[row["creatorArtistId"].intValue]?["name"] ?? JSON("") }
        row["media"] = JSON((categories[row["id"].intValue] ?? row["categories"].arrayValue).compactMap { $0.string ?? $0["musicCategoryName"].string })
        row["tags"] = JSON((tags[row["id"].intValue] ?? []).compactMap { $0["musicTag"].string })
        row["charts"] = JSON(charts[row["id"].intValue] ?? [])
        // Normalize legacy upper-case ID spellings to the schema's canonical JSON names.
        for key in ["liveStage", "releaseCondition"] where row[key + "Id"] == .null { row[key + "Id"] = row[key + "ID"] }
        var song = try decode(row, as: _Song.self)
        if let focus = focus[song.id.int] {
            song.focusCharacterID = focus.characterID
            song.focusCharacterIndex = focus.index
        } else {
            song.clearFocusCharacterID()
            song.clearFocusCharacterIndex()
        }
        song.originalVideoLinks = (originals[song.id.int] ?? []).compactMap { $0["videoLink"].string }
        song.assetVariants = try (vocals[song.id.int] ?? []).flatMap { vocal in
            try (variants[vocal["id"].intValue] ?? []).map { try decode($0, as: _MusicAssetVariant.self) }
        }
        if let condition = conditions[song.releaseConditionID.int] { song.releaseCondition = try decode(condition, as: _ReleaseCondition.self) }
        song.vocals = try (vocals[song.id.int] ?? []).map { row in
            var normalized = row
            normalized["characters"] = JSON([])
            var vocal = try decode(normalized, as: _SongVocal.self)
            if let condition = conditions[vocal.releaseConditionID.int] { vocal.releaseCondition = try decode(condition, as: _ReleaseCondition.self) }
            vocal.characters = row["characters"].arrayValue.compactMap { entry in
                guard let id = entry["characterId"].int32 else { return nil }
                let internalCharacter = entry["characterType"].string == "game_character"
                let record = internalCharacter ? characters[id.int] : outside[id.int]
                return .with {
                    $0.id = id; $0.isInternal = internalCharacter
                    if let record {
                        if internalCharacter {
                            $0.name = [record["firstName"].string, record["givenName"].string].compactMap { $0 }.joined(separator: " ")
                        } else if let name = record["name"].string { $0.name = name }
                    }
                }
            }
            return vocal
        }
        return song
    }
}

func convertEpisodeArray(events: Data, units: Data, cards: Data, cardRecords: Data, locale: MasterLocale) throws -> [_Episode] {
    var result: [_Episode] = []
    func append(_ row: JSON, parent: Int32, kind: String, chapter: String, bundle: String) throws {
        guard let id = row["id"].int32, let title = row["title"].string,
              let scenario = row["scenarioId"].string, !scenario.isEmpty else {
            throw ConversionError.invalidRecord("episodes", row["id"].intValue, "Missing id, title or scenario")
        }
        var episode = _Episode.with {
            $0.id = id; $0.parentID = parent; $0.kind = kind
            $0.number = row["episodeNo"].int32 ?? (kind == "card" ? cardEpisodeOrder(row) : row["seq"].int32) ?? 0
            $0.title = title; $0.chapterTitle = chapter; $0.scenarioID = scenario
            if let label = row["episodeNoLabel"].string { $0.numberLabel = label }
            if let characterID = row["gameCharacterId"].int32 { $0.gameCharacterID = characterID }
        }
        switch kind {
        case "event":
            episode.scenarioPath = "event_story/\(bundle)/scenario/\(scenario).asset"
            if let cover = row["assetbundleName"].string { episode.imagePath = "event_story/\(bundle)/episode_image/\(cover).webp" }
        case "unit":
            episode.scenarioPath = "scenario/unitstory/\(bundle)/\(scenario).asset"
            if let cover = row["assetbundleName"].string { episode.imagePath = "story/episode_image/\(bundle)/\(cover).webp" }
        default:
            episode.scenarioPath = "character/\(locale == .en ? "member_scenario" : "member")/\(bundle)/\(scenario).asset"
            episode.imagePath = "character/member_small/\(bundle)/card_normal.webp"
        }
        result.append(episode)
    }
    for story in try jsonRows(events, table: "eventStories") {
        for row in story["eventStoryEpisodes"].arrayValue { try append(row, parent: story["eventId"].int32Value, kind: "event", chapter: story["outline"].stringValue, bundle: story["assetbundleName"].stringValue) }
    }
    for unit in try jsonRows(units, table: "unitStories") {
        for chapter in unit["chapters"].arrayValue {
            for row in chapter["episodes"].arrayValue { try append(row, parent: chapter["id"].int32Value, kind: "unit", chapter: chapter["title"].stringValue, bundle: chapter["assetbundleName"].stringValue) }
        }
    }
    let members = try indexed(jsonRows(cardRecords, table: "cards"), key: "id", table: "cards")
    let stories = try jsonRows(cards, table: "cardEpisodes")
    for row in stories {
        guard let parent = row["cardId"].int32, let member = members[Int(parent)] else {
            throw ConversionError.invalidRecord("cardEpisodes", row["id"].intValue, "Missing regional card")
        }
        // CN, TC and KR supply the bundle on the card rather than its episodes.
        let explicit = row["assetbundleName"].stringValue
        let bundle = explicit.isEmpty ? member["assetbundleName"].stringValue : explicit
        guard !bundle.isEmpty else {
            throw ConversionError.invalidRecord("cardEpisodes", row["id"].intValue, "Missing scenario bundle")
        }
        try append(row, parent: parent, kind: "card", chapter: "", bundle: bundle)
    }
    guard Set(result.map { "\($0.kind)-\($0.id)" }).count == result.count else { throw ConversionError.invalidRecord("episodes", 0, "Duplicate kind/id") }
    return result
}

func loadMusicMeta(from input: URL) throws -> [_MusicMeta] {
    let json = input.appending(path: "shared/music_metas.json")
    if FileManager.default.fileExists(atPath: json.path) {
        return try convertMusicMetaArray(Data(contentsOf: json))
    }
    let published = try Data(contentsOf: input.appending(path: "shared/published_song.proto"))
    let stats = try _SongList(serializedBytes: published).musicMeta
    guard !stats.isEmpty else {
        throw ConversionError.invalidRecord("music_metas", 0, "Missing published chart statistics")
    }
    return stats
}

func convertMusicMetaArray(_ data: Data) throws -> [_MusicMeta] {
    var keys: Set<String> = []
    return try jsonRows(data, table: "music_metas").map { row in
        guard let id = row["music_id"].int, id > 0,
              let difficulty = row["difficulty"].string, !difficulty.isEmpty,
              let duration = row["music_time"].double, duration.isFinite, duration > 0,
              let base = row["base_score"].double, base.isFinite,
              let fever = row["fever_score"].double, fever.isFinite,
              let rate = row["event_rate"].double, rate.isFinite,
              keys.insert("\(id)-\(difficulty)").inserted else {
            throw ConversionError.invalidRecord("music_metas", row["music_id"].intValue, "Invalid or duplicate chart statistics")
        }
        // Avoid a second JSON serialization/parser round-trip changing the last bit
        // of source doubles. The validated values are already the client representation.
        return .with {
            $0.musicID = Int32(id); $0.difficulty = difficulty; $0.musicTime = duration
            $0.baseScore = base; $0.feverScore = fever; $0.eventRate = rate
        }
    }
}

func convertStickerList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_StickerList.self, to: url) { locale in
        try await convertRows(source.data("stamps", locale: locale), table: "stamps", as: _Sticker.self)
    }
}

func convertComicList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_ComicList.self, to: url) { locale in
        let rows = try await jsonRows(source.data("tips", locale: locale), table: "tips")
        _ = try indexed(rows, key: "id", table: "tips")
        return try rows.filter { $0["assetbundleName"].string?.hasPrefix("comic_") == true }.map { try decode($0, as: _Comic.self) }
    }
}

func convertSkillList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_SkillList.self, to: url) { locale in
        try await convertRows(source.data("skills", locale: locale), table: "skills", as: _Skill.self)
    }
}

func convertReleaseConditionList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_ReleaseConditionList.self, to: url) { locale in
        try await convertRows(source.data("releaseConditions", locale: locale), table: "releaseConditions", as: _ReleaseCondition.self)
    }
}

func convertFixtureList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_FixtureList.self, to: url) { locale in
        async let fixtures = source.data("mysekaiFixtures", locale: locale)
        async let genres = source.data("mysekaiFixtureMainGenres", locale: locale)
        async let subgenres = source.data("mysekaiFixtureSubGenres", locale: locale)
        async let blueprints = source.data("mysekaiBlueprints", locale: locale)
        async let costs = source.data("mysekaiBlueprintMysekaiMaterialCosts", locale: locale)
        async let materials = source.data("mysekaiMaterials", locale: locale)
        async let characterUnits = source.data("gameCharacterUnits", locale: locale)
        async let dialogueRules = source.data("mysekaiCharacterTalkFixtureCommons", locale: locale)
        async let fixtureGroups = source.data("mysekaiCharacterTalkFixtureCommonMysekaiFixtureGroups", locale: locale)
        async let tweetGroups = source.data("mysekaiCharacterTalkFixtureCommonTweetGroups", locale: locale)
        async let tweets = source.data("mysekaiCharacterTalkTweets", locale: locale)
        return try await convertFixtureArray(fixtures: fixtures, genres: genres, subgenres: subgenres, blueprints: blueprints, costs: costs, materials: materials, dialogueRules: dialogueRules, fixtureGroups: fixtureGroups, tweetGroups: tweetGroups, tweets: tweets, characterUnits: characterUnits)
    }
}

func convertSongList(to output: URL, source: MasterDataSource) async throws {
    async let events = source.data("events", locale: .jp)
    async let stories = source.data("eventStories", locale: .jp)
    async let units = source.data("gameCharacterUnits", locale: .jp)
    async let links = source.data("eventMusics", locale: .jp)
    let focus = try await calculateEventFocus(events: events, stories: stories, units: units)
    let songFocus = try await songFocusByID(focus: focus, musics: links)
    let songURL = output.appending(path: "song.proto")
    try await writeList(_SongList.self, to: songURL) { locale in
        async let musics = source.data("musics", locale: locale)
        async let tags = source.data("musicTags", locale: locale)
        async let charts = source.data("musicDifficulties", locale: locale)
        async let artists = [MasterLocale.jp, .en].contains(locale) ? source.data("musicArtists", locale: locale) : Data("[]".utf8)
        async let vocals = source.data("musicVocals", locale: locale)
        async let outside = source.data("outsideCharacters", locale: locale)
        async let characters = source.data("gameCharacters", locale: locale)
        async let conditions = source.data("releaseConditions", locale: locale)
        async let categories = locale == .jp ? source.data("musicCategories", locale: locale) : Data("[]".utf8)
        async let originals = source.data("musicOriginals", locale: locale)
        async let variants = source.data("musicAssetVariants", locale: locale)
        return try await convertSongArray(musics: musics, tags: tags, charts: charts, artists: artists, vocals: vocals, outside: outside, characters: characters, conditions: conditions, categories: categories, originals: originals, variants: variants, focus: songFocus)
    }
    var songs = try _SongList(serializedBytes: Data(contentsOf: songURL))
    let outsideURL = output.appending(path: "outside.tmp")
    try await writeList(_VocalistList.self, to: outsideURL) { locale in
        try await convertRows(source.data("outsideCharacters", locale: locale), table: "outsideCharacters", as: _Vocalist.self)
    }
    songs.outsideCharacters = try _VocalistList(serializedBytes: Data(contentsOf: outsideURL))
    try FileManager.default.removeItem(at: outsideURL)
    if let input = source.inputFolder {
        songs.musicMeta = try loadMusicMeta(from: input)
    } else {
        let url = URL(string: "https://storage.sekai.best/sekai-best-assets/music_metas.json")!
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw ConversionError.invalidResponse(url, (response as? HTTPURLResponse)?.statusCode ?? 0) }
        songs.musicMeta = try convertMusicMetaArray(data)
    }
    try songs.serializedData().write(to: songURL, options: .atomic)
}

func convertEpisodeList(to output: URL, source: MasterDataSource) async throws {
    let episodeURL = output.appending(path: "episode.proto")
    try await writeList(_EpisodeList.self, to: episodeURL) { locale in
        async let events = source.data("eventStories", locale: locale)
        async let units = source.data("unitStories", locale: locale)
        async let cards = source.data("cardEpisodes", locale: locale)
        async let records = source.data("cards", locale: locale)
        let rows = try await convertEpisodeArray(events: events, units: units, cards: cards, cardRecords: records, locale: locale)
        for kind in ["event", "unit", "card"] where !rows.contains(where: { $0.kind == kind }) {
            throw ConversionError.invalidRecord("episodes", 0, "No regional \(kind) stories")
        }
        return rows
    }
    var episodes = try _EpisodeList(serializedBytes: Data(contentsOf: episodeURL))
    let modelsURL = output.appending(path: "models.tmp")
    try await writeList(_Character2DList.self, to: modelsURL) { locale in
        try await convertRows(source.data("character2ds", locale: locale), table: "character2ds", as: _Character2D.self)
    }
    episodes.characterModels = try _Character2DList(serializedBytes: Data(contentsOf: modelsURL))
    try FileManager.default.removeItem(at: modelsURL)
    try episodes.serializedData().write(to: episodeURL, options: .atomic)
}
