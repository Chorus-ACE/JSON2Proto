//
//  CommandLineEntry.swift
//  JSON2Proto
//
//  Created by memz233 on 8/20/26.
//

import Foundation
import SwiftProtobuf
import ArgumentParser

enum Asset: String, CaseIterable, ExpressibleByArgument {
    case honor, gacha, character, event, card, song, sticker, comic, skill, fixture, episode
    case virtualLive = "virtual_live"
    case releaseCondition = "release_condition"

    func convert(to output: URL, source: MasterDataSource) async throws {
        let url = output.appending(path: "\(rawValue).proto")
        switch self {
        case .honor: try await convertHonorList(to: url, source: source)
        case .virtualLive: try await convertVirtualLiveList(to: url, source: source)
        case .gacha: try await convertGachaList(to: url, source: source)
        case .character: try await convertCharacterList(to: url, source: source)
        case .event: try await convertEventList(to: url, source: source)
        case .card: try await convertCardList(to: url, source: source)
        case .song: try await convertSongList(to: output, source: source)
        case .sticker: try await convertStickerList(to: url, source: source)
        case .comic: try await convertComicList(to: url, source: source)
        case .skill: try await convertSkillList(to: url, source: source)
        case .releaseCondition: try await convertReleaseConditionList(to: url, source: source)
        case .fixture: try await convertFixtureList(to: url, source: source)
        case .episode: try await convertEpisodeList(to: output, source: source)
        }
    }
}

@main
struct CommandLineEntry: AsyncParsableCommand {
    @Argument private var outputFolder: String
    @Option(help: "Read JSON from <folder>/<jp|en|tc|cn|kr>/<table>.json instead of GitHub.")
    private var inputFolder: String?
    @Option(help: "Convert only the requested archive.")
    private var asset: Asset?

    mutating func run() async throws {
        let outputURL = URL(filePath: outputFolder)
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        let source = MasterDataSource(inputFolder: inputFolder.map { URL(filePath: $0) })

        for item in asset.map({ [$0] }) ?? Asset.allCases {
            try await item.convert(to: outputURL, source: source)
        }
    }
}
