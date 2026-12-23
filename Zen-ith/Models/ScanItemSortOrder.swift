import Foundation

enum ScanItemSortOrder: String, CaseIterable {
    case size = "サイズ（大きい順）"
    case path = "ディレクトリパス順"
    case modified = "最終更新日（新しい順）"
    case name = "ディレクトリ名順"

    func precedes(_ lhs: ScanItem, _ rhs: ScanItem) -> Bool {
        // DockerのURLと日時はスキャン用の仮データなので比較に使わない。
        if lhs.isFileSystemItem != rhs.isFileSystemItem {
            return lhs.isFileSystemItem
        }
        if !lhs.isFileSystemItem {
            if self == .name {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.sizeBytes > rhs.sizeBytes
        }

        switch self {
        case .size:
            return lhs.sizeBytes > rhs.sizeBytes
        case .modified:
            if lhs.lastModified != rhs.lastModified {
                return lhs.lastModified > rhs.lastModified
            }
        case .name:
            let comparison = lhs.url.lastPathComponent.localizedStandardCompare(rhs.url.lastPathComponent)
            if comparison != .orderedSame {
                return comparison == .orderedAscending
            }
        case .path:
            break
        }
        return lhs.url.path.localizedStandardCompare(rhs.url.path) == .orderedAscending
    }
}
