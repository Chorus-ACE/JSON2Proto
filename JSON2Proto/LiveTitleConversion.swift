import Foundation
import SwiftyJSON
import SwiftProtobuf

extension _HonorList: RegionalList {}
extension _VirtualLiveList: RegionalList {}

func convertHonorArray(_ data: Data) throws -> [_HonorRecord] {
    try convertRows(data, table: "honors", as: _HonorRecord.self)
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
    try await writeList(_HonorList.self, to: output.appending(path: "honor.proto")) { locale in
        try await convertHonorArray(source.data("honors", locale: locale))
    }
    try await writeList(_VirtualLiveList.self, to: output.appending(path: "virtual_live.proto")) { locale in
        try await convertVirtualLiveArray(source.data("virtualLives", locale: locale))
    }
}
