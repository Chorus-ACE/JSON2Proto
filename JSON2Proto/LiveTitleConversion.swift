import Foundation
import SwiftyJSON
import SwiftProtobuf

extension _HonorList: RegionalList {}
extension _VirtualLiveList: RegionalList {}

func convertHonorArray(_ data: Data, groups: Data = Data("[]".utf8)) throws -> [_HonorRecord] {
    let groups = try indexed(jsonRows(groups, table: "honorGroups"), key: "id", table: "honorGroups")
    return try convertRows(data, table: "honors", as: _HonorRecord.self).map { record in
        var record = record
        if record.hasGroupID, let group = groups[Int(record.groupID)] {
            record.group = try decode(group, as: _HonorGroup.self)
        }
        return record
    }
}
func convertVirtualLiveArray(_ data: Data) throws -> [_VirtualLiveRecord] {
    let rows = try jsonRows(data, table: "virtualLives")
    _ = try indexed(rows, key: "id", table: "virtualLives")
    return try rows.map { original in
        var row = original
        if let values = row["virtualLiveCheerPointRewards"].array {
            row["virtualLiveCheerPointRewards"] = JSON(try values.map { String(decoding: try JSONSerialization.data(withJSONObject: $0.object, options: [.fragmentsAllowed, .sortedKeys]), as: UTF8.self) })
        }
        return try decode(row, as: _VirtualLiveRecord.self)
    }
}
func convertLiveTitleLists(to output: URL, source: MasterDataSource) async throws {
    try await convertHonorList(to: output.appending(path: "honor.proto"), source: source)
    try await convertVirtualLiveList(to: output.appending(path: "virtual_live.proto"), source: source)
}

func convertHonorList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_HonorList.self, to: url) { locale in
        async let honors = source.data("honors", locale: locale)
        async let groups = source.data("honorGroups", locale: locale)
        return try await convertHonorArray(honors, groups: groups)
    }
}

func convertVirtualLiveList(to url: URL, source: MasterDataSource) async throws {
    try await writeList(_VirtualLiveList.self, to: url) { locale in
        try await convertVirtualLiveArray(source.data("virtualLives", locale: locale))
    }
}
