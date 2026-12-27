import Foundation
import SwiftProtobuf
import XCTest
@testable import JSON2Proto

final class PublicationTests: XCTestCase {
    func testEmptyRegionDoesNotReplaceArchive() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("published".utf8)
        try original.write(to: url)
        do {
            try await writeList(_CardList.self, to: url) { locale in
                locale == .kr ? [] : [_Card.with { $0.id = 1 }]
            }
            XCTFail("Expected the empty KR list to fail")
        } catch ConversionError.localeFailed(let locale, _) {
            XCTAssertEqual(locale, "kr")
        }
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    // Check the actual release binaries against their pinned regional inputs.
    func testFullRegionalPublication() throws {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["SEKAI_PUBLICATION_INPUT"], let output = env["SEKAI_PUBLICATION_OUTPUT"] else {
            throw XCTSkip("Requires staged archives and their master data")
        }
        struct Record: Decodable {
            let id: Int32
            let assetbundleName: String?
        }
        func load<List: RegionalList>(_ name: String, _ type: List.Type) throws -> List {
            try List(serializedBytes: Data(contentsOf: URL(filePath: output).appending(path: name + ".proto")))
        }
        func check<List: RegionalList>(_ list: List, _ table: String, id: (List.Item) -> Int32?) throws {
            for (locale, rows) in [("jp", list.jp), ("en", list.en), ("tc", list.tc), ("cn", list.cn), ("kr", list.kr)] {
                let url = URL(filePath: folder).appending(path: "\(locale)/\(table).json")
                let source = try JSONDecoder().decode([Record].self, from: Data(contentsOf: url))
                let expected = source.filter { table != "tips" || $0.assetbundleName?.hasPrefix("comic_") == true }
                let actual = rows.compactMap(id)
                XCTAssertEqual(actual.count, expected.count, "\(locale)/\(table)")
                XCTAssertEqual(Set(actual), Set(expected.map(\.id)), "\(locale)/\(table)")
            }
        }

        let events = try load("event", _EventList.self)
        let songs = try load("song", _SongList.self)
        let cards = try load("card", _CardList.self)
        try check(events, "events", id: \.id)
        try check(songs, "musics", id: \.id)
        try check(cards, "cards", id: \.id)
        try check(load("character", _CharacterList.self), "gameCharacters", id: \.id)
        try check(load("comic", _ComicList.self), "tips", id: \.id)
        try check(load("fixture", _FixtureList.self), "mysekaiFixtures", id: \.id)
        try check(load("gacha", _GachaList.self), "gachas", id: \.id)
        try check(load("honor", _HonorList.self), "honors", id: \.id)
        try check(load("virtual_live", _VirtualLiveList.self), "virtualLives", id: \.id)
        try check(load("sticker", _StickerList.self), "stamps", id: \.id)
        try check(load("skill", _SkillList.self), "skills", id: \.id)
        try check(load("release_condition", _ReleaseConditionList.self), "releaseConditions", id: \.id)
        try check(load("episode", _EpisodeList.self), "cardEpisodes") { $0.kind == "card" ? $0.id : nil }

        // Upstream may reference unreleased songs. Keep those links and report them.
        func checkLinks(_ locale: String, _ events: [_Event], _ songs: [_Song], _ cards: [_Card]) {
            let songIDs = Set(songs.map(\.id))
            let cardIDs = Set(cards.map(\.id))
            for event in events {
                for id in event.musicIds where !songIDs.contains(id) {
                    print("::warning::\(locale) event \(event.id) references unavailable song \(id)")
                }
                for id in event.cardIds where !cardIDs.contains(id) {
                    print("::warning::\(locale) event \(event.id) references unavailable card \(id)")
                }
            }
        }
        checkLinks("jp", events.jp, songs.jp, cards.jp)
        checkLinks("en", events.en, songs.en, cards.en)
        checkLinks("tc", events.tc, songs.tc, cards.tc)
        checkLinks("cn", events.cn, songs.cn, cards.cn)
        checkLinks("kr", events.kr, songs.kr, cards.kr)
    }
}
