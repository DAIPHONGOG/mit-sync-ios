import Combine
import Foundation
import Photos
import SwiftUI

enum MediaFilterTab: String, CaseIterable, Identifiable {
    case all = "Tất cả"
    case zaloAndApps = "Zalo & App"
    case videos = "Video"
    case unsynced = "Chưa sao lưu"

    var id: String { rawValue }
}

@MainActor
final class MainViewModel: ObservableObject {
    @Published var isLoggedIn: Bool
    @Published var isLoading = false
    @Published var errorMessage = ""
    @Published var infoMessage = ""

    @Published var lanURL: String
    @Published var publicURL: String
    @Published var username: String
    @Published var displayName: String
    @Published var role: String
    @Published var siteTitle: String
    @Published var activeRouteLabel: String
    @Published var totalServerPhotos = 0
    @Published var serverAlbums: [ServerAlbum]
    @Published var targetAlbumId: String

    @Published var photoAuthStatus: PHAuthorizationStatus
    @Published var phoneMedia: [PhoneMediaItem] = []
    @Published var albums: [PhoneAlbumBucket] = []
    @Published var selectedAlbumIds: Set<String>
    @Published var externalFolders: [ExternalFolderInfo] = []
    @Published var statusByAssetId: [String: SyncStatus] = [:]
    @Published var selectedManualIds: Set<String> = []
    @Published var mediaFilter: MediaFilterTab = .all
    @Published var queuedShareCount: Int = 0

    @Published var autoBackupEnabled: Bool
    @Published var wifiOnly: Bool
    @Published var chargingOnly: Bool
    @Published var includeVideos: Bool
    @Published var maxVideoMb: Int
    @Published var lastSyncAt: Int64
    @Published var liveProgress: LiveSyncProgress = LiveSyncProgress()

    private let prefs = PrefsStore.shared
    private let db = SyncDatabase.shared
    private let api = MitApiClient.sharedInstance
    private let scanner = PhotoLibraryScanner.shared
    private let engine = BackupEngine.shared
    private var cancellables = Set<AnyCancellable>()

    init() {
        self.isLoggedIn = prefs.isLoggedIn
        self.lanURL = prefs.lanURL
        self.publicURL = prefs.publicURL
        self.username = prefs.username
        self.displayName = prefs.displayName
        self.role = prefs.role
        self.siteTitle = prefs.siteTitle
        self.activeRouteLabel = prefs.lastActiveRoute
        self.serverAlbums = prefs.cachedAlbums
        self.targetAlbumId = prefs.targetAlbumId
        self.selectedAlbumIds = prefs.selectedAlbumIds
        self.autoBackupEnabled = prefs.autoBackupEnabled
        self.wifiOnly = prefs.wifiOnly
        self.chargingOnly = prefs.chargingOnly
        self.includeVideos = prefs.includeVideos
        self.maxVideoMb = prefs.maxVideoMb
        self.lastSyncAt = prefs.lastSyncAt
        self.photoAuthStatus = scanner.authorizationStatus()

        engine.$progress
            .receive(on: DispatchQueue.main)
            .sink { [weak self] prog in
                guard let self else { return }
                self.liveProgress = prog
                if !prog.routeLabel.isEmpty {
                    self.activeRouteLabel = prog.routeLabel
                }
                self.lastSyncAt = self.prefs.lastSyncAt
                self.isLoggedIn = self.prefs.isLoggedIn
                if !prog.running {
                    Task { await self.reloadStatusesFromDB() }
                }
            }
            .store(in: &cancellables)
    }

    var hasPhotoPermission: Bool {
        photoAuthStatus == .authorized || photoAuthStatus == .limited
    }

    var filteredPhoneMedia: [PhoneMediaItem] {
        switch mediaFilter {
        case .all:
            return phoneMedia
        case .zaloAndApps:
            return phoneMedia.filter(\.isFromZaloOrExternalApp)
        case .videos:
            return phoneMedia.filter(\.isVideo)
        case .unsynced:
            return phoneMedia.filter { statusByAssetId[$0.id] != .synced }
        }
    }

    func countForFilter(_ tab: MediaFilterTab) -> Int {
        switch tab {
        case .all: return phoneMedia.count
        case .zaloAndApps: return phoneMedia.filter(\.isFromZaloOrExternalApp).count
        case .videos: return phoneMedia.filter(\.isVideo).count
        case .unsynced: return phoneMedia.filter { statusByAssetId[$0.id] != .synced }.count
        }
    }

