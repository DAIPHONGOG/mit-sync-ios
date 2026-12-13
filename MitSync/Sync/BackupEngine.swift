import Foundation
import Network
import UIKit

/// Động cơ sao lưu ảnh & video cho iOS: đối chiếu SHA-256 theo lô, tải tuần tự kèm tiến độ MB, dọn file tạm ngay lập tức.
@MainActor
final class BackupEngine: ObservableObject {
    static let shared = BackupEngine()

    @Published var progress = LiveSyncProgress()

    private let prefs = PrefsStore.shared
    private let db = SyncDatabase.shared
    private let api = MitApiClient.sharedInstance
    private let scanner = PhotoLibraryScanner.shared

    private var activeTask: Task<Bool, Never>?

    var isRunning: Bool {
        progress.running
    }

    func startSync(manualItems: [PhoneMediaItem]? = nil, isBackground: Bool = false) {
        if activeTask != nil && progress.running { return }
        activeTask = Task { [weak self] in
            guard let self else { return false }
            let ok = await self.runSync(manualItems: manualItems, isBackground: isBackground)
            self.activeTask = nil
            return ok
        }
    }

    func runAndAwaitSync(isBackground: Bool) async -> Bool {
        if let activeTask, progress.running {
            return await activeTask.value
        }
        let task = Task { [weak self] () -> Bool in
            guard let self else { return false }
            let ok = await self.runSync(manualItems: nil, isBackground: isBackground)
            self.activeTask = nil
            return ok
        }
        activeTask = task
        return await task.value
    }

    func cancelSync() {
        activeTask?.cancel()
        activeTask = nil
        progress.running = false
        progress.lastMessage = "Đã tạm dừng đồng bộ theo yêu cầu."
    }

    /// Tự động đẩy các ảnh/video Zalo nặng được chuyển từ Share Extension qua App Group.
    func drainSharedQueue() async {
        guard prefs.isLoggedIn, !progress.running else { return }
        let queued = SharedUploadQueue.shared.pendingItems()
        guard !queued.isEmpty else { return }

        progress = LiveSyncProgress(running: true, phase: "Đang tải \(queued.count) tệp chuyển từ Zalo...")
        do {
            let endpoint = try await api.resolveEndpoint()
            progress.routeLabel = endpoint.label
            var uploaded = 0
            var failed = 0

            for (idx, entry) in queued.enumerated() {
                let meta = entry.meta
                let step = idx + 1
                progress.current = step
                progress.total = queued.count
                progress.currentFile = meta.originalFileName
                progress.currentFileBytesSent = 0
                progress.currentFileBytesTotal = meta.sizeBytes
                progress.phase = "Đang tải tệp Zalo \(step)/\(queued.count) (\(endpoint.label))..."

                do {
                    try await api.uploadMediaFile(
                        fileURL: entry.fileURL,
                        fileName: meta.originalFileName,
                        mimeType: meta.mimeType,
                        sizeBytes: meta.sizeBytes,
                        takenDateYMD: MediaFormatters.formatDateYMD(millis: meta.takenMillis),
                        albumId: prefs.targetAlbumId,
                        caption: meta.caption,
                        endpoint: endpoint,
                        onProgress: { [weak self] sent, total in
                            Task { @MainActor [weak self] in
                                self?.progress.currentFileBytesSent = sent
                                self?.progress.currentFileBytesTotal = total
                            }
                        }
                    )
                    SharedUploadQueue.shared.remove(id: meta.id)
                    uploaded += 1
                } catch {
                    failed += 1
                }
            }

            prefs.lastSyncAt = Int64(Date().timeIntervalSince1970 * 1000.0)
            progress = LiveSyncProgress(
                running: false,
                routeLabel: endpoint.label,
                current: queued.count,
                total: queued.count,
                uploadedCount: uploaded,
                failedCount: failed,
                lastMessage: "Đã tải xong \(uploaded)/\(queued.count) tệp từ hàng đợi Zalo!"
            )
        } catch {
            progress = LiveSyncProgress(running: false, lastMessage: error.localizedDescription)
        }
    }

