import Foundation
import XCTest
import SwiftProtobuf
@testable import JSON2Proto

final class LiveTitleConversionTests: XCTestCase {
    func testHonorPresenceAndLevelRequirements() throws {
        let rows = try convertHonorArray(Data(#"[{"id":1,"name":"","honorRarity":"future","startAt":0,"levels":[{"level":1,"description":"","bonus":0}]},{"id":2,"name":"Other"}]"#.utf8))
        let p = try _HonorRecord(serializedBytes: rows[0].serializedData())
        XCTAssertTrue(p.hasStartAt)
        XCTAssertEqual(p.startAt, 0)
        XCTAssertEqual(p.honorRarity, "future")
        XCTAssertTrue(p.levels[0].hasBonus)
        XCTAssertTrue(p.levels[0].hasDescription_p)
        XCTAssertFalse(rows[1].hasStartAt)
        XCTAssertThrowsError(try convertHonorArray(Data(#"[{"id":1},{"id":1}]"#.utf8)))
    }
    func testUnspecifiedCheerPointRewardsPreserveJSONValues() throws {
        let rows = try convertVirtualLiveArray(Data(#"[{"id":1,"name":"Live","virtualLiveCheerPointRewards":[{"future":0,"text":""},null]}]"#.utf8))
        XCTAssertEqual(rows[0].virtualLiveCheerPointRewards, [#"{"future":0,"text":""}"#, "null"])
    }
    func testLiveSchedulesAndUnknownTypesSurviveRoundTrip() throws {
        let rows = try convertVirtualLiveArray(Data(#"[{"id":1,"name":"Live","virtualLiveType":"future","virtualLiveSetlists":[{"id":4,"musicId":8,"virtualLiveSetlistType":"music"}],"virtualLiveSchedules":[{"id":5,"startAt":0,"isAfterEvent":false}],"virtualLiveRewards":[{"resourceBoxId":9}]}]"#.utf8))
        let p = try _VirtualLiveRecord(serializedBytes: rows[0].serializedData())
        XCTAssertEqual(p.virtualLiveSetlists[0].musicID, 8)
        XCTAssertEqual(p.virtualLiveRewards[0].resourceBoxID, 9)
        XCTAssertTrue(p.virtualLiveSchedules[0].hasIsAfterEvent)
        XCTAssertFalse(p.virtualLiveSchedules[0].isAfterEvent)
        XCTAssertEqual(p.virtualLiveType, "future")
    }
    func testFullRegionalArchivesWhenFixtureDirectoryIsProvided() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SEKAI_LIVE_TITLE_FIXTURES"] else { throw XCTSkip("Full upstream fixtures are optional") }
        let output = URL(filePath: folder).appending(path: "generated")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try await convertLiveTitleLists(to: output, source: MasterDataSource(inputFolder: URL(filePath: folder)))
        let honors = try _HonorList(serializedBytes: Data(contentsOf: output.appending(path: "honor.proto")))
        let lives = try _VirtualLiveList(serializedBytes: Data(contentsOf: output.appending(path: "virtual_live.proto")))
        for rows in [honors.jp, honors.en, honors.tc, honors.cn, honors.kr] { XCTAssertFalse(rows.isEmpty) }
        for rows in [lives.jp, lives.en, lives.tc, lives.cn, lives.kr] { XCTAssertFalse(rows.isEmpty) }
    }
}