    func onAppearLoad() async {
        photoAuthStatus = scanner.authorizationStatus()
        queuedShareCount = SharedUploadQueue.shared.pendingCount()
        await reloadStatusesFromDB()
        if isLoggedIn {
            await refreshServerSummary()
            if hasPhotoPermission {
                await scanPhoneMedia()
            } else if photoAuthStatus == .notDetermined {
                await requestPhotoPermission()
            }
            if queuedShareCount > 0 {
                await engine.drainSharedQueue()
                queuedShareCount = SharedUploadQueue.shared.pendingCount()
                await refreshServerSummary()
            }
            BackgroundSyncManager.shared.applySchedule()
        }
    }

    func handleIncomingURL(_ url: URL) {
        if url.host == "process-queue" {
            Task {
                await engine.drainSharedQueue()
                queuedShareCount = SharedUploadQueue.shared.pendingCount()
                await refreshServerSummary()
            }
        }
    }

    func requestPhotoPermission() async {
        let status = await scanner.requestPermission()
        photoAuthStatus = status
        if status == .authorized || status == .limited {
            await scanPhoneMedia()
            BackgroundSyncManager.shared.applySchedule()
        }
    }

    func clearMessages() {
        errorMessage = ""
        infoMessage = ""
    }

    func parsePastedConfig(_ raw: String) -> (lan: String, pub: String, user: String)? {
        guard let data = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let lan = (obj["lanUrl"] as? String) ?? prefs.lanURL
        let pub = (obj["publicUrl"] as? String) ?? prefs.publicURL
        let user = (obj["username"] as? String) ?? ""
        return (lan, pub, user)
    }

    func login(lanURL: String, publicURL: String, username: String, password: String) async {
        isLoading = true
        errorMessage = ""
        infoMessage = ""
        do {
            let res = try await api.login(lanURL: lanURL, publicURL: publicURL, username: username, password: password)
            prefs.lanURL = lanURL
            prefs.publicURL = publicURL
            prefs.token = res.token
            prefs.username = res.username
            prefs.displayName = res.displayName
            prefs.role = res.role
            prefs.siteTitle = res.siteTitle
            prefs.cachedAlbums = res.albums

            self.isLoggedIn = true
            self.isLoading = false
            self.lanURL = prefs.lanURL
            self.publicURL = prefs.publicURL
            self.username = res.username
            self.displayName = res.displayName
            self.role = res.role
            self.siteTitle = res.siteTitle
            self.serverAlbums = res.albums
            self.activeRouteLabel = res.endpoint.label
            self.infoMessage = "Kết nối thành công qua \(res.endpoint.label)"

            await refreshServerSummary()
            if !hasPhotoPermission {
                await requestPhotoPermission()
            } else {
                await scanPhoneMedia()
            }
        } catch {
            self.isLoading = false
            self.errorMessage = error.localizedDescription
        }
    }

    func refreshServerSummary() async {
        guard prefs.isLoggedIn else { return }
        do {
            let summary = try await api.fetchSummary()
            prefs.cachedAlbums = summary.albums
            prefs.siteTitle = summary.siteTitle
            self.totalServerPhotos = summary.totalServerPhotos
            self.siteTitle = summary.siteTitle
            self.serverAlbums = summary.albums
            self.activeRouteLabel = summary.endpoint.label
        } catch let err as MitApiError {
            if case .unauthorized(let msg) = err {
                prefs.clearSession()
                self.isLoggedIn = false
                self.errorMessage = msg
            }
        } catch {
            // Đang ngoại tuyến — giữ dữ liệu cache
        }
    }

    func reloadStatusesFromDB() async {
        self.statusByAssetId = await db.fetchStatusMap()
    }

    func scanPhoneMedia() async {
        let includeVid = prefs.includeVideos
        let bookmarks = prefs.externalFolders
        let result = await Task.detached(priority: .userInitiated) { () -> ([PhoneAlbumBucket], [PhoneMediaItem], [ExternalFolderInfo]) in
            let scanner = PhotoLibraryScanner.shared
            let albumList = scanner.scanAlbums(includeVideos: includeVid)
            let photoItems = scanner.scanMediaItems(albumIds: nil, includeVideos: includeVid, limit: 1500)
            let (extItems, extInfos) = scanner.scanExternalFolders(bookmarks, includeVideos: includeVid)
            var merged: [PhoneMediaItem] = []
            var seen = Set<String>()
            for it in (photoItems + extItems) {
                if seen.contains(it.id) { continue }
                seen.insert(it.id)
                merged.append(it)
            }
            merged.sort { $0.takenMillis > $1.takenMillis }
            return (albumList, merged, extInfos)
        }.value

        self.albums = result.0
        self.phoneMedia = result.1
        self.externalFolders = result.2

        // Lần đầu dùng: tự chọn Gần đây / Camera và các album Zalo nếu có
        if prefs.selectedAlbumIds.isEmpty && !result.0.isEmpty {
            let defaults = Set(result.0.filter { $0.isCameraRoll || $0.isZalo }.map(\.id))
            if !defaults.isEmpty {
                prefs.selectedAlbumIds = defaults
                self.selectedAlbumIds = defaults
            }
        }
        await reloadStatusesFromDB()
    }

