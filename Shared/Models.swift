import Foundation

enum AppConstants {
    static let appGroupId = "group.store.khanhhuyen.mitsync"
    static let keychainService = "store.khanhhuyen.mitsync.auth"
    static let defaultLanURL = "http://192.168.5.200:3000"
    static let defaultPublicURL = "https://khanhhuyen.store"
    static let defaultSiteTitle = "Album Bé Mít"

    static let bgRefreshIdentifier = "store.khanhhuyen.mitsync.refresh"
    static let bgProcessingIdentifier = "store.khanhhuyen.mitsync.processing"

    /// ID cho Album thông minh tự gom ảnh & video tải về từ Zalo / mạng xã hội trong Thư viện Ảnh iPhone
    static let virtualZaloSavedAlbumId = "virtual:zalo_saved_apps"

    /// Video / file > 20 MB switches to resumable 8 MB chunks (/api/photos/upload-chunk)
    static let chunkUploadThresholdBytes: Int64 = 20 * 1024 * 1024
    static let chunkSizeBytes: Int = 8 * 1024 * 1024
}

struct ServerAlbum: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let isPrivate: Bool

    init(id: String, name: String, isPrivate: Bool = false) {
        self.id = id
        self.name = name
        self.isPrivate = isPrivate
    }
}

struct ResolvedEndpoint: Equatable, Sendable {
    let baseURL: String
    let isLan: Bool
    let label: String
}

struct LoginResponse: Sendable {
    let token: String
    let username: String
    let displayName: String
    let role: String
    let siteTitle: String
    let albums: [ServerAlbum]
    let endpoint: ResolvedEndpoint
}

struct SummaryResponse: Sendable {
    let totalServerPhotos: Int
    let siteTitle: String
    let albums: [ServerAlbum]
    let endpoint: ResolvedEndpoint
}

enum SyncStatus: String, Codable, Sendable {
    case pending = "PENDING"
    case uploading = "UPLOADING"
    case synced = "SYNCED"
    case failed = "FAILED"
}

struct SyncedMediaRecord: Identifiable, Sendable {
    let assetId: String
    let sourceType: String // "photos" | "files"
    let bucketId: String
    let bucketName: String
    let fileName: String
    let mimeType: String
    let sizeBytes: Int64
    let takenMillis: Int64
    var sha256: String
    var status: SyncStatus
    var lastError: String
    var updatedAt: Int64

    var id: String { assetId }
}

struct LiveSyncProgress: Equatable, Sendable {
    var running: Bool = false
    var phase: String = ""
    var routeLabel: String = ""
    var current: Int = 0
    var total: Int = 0
    var currentFile: String = ""
    var currentFileBytesSent: Int64 = 0
    var currentFileBytesTotal: Int64 = 0
    var uploadedCount: Int = 0
    var skippedCount: Int = 0
    var failedCount: Int = 0
    var lastMessage: String = ""
}

struct ExternalFolderBookmark: Identifiable, Codable, Hashable {
    let id: String
    let displayName: String
    let bookmarkData: Data
}

struct ExternalFolderInfo: Identifiable, Hashable {
    let id: String
    let displayName: String
    let itemCount: Int
    let videoCount: Int
}