    private func runSync(manualItems: [PhoneMediaItem]?, isBackground: Bool) async -> Bool {
        guard prefs.isLoggedIn else { return true }

        // Kiểm tra ràng buộc Wi-Fi / Đang sạc khi chạy tự động nền
        if isBackground {
            if prefs.wifiOnly, !(await NetworkCheck.isOnWiFi()) {
                return true
            }
            if prefs.chargingOnly {
                UIDevice.current.isBatteryMonitoringEnabled = true
                let st = UIDevice.current.batteryState
                if st != .charging && st != .full {
                    return true
                }
            }
        }

        let selectedAlbums = prefs.selectedAlbumIds
        let extBookmarks = prefs.externalFolders
        let isManual = manualItems != nil && !(manualItems?.isEmpty ?? true)
        if !isManual && selectedAlbums.isEmpty && extBookmarks.isEmpty {
            progress = LiveSyncProgress(running: false, lastMessage: "Hãy chọn ít nhất 1 album hoặc thư mục trước khi đồng bộ.")
            return true
        }

        progress = LiveSyncProgress(running: true, phase: "Đang tìm đường truyền tốt nhất...")

        do {
            let endpoint = try await api.resolveEndpoint()
            progress.routeLabel = endpoint.label
            progress.phase = "Đang quét ảnh & video trên iPhone..."

            // 1. Thu thập danh sách mục tiêu
            let targets: [PhoneMediaItem]
            if let manualItems, !manualItems.isEmpty {
                targets = manualItems
            } else {
                let includeVideos = prefs.includeVideos
                let photoItems = await Task.detached(priority: .utility) {
                    PhotoLibraryScanner.shared.scanMediaItems(albumIds: selectedAlbums, includeVideos: includeVideos)
                }.value
                let extItems = await Task.detached(priority: .utility) {
                    PhotoLibraryScanner.shared.scanExternalFolders(extBookmarks, includeVideos: includeVideos).0
                }.value
                let maxVideoBytes: Int64 = prefs.maxVideoMb <= 0
                    ? Int64.max
                    : Int64(prefs.maxVideoMb) * 1024 * 1024

                var merged: [PhoneMediaItem] = []
                var seen = Set<String>()
                for item in (photoItems + extItems) {
                    if seen.contains(item.id) { continue }
                    if item.isVideo && item.sizeBytes > 0 && item.sizeBytes > maxVideoBytes { continue }
                    seen.insert(item.id)
                    merged.append(item)
                }
                targets = merged.sorted { $0.takenMillis > $1.takenMillis }
            }

            try Task.checkCancellation()

            // 2. Đồng bộ metadata vào SQLite cục bộ
            let existingRows = await db.fetchAll()
            let existingMap = Dictionary(uniqueKeysWithValues: existingRows.map { ($0.assetId, $0) })
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)

            let records: [SyncedMediaRecord] = targets.map { item in
                if var prev = existingMap[item.id] {
                    prev.updatedAt = nowMs
                    return SyncedMediaRecord(
                        assetId: item.id,
                        sourceType: item.isExternalFile ? "files" : "photos",
                        bucketId: item.bucketId,
                        bucketName: item.bucketName,
                        fileName: item.fileName,
                        mimeType: item.mimeType,
                        sizeBytes: item.sizeBytes,
                        takenMillis: item.takenMillis,
                        sha256: prev.sha256,
                        status: prev.status,
                        lastError: prev.lastError,
                        updatedAt: nowMs
                    )
                }
                return SyncedMediaRecord(
                    assetId: item.id,
                    sourceType: item.isExternalFile ? "files" : "photos",
                    bucketId: item.bucketId,
                    bucketName: item.bucketName,
                    fileName: item.fileName,
                    mimeType: item.mimeType,
                    sizeBytes: item.sizeBytes,
                    takenMillis: item.takenMillis,
                    sha256: "",
                    status: .pending,
                    lastError: "",
                    updatedAt: nowMs
                )
            }
            await db.upsertBatch(records)

            let itemById = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0) })
            let needWork = records.filter { $0.status != .synced }
            if needWork.isEmpty {
                prefs.lastSyncAt = nowMs
                progress = LiveSyncProgress(
                    running: false,
                    routeLabel: endpoint.label,
                    lastMessage: "Tất cả ảnh & video đã được sao lưu đầy đủ."
                )
                return true
            }

            // 3. Đối chiếu SHA-256 (tính mới cho các tệp chưa có hash trong cache)
            progress.phase = "Đang đối chiếu mã SHA-256 chống trùng..."
            progress.total = needWork.count
            progress.current = 0

            var hashById: [String: String] = [:]

            for rec in needWork {
                if rec.sha256.count == 64 {
                    hashById[rec.assetId] = rec.sha256
                }
            }

            // Kiểm tra trước nhóm đã có hash trong SQLite
            var alreadyOnServer = Set<String>()
            if !hashById.isEmpty {
                let known = try await api.checkExistingHashes(Array(Set(hashById.values)), endpoint: endpoint)
                alreadyOnServer.formUnion(known)
                if !known.isEmpty {
                    await db.markSyncedByHashes(known)
                }
            }

            // Danh sách tệp thực sự cần xử lý (xuất tạm + băm + check hash + upload luôn để không phải xuất 2 lần!)
            let queue = needWork.filter { rec in
                guard let sha = hashById[rec.assetId] else { return true }
                return !alreadyOnServer.contains(sha)
            }
            var skippedCount = needWork.count - queue.count
            var uploadedCount = 0
            var failedCount = 0
            let targetAlbum = prefs.targetAlbumId
            let bookmarks = prefs.externalFolders

            for (idx, rec) in queue.enumerated() {
                if Task.isCancelled {
                    progress.running = false
                    progress.lastMessage = "Đã tạm dừng đồng bộ."
                    return false
                }
                guard let item = itemById[rec.assetId] else { continue }
                let step = idx + 1
                progress.current = step
                progress.total = queue.count
                progress.currentFile = item.fileName
                progress.currentFileBytesSent = 0
                progress.currentFileBytesTotal = item.sizeBytes
                progress.uploadedCount = uploadedCount
                progress.skippedCount = skippedCount
                progress.failedCount = failedCount

                var exportedTempURL: URL?
                var scopedRootURL: URL?
                defer {
                    if let tmp = exportedTempURL {
                        try? FileManager.default.removeItem(at: tmp)
                    }
                    scopedRootURL?.stopAccessingSecurityScopedResource()
                }

                do {
                    progress.phase = item.isVideo
                        ? "Đang chuẩn bị video (\(endpoint.label))..."
                        : "Đang chuẩn bị ảnh (\(endpoint.label))..."

                    let uploadURL: URL
                    let finalName: String
                    let finalMime: String
                    let finalSize: Int64

                    var tempPickedCleanupURL: URL?
                    switch item.source {
                    case .photoLibrary(let localId):
                        let exported = try await scanner.exportOriginalFile(assetId: localId)
                        exportedTempURL = exported.fileURL
                        uploadURL = exported.fileURL
                        finalName = exported.fileName
                        finalMime = exported.mimeType
                        finalSize = exported.sizeBytes
                    case .externalFile(let bmId, let fileURL):
                        if let bm = bookmarks.first(where: { $0.id == bmId }) {
                            var stale = false
                            if let root = try? URL(resolvingBookmarkData: bm.bookmarkData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
                               root.startAccessingSecurityScopedResource() {
                                scopedRootURL = root
                            }
                        }
                        uploadURL = fileURL
                        finalName = item.fileName
                        finalMime = item.mimeType
                        finalSize = item.sizeBytes
                    case .temporaryPickedFile(let fileURL):
                        tempPickedCleanupURL = fileURL
                        uploadURL = fileURL
                        finalName = item.fileName
                        finalMime = item.mimeType
                        finalSize = item.sizeBytes
                    }
                    defer {
                        if let cleanup = tempPickedCleanupURL {
                            try? FileManager.default.removeItem(at: cleanup)
                        }
                    }

                    // Kiểm tra giới hạn video trên kích thước thực sau khi xuất
                    let maxVideoBytes: Int64 = prefs.maxVideoMb <= 0
                        ? Int64.max
                        : Int64(prefs.maxVideoMb) * 1024 * 1024
                    if item.isVideo && !isManual && finalSize > maxVideoBytes {
                        skippedCount += 1
                        continue
                    }

                    // Tính SHA-256 và đối chiếu với server nếu chưa từng có hash
                    let sha: String
                    if rec.sha256.count == 64 {
                        sha = rec.sha256
                    } else {
                        let computed = try await Task.detached(priority: .utility) {
                            try MediaFormatters.computeSHA256(fileURL: uploadURL)
                        }.value
                        sha = computed
                        await db.updateHash(assetId: rec.assetId, sha256: computed)
                        let serverHas = try await api.checkExistingHashes([computed], endpoint: endpoint)
                        if serverHas.contains(computed) {
                            await db.updateStatus(assetId: rec.assetId, status: .synced)
                            skippedCount += 1
                            progress.skippedCount = skippedCount
                            continue
                        }
                    }
                    _ = sha

                    progress.phase = item.isVideo
                        ? "Đang tải video (\(endpoint.label))..."
                        : "Đang tải ảnh (\(endpoint.label))..."
                    progress.currentFileBytesTotal = finalSize
                    await db.updateStatus(assetId: rec.assetId, status: .uploading)

                    try await api.uploadMediaFile(
                        fileURL: uploadURL,
                        fileName: finalName,
                        mimeType: finalMime,
                        sizeBytes: finalSize,
                        takenDateYMD: MediaFormatters.formatDateYMD(millis: item.takenMillis),
                        albumId: targetAlbum,
                        endpoint: endpoint,
                        onProgress: { [weak self] sent, total in
                            Task { @MainActor [weak self] in
                                self?.progress.currentFileBytesSent = sent
                                self?.progress.currentFileBytesTotal = total
                            }
                        }
                    )
                    await db.updateStatus(assetId: rec.assetId, status: .synced)
                    uploadedCount += 1
                    progress.uploadedCount = uploadedCount
                } catch let err as MitApiError {
                    if case .unauthorized(let msg) = err {
                        prefs.clearSession()
                        progress = LiveSyncProgress(running: false, lastMessage: msg)
                        return false
                    }
                    await db.updateStatus(assetId: rec.assetId, status: .failed, error: err.localizedDescription)
                    failedCount += 1
                    progress.failedCount = failedCount
                } catch {
                    if error is CancellationError {
                        progress.running = false
                        progress.lastMessage = "Đã tạm dừng đồng bộ."
                        return false
                    }
                    await db.updateStatus(assetId: rec.assetId, status: .failed, error: error.localizedDescription)
                    failedCount += 1
                    progress.failedCount = failedCount
                }
            }

            prefs.lastSyncAt = Int64(Date().timeIntervalSince1970 * 1000.0)
            var parts = ["Hoàn tất: đã tải \(uploadedCount) tệp mới"]
            if skippedCount > 0 { parts.append("bỏ qua \(skippedCount) tệp đã có") }
            if failedCount > 0 { parts.append("\(failedCount) lỗi") }

            progress = LiveSyncProgress(
                running: false,
                routeLabel: endpoint.label,
                current: queue.count,
                total: queue.count,
                uploadedCount: uploadedCount,
                skippedCount: skippedCount,
                failedCount: failedCount,
                lastMessage: parts.joined(separator: " · ")
            )
            return failedCount == 0 || uploadedCount > 0
        } catch let err as MitApiError {
            if case .unauthorized(let msg) = err {
                prefs.clearSession()
                progress = LiveSyncProgress(running: false, lastMessage: msg)
                return false
            }
            progress = LiveSyncProgress(running: false, lastMessage: err.localizedDescription)
            return false
        } catch {
            progress = LiveSyncProgress(running: false, lastMessage: error.localizedDescription)
            return false
        }
    }
}

extension MitApiClient {
    static let sharedInstance = MitApiClient(prefs: .shared)
}

enum NetworkCheck {
    static func isOnWiFi() async -> Bool {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "store.khanhhuyen.mitsync.netcheck")
            monitor.pathUpdateHandler = { path in
                monitor.cancel()
                cont.resume(returning: path.status == .satisfied && path.usesInterfaceType(.wifi))
            }
            monitor.start(queue: queue)
        }
    }
}