    func selectAllZaloAlbums() {
        var zaloIds = albums.filter(\.isZalo).map(\.id)
        if !zaloIds.contains(AppConstants.virtualZaloSavedAlbumId) {
            zaloIds.append(AppConstants.virtualZaloSavedAlbumId)
        }
        var next = selectedAlbumIds
        next.formUnion(zaloIds)
        prefs.selectedAlbumIds = next
        selectedAlbumIds = next
        if !includeVideos {
            prefs.includeVideos = true
            includeVideos = true
        }
        let foundCount = albums.first(where: { $0.id == AppConstants.virtualZaloSavedAlbumId })?.itemCount ?? 0
        if foundCount > 0 {
            infoMessage = "Đã bật đồng bộ mục Ảnh & Video lưu từ Zalo / App (\(foundCount) tệp tìm thấy trên iPhone)!"
        } else {
            infoMessage = "Đã bật tự động theo dõi ảnh & video lưu từ Zalo! Khi bạn bấm Lưu ảnh/video trong Zalo, Mít Sync sẽ tự động nhận diện."
        }
        BackgroundSyncManager.shared.applySchedule()
        Task { await scanPhoneMedia() }
    }

    /// Tải ngay nhiều tệp ảnh/video lẻ người dùng chọn trực tiếp từ ứng dụng Tệp (VD: video HD Zalo lưu trong Tệp).
    func uploadPickedMediaFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        var pickedItems: [PhoneMediaItem] = []
        for srcURL in urls {
            let ext = srcURL.pathExtension.lowercased()
            let isVid = MediaFormatters.supportedVideoExts.contains(ext)
            let isImg = MediaFormatters.supportedImageExts.contains(ext)
            guard isVid || isImg else { continue }

            let safeName = srcURL.lastPathComponent.isEmpty ? "zalo_file.\(ext)" : srcURL.lastPathComponent
            let tempCopy = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked_\(UUID().uuidString)_\(safeName)")
            do {
                if FileManager.default.fileExists(atPath: tempCopy.path) {
                    try? FileManager.default.removeItem(at: tempCopy)
                }
                try FileManager.default.copyItem(at: srcURL, to: tempCopy)
                let attrs = try? FileManager.default.attributesOfItem(atPath: tempCopy.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                let date = (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date) ?? Date()
                let takenMs = Int64(date.timeIntervalSince1970 * 1000.0)
                let mime = MediaFormatters.inferMimeType(fileName: safeName, isVideo: isVid)

                pickedItems.append(
                    PhoneMediaItem(
                        id: "picked:\(UUID().uuidString)",
                        source: .temporaryPickedFile(fileURL: tempCopy),
                        bucketId: "picked_files",
                        bucketName: "Tệp đã chọn",
                        relativePath: safeName,
                        fileName: safeName,
                        mimeType: mime,
                        sizeBytes: size,
                        takenMillis: takenMs,
                        isVideo: isVid,
                        isFromZaloOrExternalApp: true
                    )
                )
            } catch {
                continue
            }
        }

        guard !pickedItems.isEmpty else {
            errorMessage = "Không đọc được tệp ảnh/video đã chọn từ ứng dụng Tệp."
            return
        }
        infoMessage = "Đang tải thẳng \(pickedItems.count) tệp từ ứng dụng Tệp lên \(siteTitle)..."
        engine.startSync(manualItems: pickedItems, isBackground: false)
    }

    func selectAllUnsyncedInCurrentFilter() {
        let candidates = filteredPhoneMedia.filter { statusByAssetId[$0.id] != .synced }.map(\.id)
        if candidates.isEmpty {
            infoMessage = "Tất cả tệp trong danh sách đang xem đều đã được sao lưu!"
            return
        }
        selectedManualIds.formUnion(candidates)
    }

