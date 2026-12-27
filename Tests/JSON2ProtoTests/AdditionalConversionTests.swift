import Foundation
import XCTest
import SwiftProtobuf
import SwiftyJSON
@testable import JSON2Proto

final class AdditionalConversionTests: XCTestCase {
    private func data(_ string: String) -> Data { Data(string.utf8) }

    func testSongFocusUsesCanonicalEventAssociations() throws {
        let focus = try songFocusByID(focus: [
            1: EventFocus(characterID: 17, index: 7),
            3: EventFocus(characterID: 17, index: 6)
        ], musics: data("""
            [{"eventId":1,"musicId":761},{"eventId":1,"musicId":761},{"eventId":1,"musicId":764},
             {"eventId":2,"musicId":762},{"eventId":3,"musicId":764}]
            """))
        let songs = try convertSongArray(
            musics: data(#"[{"id":761},{"id":762},{"id":763},{"id":764}]"#),
            tags: data("[]"), charts: data("[]"), artists: data("[]"),
            vocals: data("[]"), outside: data("[]"), characters: data("[]"), conditions: data("[]"),
            focus: focus
        )
        let decoded = try _SongList(serializedBytes: _SongList.with { $0.en = songs }.serializedData())
        XCTAssertEqual(decoded.en[0].focusCharacterID, 17)
        XCTAssertEqual(decoded.en[0].focusCharacterIndex, 7)
        for song in decoded.en.dropFirst() {
            XCTAssertFalse(song.hasFocusCharacterID)
            XCTAssertFalse(song.hasFocusCharacterIndex)
        }
    }

    func testSongVideoJoinsAndModernJapaneseCategories() throws {
        let songs = try convertSongArray(
            musics: data(#"[{"id":8,"title":"Song"}]"#), tags: data("[]"), charts: data("[]"), artists: data("[]"),
            vocals: data(#"[{"id":9,"musicId":8},{"id":10,"musicId":8}]"#), outside: data("[]"), characters: data("[]"), conditions: data("[]"),
            categories: data(#"[{"musicId":8,"musicCategoryName":"mv_2d"},{"musicId":99,"musicCategoryName":"mv"}]"#),
            originals: data(#"[{"musicId":8,"videoLink":"https://youtu.be/example"},{"musicId":99,"videoLink":"https://example.test/other"}]"#),
            variants: data(#"[{"id":1,"musicVocalId":9,"seq":1,"musicAssetType":"mv","assetbundleName":"8005"},{"id":2,"musicVocalId":99,"musicAssetType":"mv","assetbundleName":"other"}]"#))
        let song = try _Song(serializedBytes: songs[0].serializedData())
        XCTAssertEqual(song.media, ["mv_2d"])
        XCTAssertEqual(song.originalVideoLinks, ["https://youtu.be/example"])
        XCTAssertEqual(song.assetVariants.map(\.assetbundleName), ["8005"])
        XCTAssertEqual(song.assetVariants[0].musicVocalID, 9)
    }

    func testFixtureDialogueUsesGroupJoinsAndKeepsRegionalText() throws {
        let result = try convertFixtureArray(fixtures: data(#"[{"id":7},{"id":8}]"#), genres: data("[]"), subgenres: data("[]"), blueprints: data("[]"), costs: data("[]"), materials: data("[]"),
            dialogueRules: data(#"[{"id":2,"gameCharacterUnitId":101,"mysekaiCharacterTalkFixtureCommonType":"future_reaction","mysekaiCharacterTalkFixtureCommonMysekaiFixtureGroupId":10,"mysekaiCharacterTalkFixtureCommonTweetGroupId":20}]"#),
            fixtureGroups: data(#"[{"id":3,"groupId":10,"mysekaiFixtureId":7}]"#),
            tweetGroups: data(#"[{"id":4,"groupId":20,"mysekaiCharacterTalkTweetId":9}]"#),
            tweets: data(#"[{"id":9,"text":"Line one\nLine two","motionName":"motion","expressionEyeName":"normal"}]"#),
            characterUnits: data(#"[{"id":101,"gameCharacterId":21,"unit":"light_music_club"}]"#))
        let fixture = try _Fixture(serializedBytes: result[0].serializedData())
        XCTAssertEqual(fixture.dialogues.count, 1)
        XCTAssertEqual(fixture.dialogues[0].id, 9)
        XCTAssertEqual(fixture.dialogues[0].text, "Line one\nLine two")
        XCTAssertEqual(fixture.dialogues[0].gameCharacterUnitID, 101)
        XCTAssertEqual(fixture.dialogues[0].characterID, 21)
        XCTAssertEqual(fixture.dialogues[0].reactionType, "future_reaction")
        XCTAssertEqual(fixture.dialogues[0].motionName, "motion")
        XCTAssertFalse(fixture.dialogues[0].hasEmoticonName)
        XCTAssertTrue(result[1].dialogues.isEmpty)
    }

    func testSongJoinsByIDAndNormalizesRegionalFormats() throws {
        let songs = try convertSongArray(
            musics: data(#"[{"id":3,"infos":[{"title":"Song","creator":"Creator","composer":"Composer","lyricist":"Lyricist","arranger":"Arranger"}],"categories":[{"musicCategoryName":"mv"}],"publishedAt":0,"releaseConditionId":4}]"#),
            tags: data(#"[{"musicId":3,"musicTag":"future_category"}]"#),
            charts: data(#"""
            [
                {"musicId":3,"musicDifficulty":"master","playLevel":30,"isPlus":true,"totalNoteCount":100},
                {"musicId":3,"musicDifficulty":"expert","playLevel":30,"isPlus":false},
                {"musicId":3,"musicDifficulty":"hard","playLevel":18}
            ]
            """#), artists: data("[]"),
            vocals: data(#"[{"id":9,"musicId":3,"musicVocalType":"future_vocal","characters":[{"characterId":2,"characterType":"outside_character"}],"releaseConditionId":4}]"#),
            outside: data(#"[{"id":2,"name":"Guest"}]"#), characters: data("[]"),
            conditions: data(#"[{"id":4,"sentence":"","releaseConditionType":"rank","releaseConditionTypeLevel":0}]"#))
        let song = try _Song(serializedBytes: songs[0].serializedData())
        XCTAssertEqual(song.composer, "Composer")
        XCTAssertEqual(song.lyricist, "Lyricist")
        XCTAssertEqual(song.arranger, "Arranger")
        XCTAssertEqual(song.tags, ["future_category"])
        XCTAssertEqual(song.media, ["mv"])
        XCTAssertTrue(song.hasPublishedAt)
        XCTAssertFalse(song.hasReleasedAt)
        XCTAssertEqual(song.charts[0].playLevel, 30)
        XCTAssertTrue(song.charts[0].isPlus)
        XCTAssertTrue(song.charts[1].hasIsPlus)
        XCTAssertFalse(song.charts[1].isPlus)
        XCTAssertFalse(song.charts[2].hasIsPlus)
        XCTAssertEqual(song.vocals[0].characters[0].name, "Guest")
        XCTAssertEqual(song.vocals[0].musicVocalType, "future_vocal")
        XCTAssertTrue(song.releaseCondition.hasSentence)
        XCTAssertTrue(song.releaseCondition.hasReleaseConditionTypeLevel)
    }

    func testFixtureKeepsAllBlueprintsAndZeroCost() throws {
        let rows = try convertFixtureArray(fixtures: data(#"[{"id":7,"name":"Fixture","seq":0,"gridSize":{"width":0,"height":2,"depth":3},"mysekaiFixtureMainGenreId":2}]"#),
            genres: data(#"[{"id":2,"name":"Genre"}]"#), subgenres: data("[]"),
            blueprints: data(#"[{"id":2,"craftTargetId":7,"mysekaiCraftType":"mysekai_fixture"},{"id":3,"craftTargetId":7,"mysekaiCraftType":"mysekai_fixture"}]"#),
            costs: data(#"[{"id":1,"mysekaiBlueprintId":3,"mysekaiMaterialId":4,"quantity":0}]"#), materials: data(#"[{"id":4,"name":"Material"}]"#))
        let fixture = try _Fixture(serializedBytes: rows[0].serializedData())
        XCTAssertTrue(fixture.hasSeq)
        XCTAssertEqual(fixture.mainGenre, "Genre")
        XCTAssertEqual(fixture.blueprints.count, 2)
        XCTAssertTrue(fixture.blueprints[0].materials.isEmpty)
        XCTAssertEqual(fixture.blueprints[1].materials[0].quantity, 0)
        XCTAssertFalse(fixture.blueprints[1].materials[0].hasAssetbundleName)
    }

    func testSkillPreservesFractionalDurationAndUnknownCategories() throws {
        let rows = try convertRows(data(#"[{"id":1,"skillEffects":[{"skillEffectType":"future","skillEffectDetails":[{"level":1,"activateEffectDuration":4.5,"activateEffectValueType":"future","activateEffectValue":20}]}]}]"#), table: "skills", as: _Skill.self)
        XCTAssertEqual(rows[0].skillEffects[0].skillEffectDetails[0].activateEffectDuration, 4.5)
        XCTAssertEqual(rows[0].skillEffects[0].skillEffectType, "future")
    }

    func testGachaRetainsPreciseRatesUnknownCategoriesAndPresence() throws {
        let row = try XCTUnwrap(convertGachaArray(data: data(#"[{"id":1,"spinLimit":0,"startAt":0,"gachaCardRarityRates":[{"cardRarityType":"future","lotteryType":"future","rate":0.123456789}],"gachaBehaviors":[{"id":1,"gachaBehaviorType":"future","costResourceType":"future","costResourceId":0}],"gachaDetails":[{"id":1,"cardId":2,"gachaDetailWishType":"future","fixedBonusWeight":0}]}]"#)).first)
        XCTAssertTrue(row.hasSpinLimit)
        XCTAssertFalse(row.hasDailySpinLimit)
        XCTAssertTrue(row.hasStartAt)
        XCTAssertFalse(row.hasEndAt)
        XCTAssertEqual(row.gachaCardRarityRates[0].preciseRate, 0.123456789)
        XCTAssertFalse(row.gachaCardRarityRates[0].hasID)
        XCTAssertEqual(row.gachaBehaviors[0].typeName, "future")
        XCTAssertTrue(row.gachaBehaviors[0].hasCostResourceID)
        XCTAssertTrue(row.gachaDetails[0].hasFixedBonusWeight)
        XCTAssertFalse(row.gachaInformation.hasSummary)
    }

    func testPublishedStatisticsFallback() throws {
        let input = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let shared = input.appending(path: "shared")
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: input) }
        let fallback = shared.appending(path: "published_song.proto")
        try _SongList().serializedData().write(to: fallback)
        XCTAssertThrowsError(try loadMusicMeta(from: input))
        let row = #"{"music_id":1,"difficulty":"master","music_time":120.5,"base_score":1.25,"fever_score":0,"event_rate":100}"#
        let stats = try convertMusicMetaArray(data("[" + row + "]"))
        var songs = _SongList()
        songs.musicMeta = stats
        try songs.serializedData().write(to: fallback)
        XCTAssertEqual(try loadMusicMeta(from: input), stats)
        try data("[" + row + "]").write(to: shared.appending(path: "music_metas.json"))
        try Data().write(to: fallback)
        XCTAssertEqual(try loadMusicMeta(from: input), stats)
    }

    func testStatisticsRequireCompleteFiniteValuesAndUniqueChartKeys() throws {
        let row = #"{"music_id":1,"difficulty":"master","music_time":120.5,"base_score":1.25,"fever_score":0,"event_rate":100}"#
        let result = try convertMusicMetaArray(data("[" + row + "]"))
        XCTAssertEqual(result[0].musicTime, 120.5)
        XCTAssertEqual(result[0].feverScore, 0)
        XCTAssertThrowsError(try convertMusicMetaArray(data("[" + row + "," + row + "]")))
        XCTAssertThrowsError(try convertMusicMetaArray(data(#"[{"music_id":1,"difficulty":"master","music_time":120}]"#)))
    }

    func testStatisticsPreserveSourceDoubleBits() throws {
        let input = data(#"[{"music_id":1,"difficulty":"easy","music_time":123.2,"base_score":1.0052492944496712,"fever_score":0.22803386641580425,"event_rate":114}]"#)
        let row = try JSON(data: input)[0]
        let converted = try XCTUnwrap(convertMusicMetaArray(input).first)
        let decoded = try _MusicMeta(serializedBytes: converted.serializedData())
        XCTAssertEqual(decoded.baseScore.bitPattern, row["base_score"].doubleValue.bitPattern)
        XCTAssertEqual(decoded.feverScore.bitPattern, row["fever_score"].doubleValue.bitPattern)
        XCTAssertEqual(decoded.musicTime.bitPattern, row["music_time"].doubleValue.bitPattern)
    }

    func testEpisodeHeadingsAndWorldLinkCharactersSurviveRoundTrip() throws {
        let events = data(#"[{"eventId":112,"assetbundleName":"world","eventStoryEpisodes":[{"id":1,"episodeNo":2,"gameCharacterId":17,"episodeNoLabel":"奏 前篇","title":"Story","scenarioId":"wl_01"}]}]"#)
        let units = data(#"[{"chapters":[{"id":1,"assetbundleName":"unit","episodes":[{"id":2,"episodeNo":1,"episodeNoLabel":"序章","title":"Opening","scenarioId":"unit_00"}]}]}]"#)
        let rows = try convertEpisodeArray(events: events, units: units, cards: data("[]"), cardRecords: data("[]"), locale: .cn)
        let event = try _Episode(serializedBytes: rows[0].serializedData())
        XCTAssertEqual(event.numberLabel, "奏 前篇")
        XCTAssertEqual(event.gameCharacterID, 17)
        XCTAssertEqual(rows[1].numberLabel, "序章")
        XCTAssertEqual(rows[1].number, 1)
        XCTAssertFalse(rows[1].hasGameCharacterID)
    }

    func testEpisodeKindsAndRegionalScenarioPaths() throws {
        let cards = data(#"[{"id":1,"cardId":7,"title":"Card","scenarioId":"scenario","assetbundleName":"bundle"}]"#)
        let jp = try convertEpisodeArray(events: data("[]"), units: data("[]"), cards: cards, cardRecords: data(#"[{"id":7,"assetbundleName":"other"}]"#), locale: .jp)
        let en = try convertEpisodeArray(events: data("[]"), units: data("[]"), cards: cards, cardRecords: data(#"[{"id":7,"assetbundleName":"other"}]"#), locale: .en)
        XCTAssertEqual(jp[0].parentID, 7)
        XCTAssertEqual(jp[0].kind, "card")
        XCTAssertEqual(jp[0].scenarioPath, "character/member/bundle/scenario.asset")
        XCTAssertEqual(en[0].scenarioPath, "character/member_scenario/bundle/scenario.asset")
    }

    func testRegionalCardEpisodeBundles() throws {
        let stories = data(#"[{"id":1,"cardId":7,"title":"Story","scenarioId":"s","cardEpisodePartType":"first_part"},{"id":2,"cardId":7,"title":"Story","scenarioId":"t","assetbundleName":"","cardEpisodePartType":"second_part"}]"#)
        for locale in [MasterLocale.tc, .cn, .kr] {
            let records = data(#"[{"id":7,"assetbundleName":"\#(locale.rawValue)"}]"#)
            let rows = try convertEpisodeArray(events: data("[]"), units: data("[]"), cards: stories, cardRecords: records, locale: locale)
            XCTAssertEqual(rows.map(\.number), [1, 2])
            XCTAssertEqual(rows.map(\.scenarioPath), ["s", "t"].map { "character/member/\(locale.rawValue)/\($0).asset" })
        }
        for invalid in ["[]", #"[{"id":7}]"#] {
            XCTAssertThrowsError(try convertEpisodeArray(events: data("[]"), units: data("[]"), cards: stories, cardRecords: data(invalid), locale: .tc))
        }
    }
}