    func addExternalFolder(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmarkData = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            let name = url.lastPathComponent.isEmpty ? "Thư mục ngoài" : url.lastPathComponent
            let entry = ExternalFolderBookmark(id: UUID().uuidString, displayName: name, bookmarkData: bookmarkData)
            var list = prefs.externalFolders
            list.removeAll { $0.displayName == name }
            list.append(entry)
            prefs.externalFolders = list
            if !includeVideos {
                prefs.includeVideos = true
                includeVideos = true
            }
            infoMessage = "Đã gắn thư mục \"\(name)\" từ ứng dụng Tệp vào danh sách sao lưu!"
            BackgroundSyncManager.shared.applySchedule()
            Task { await scanPhoneMedia() }
        } catch {
            errorMessage = "Không thể lưu quyền truy cập thư mục: \(error.localizedDescription)"
        }
    }

    func removeExternalFolder(id: String) {
        var list = prefs.externalFolders
        list.removeAll { $0.id == id }
        prefs.externalFolders = list
        BackgroundSyncManager.shared.applySchedule()
        Task { await scanPhoneMedia() }
    }

    func toggleAlbum(_ albumId: String) {
        var next = selectedAlbumIds
        if next.contains(albumId) { next.remove(albumId) } else { next.insert(albumId) }
        prefs.selectedAlbumIds = next
        selectedAlbumIds = next
        BackgroundSyncManager.shared.applySchedule()
    }

    func toggleManualSelection(_ assetId: String) {
        if selectedManualIds.contains(assetId) {
            selectedManualIds.remove(assetId)
        } else {
            selectedManualIds.insert(assetId)
        }
    }

    func uploadSelectedManual() {
        let picked = phoneMedia.filter { selectedManualIds.contains($0.id) }
        guard !picked.isEmpty else { return }
        selectedManualIds.removeAll()
        infoMessage = "Đang tải lên \(picked.count) tệp đã chọn..."
        engine.startSync(manualItems: picked, isBackground: false)
    }

    func syncNow() {
        if selectedAlbumIds.isEmpty && externalFolders.isEmpty {
            errorMessage = "Hãy chọn ít nhất 1 album hoặc thư mục trước khi đồng bộ."
            return
        }
        clearMessages()
        engine.startSync(manualItems: nil, isBackground: false)
    }

    func cancelSync() {
        engine.cancelSync()
    }

    func setAutoBackup(_ enabled: Bool) {
        prefs.autoBackupEnabled = enabled
        autoBackupEnabled = enabled
        BackgroundSyncManager.shared.applySchedule()
    }

    func setWifiOnly(_ enabled: Bool) {
        prefs.wifiOnly = enabled
        wifiOnly = enabled
        BackgroundSyncManager.shared.applySchedule()
    }

    func setChargingOnly(_ enabled: Bool) {
        prefs.chargingOnly = enabled
        chargingOnly = enabled
        BackgroundSyncManager.shared.applySchedule()
    }

    func setIncludeVideos(_ enabled: Bool) {
        prefs.includeVideos = enabled
        includeVideos = enabled
        BackgroundSyncManager.shared.applySchedule()
        Task { await scanPhoneMedia() }
    }

    func setMaxVideoMb(_ mb: Int) {
        prefs.maxVideoMb = mb
        maxVideoMb = prefs.maxVideoMb
    }

    func setTargetAlbum(_ albumId: String) {
        prefs.targetAlbumId = albumId
        targetAlbumId = albumId
    }

    func updateServerURLs(lan: String, pub: String) async {
        prefs.lanURL = lan
        prefs.publicURL = pub
        lanURL = prefs.lanURL
        publicURL = prefs.publicURL
        infoMessage = "Đã lưu địa chỉ máy chủ. Đang kiểm tra kết nối..."
        await refreshServerSummary()
    }

    func resetLocalCache() async {
        await db.clearAll()
        statusByAssetId = [:]
        infoMessage = "Đã xóa bộ nhớ đệm trạng thái. Lần đồng bộ tới sẽ đối chiếu lại SHA-256 với máy chủ."
    }

    func logout() async {
        await api.logout()
        prefs.clearSession()
        BackgroundSyncManager.shared.applySchedule()
        isLoggedIn = false
        autoBackupEnabled = false
        displayName = ""
        role = ""
        infoMessage = "Đã đăng xuất khỏi thiết bị này."
    }

    func syncedCountForSelectedScope() -> (synced: Int, total: Int) {
        let selectedAlbumCount = albums
            .filter { selectedAlbumIds.contains($0.id) }
            .map(\.itemCount)
            .max() ?? 0
        let extCount = externalFolders.reduce(0) { $0 + $1.itemCount }
        let total = max(selectedAlbumCount + extCount, phoneMedia.filter { $0.isExternalFile || selectedAlbumIds.contains($0.bucketId) }.count)
        let synced = statusByAssetId.values.filter { $0 == .synced }.count
        return (min(synced, total), total)
    }
}
