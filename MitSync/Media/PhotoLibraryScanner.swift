import AVFoundation
import Foundation
import Photos
import UIKit

enum MediaSource: Equatable, Hashable {
    case photoLibrary(localIdentifier: String)
    case externalFile(bookmarkId: String, fileURL: URL)
    case temporaryPickedFile(fileURL: URL)
}

struct PhoneMediaItem: Identifiable, Hashable {
    let id: String // PHAsset.localIdentifier or "file:<bookmarkId>:<relPath>"
    let source: MediaSource
    let bucketId: String
    let bucketName: String
    let relativePath: String
    let fileName: String
    let mimeType: String
    let sizeBytes: Int64
    let takenMillis: Int64
    let isVideo: Bool
    let isFromZaloOrExternalApp: Bool

    var isExternalFile: Bool {
        switch source {
        case .externalFile, .temporaryPickedFile: return true
        case .photoLibrary: return false
        }
    }
}

struct PhoneAlbumBucket: Identifiable, Hashable {
    let id: String // PHAssetCollection.localIdentifier
    let name: String
    let subtitle: String
    let itemCount: Int
    let photoCount: Int
    let videoCount: Int
    let isZalo: Bool
    let isCameraRoll: Bool
    let latestAssetId: String?
}

/// Quét thư viện ảnh/video trên iPhone (PhotoKit) và thư mục ngoài (Files / iCloud Drive).
final class PhotoLibraryScanner {
    static let shared = PhotoLibraryScanner()

    private let imageManager = PHCachingImageManager()

    func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestPermission() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// Quét tất cả Smart Albums + User Albums + Album thông minh tự tách Ảnh & Video lưu từ Zalo / Mạng xã hội.
    func scanAlbums(includeVideos: Bool) -> [PhoneAlbumBucket] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else { return [] }

        var buckets: [PhoneAlbumBucket] = []
        var seenIds = Set<String>()

        // 1. Tạo Album thông minh gom riêng Ảnh & Video tải về từ Zalo / Messenger / App ngoài
        let savedZaloAssets = fetchSavedFromAppsAssets(includeVideos: includeVideos)
        if !savedZaloAssets.isEmpty {
            let videoCount = savedZaloAssets.filter { $0.mediaType == .video }.count
            let photoCount = savedZaloAssets.count - videoCount
            buckets.append(
                PhoneAlbumBucket(
                    id: AppConstants.virtualZaloSavedAlbumId,
                    name: "Ảnh & Video lưu từ Zalo / App",
                    subtitle: "Tự động tách tệp tải về từ Zalo, Messenger...",
                    itemCount: savedZaloAssets.count,
                    photoCount: photoCount,
                    videoCount: videoCount,
                    isZalo: true,
                    isCameraRoll: false,
                    latestAssetId: savedZaloAssets.first?.localIdentifier
                )
            )
            seenIds.insert(AppConstants.virtualZaloSavedAlbumId)
        }

        let smartSubtypes: [PHAssetCollectionSubtype] = [
            .smartAlbumUserLibrary,
            .smartAlbumFavorites,
            .smartAlbumVideos,
            .smartAlbumScreenshots,
            .smartAlbumSelfPortraits,
            .smartAlbumLivePhotos
        ]

        for subtype in smartSubtypes {
            let fetch = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)
            fetch.enumerateObjects { col, _, _ in
                if seenIds.contains(col.localIdentifier) { return }
                if let b = self.buildBucket(from: col, includeVideos: includeVideos, isCameraRoll: subtype == .smartAlbumUserLibrary) {
                    seenIds.insert(col.localIdentifier)
                    buckets.append(b)
                }
            }
        }

        let userAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        userAlbums.enumerateObjects { col, _, _ in
            if seenIds.contains(col.localIdentifier) { return }
            if let b = self.buildBucket(from: col, includeVideos: includeVideos, isCameraRoll: false) {
                seenIds.insert(col.localIdentifier)
                buckets.append(b)
            }
        }

        return buckets.sorted { a, b in
            if a.id == AppConstants.virtualZaloSavedAlbumId { return true }
            if b.id == AppConstants.virtualZaloSavedAlbumId { return false }
            let aPriority = (a.isCameraRoll || a.isZalo) ? 1 : 0
            let bPriority = (b.isCameraRoll || b.isZalo) ? 1 : 0
            if aPriority != bPriority { return aPriority > bPriority }
            if a.isZalo != b.isZalo { return a.isZalo }
            if a.isZalo && b.isZalo && (a.videoCount > 0) != (b.videoCount > 0) {
                return a.videoCount > b.videoCount
            }
            return a.itemCount > b.itemCount
        }
    }

    private func buildBucket(from col: PHAssetCollection, includeVideos: Bool, isCameraRoll: Bool) -> PhoneAlbumBucket? {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if !includeVideos {
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        } else {
            opts.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        }
        let assets = PHAsset.fetchAssets(in: col, options: opts)
        guard assets.count > 0 else { return nil }

        let photoCount = assets.countOfAssets(with: .image)
        let videoCount = includeVideos ? assets.countOfAssets(with: .video) : 0
        let rawName = col.localizedTitle ?? (isCameraRoll ? "Gần đây (Tất cả)" : "Album")
        let displayName = isCameraRoll ? "Gần đây / Camera" : rawName
        let isZalo = displayName.localizedCaseInsensitiveContains("zalo")
        let subtitle = isCameraRoll ? "Thư viện Ảnh chính" : (col.assetCollectionType == .smartAlbum ? "Album thông minh" : "Album người dùng")

        return PhoneAlbumBucket(
            id: col.localIdentifier,
            name: displayName,
            subtitle: subtitle,
            itemCount: assets.count,
            photoCount: photoCount,
            videoCount: videoCount,
            isZalo: isZalo,
            isCameraRoll: isCameraRoll,
            latestAssetId: assets.firstObject?.localIdentifier
        )
    }

    /// Quét danh sách ảnh/video từ các Album đã chọn (hoặc toàn bộ thư viện cho tab Ảnh & Video).
    func scanMediaItems(albumIds: Set<String>?, includeVideos: Bool, limit: Int? = nil) -> [PhoneMediaItem] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else { return [] }

        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if !includeVideos {
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        } else {
            opts.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        }

        let exclusionSets = buildCameraAndScreenshotSets()
        var items: [PhoneMediaItem] = []
        var seenAssetIds = Set<String>()

        if let albumIds, !albumIds.isEmpty {
            if albumIds.contains(AppConstants.virtualZaloSavedAlbumId) {
                let virtualAssets = fetchSavedFromAppsAssets(includeVideos: includeVideos, precomputedSets: exclusionSets)
                for asset in virtualAssets {
                    if let limit, items.count >= limit { break }
                    if seenAssetIds.contains(asset.localIdentifier) { continue }
                    seenAssetIds.insert(asset.localIdentifier)
                    items.append(
                        makeMediaItem(
                            asset: asset,
                            bucketId: AppConstants.virtualZaloSavedAlbumId,
                            bucketName: "Ảnh & Video lưu từ Zalo / App",
                            forceZaloFlag: true,
                            exclusionSets: exclusionSets
                        )
                    )
                }
            }

            let realAlbumIds = Array(albumIds.filter { $0 != AppConstants.virtualZaloSavedAlbumId })
            if !realAlbumIds.isEmpty {
                let collections = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: realAlbumIds, options: nil)
                collections.enumerateObjects { col, _, _ in
                    let colName = col.localizedTitle ?? "Album"
                    let assets = PHAsset.fetchAssets(in: col, options: opts)
                    assets.enumerateObjects { asset, _, stop in
                        if let limit, items.count >= limit {
                            stop.pointee = true
                            return
                        }
                        if seenAssetIds.contains(asset.localIdentifier) { return }
                        seenAssetIds.insert(asset.localIdentifier)
                        items.append(
                            self.makeMediaItem(
                                asset: asset,
                                bucketId: col.localIdentifier,
                                bucketName: colName,
                                exclusionSets: exclusionSets
                            )
                        )
                    }
                }
            }
        } else {
            let assets = PHAsset.fetchAssets(with: opts)
            assets.enumerateObjects { asset, _, stop in
                if let limit, items.count >= limit {
                    stop.pointee = true
                    return
                }
                items.append(
                    self.makeMediaItem(
                        asset: asset,
                        bucketId: "all_photos",
                        bucketName: "Gần đây / Camera",
                        exclusionSets: exclusionSets
                    )
                )
            }
        }

        items.sort { $0.takenMillis > $1.takenMillis }
        return items
    }

    func fetchMediaItems(byLocalIds ids: [String]) -> [PhoneMediaItem] {
        guard !ids.isEmpty else { return [] }
        let exclusionSets = buildCameraAndScreenshotSets()
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var out: [PhoneMediaItem] = []
        assets.enumerateObjects { asset, _, _ in
            out.append(self.makeMediaItem(asset: asset, bucketId: "manual", bucketName: "Chọn thủ công", exclusionSets: exclusionSets))
        }
        return out
    }

    private struct AssetClassificationSets {
        let screenshots: Set<String>
        let nativeCamera: Set<String>
        let explicitZaloAlbumAssets: Set<String>
    }

    private func buildCameraAndScreenshotSets() -> AssetClassificationSets {
        var screenshots = Set<String>()
        var nativeCamera = Set<String>()
        var zaloAssets = Set<String>()

        func collectIds(subtype: PHAssetCollectionSubtype) -> Set<String> {
            var out = Set<String>()
            let cols = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil)
            for cIdx in 0..<cols.count {
                let col = cols.object(at: cIdx)
                let fetched = PHAsset.fetchAssets(in: col, options: nil)
                for aIdx in 0..<fetched.count {
                    out.insert(fetched.object(at: aIdx).localIdentifier)
                }
            }
            return out
        }

        screenshots.formUnion(collectIds(subtype: .smartAlbumScreenshots))
        for camSub: PHAssetCollectionSubtype in [
            .smartAlbumLivePhotos,
            .smartAlbumDepthEffect,
            .smartAlbumPanoramas,
            .smartAlbumSlomoVideos,
            .smartAlbumTimelapses,
            .smartAlbumBursts,
            .smartAlbumSelfPortraits
        ] {
            nativeCamera.formUnion(collectIds(subtype: camSub))
        }

        let userCols = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        for cIdx in 0..<userCols.count {
            let col = userCols.object(at: cIdx)
            let title = col.localizedTitle ?? ""
            if title.localizedCaseInsensitiveContains("zalo") {
                let fetched = PHAsset.fetchAssets(in: col, options: nil)
                for aIdx in 0..<fetched.count {
                    zaloAssets.insert(fetched.object(at: aIdx).localIdentifier)
                }
            }
        }

        return AssetClassificationSets(
            screenshots: screenshots,
            nativeCamera: nativeCamera,
            explicitZaloAlbumAssets: zaloAssets
        )
    }

    /// Phân loại ảnh/video tải từ Zalo / Messenger / App ngoài (không phải ảnh chụp từ ống kính Camera gốc iPhone & không phải Screenshot).
    private func isSavedFromExternalApp(asset: PHAsset, fileName: String, sets: AssetClassificationSets) -> Bool {
        let id = asset.localIdentifier
        if sets.explicitZaloAlbumAssets.contains(id) { return true }
        if sets.screenshots.contains(id) || asset.mediaSubtypes.contains(.photoScreenshot) { return false }
        if sets.nativeCamera.contains(id) { return false }
        if asset.mediaSubtypes.contains(.photoLive) || asset.mediaSubtypes.contains(.photoDepthEffect) || asset.mediaSubtypes.contains(.photoPanorama) {
            return false
        }

        let lower = fileName.lowercased()
        let ext = (lower as NSString).pathExtension

        if lower.contains("zalo") || lower.contains("received") || lower.contains("fb_img") {
            return true
        }

        if asset.mediaType == .video {
            // Camera gốc của iPhone luôn quay .MOV; video lưu từ Zalo / Messenger / mạng xã hội về máy là .MP4
            if ext == "mp4" || ext == "webm" || ext == "mkv" {
                return true
            }
            // Nếu là .MOV nhưng tên file không phải định dạng IMG_xxxx.MOV của Camera iPhone
            if !Self.isAppleCameraFilename(fileName) {
                return true
            }
            return false
        } else {
            // Camera gốc của iPhone (iOS 11+) chụp .HEIC / .DNG; Zalo lưu ảnh về máy dưới dạng .JPG / .JPEG / .PNG / .WEBP
            if ext == "heic" || ext == "heif" || ext == "dng" {
                return false
            }
            if ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "webp" || ext == "gif" {
                return true
            }
            return !Self.isAppleCameraFilename(fileName)
        }
    }

    private static func isAppleCameraFilename(_ name: String) -> Bool {
        let upper = (name as NSString).deletingPathExtension.uppercased()
        // Chuẩn Camera iPhone: IMG_1234 hoặc IMG_E1234
        guard upper.hasPrefix("IMG_") else { return false }
        let suffix = upper.dropFirst(4)
        if suffix.count == 4 && suffix.allSatisfy(\.isNumber) { return true }
        if suffix.count == 5 && suffix.first == "E" && suffix.dropFirst().allSatisfy(\.isNumber) { return true }
        return false
    }

    private func fetchSavedFromAppsAssets(includeVideos: Bool, precomputedSets: AssetClassificationSets? = nil) -> [PHAsset] {
        let sets = precomputedSets ?? buildCameraAndScreenshotSets()
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if !includeVideos {
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        } else {
            opts.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        }

        let all = PHAsset.fetchAssets(with: opts)
        var matched: [PHAsset] = []
        // Quét tối đa 2500 tệp mới nhất để giao diện luôn phản hồi tức thì
        let scanCap = min(all.count, 2500)
        for idx in 0..<scanCap {
            let asset = all.object(at: idx)
            let id = asset.localIdentifier
            if sets.screenshots.contains(id) || sets.nativeCamera.contains(id) { continue }
            let resources = PHAssetResource.assetResources(for: asset)
            let primary = selectPrimaryResource(from: resources, isVideo: asset.mediaType == .video)
            let fileName = primary?.originalFilename ?? ""
            if isSavedFromExternalApp(asset: asset, fileName: fileName, sets: sets) {
                matched.append(asset)
            }
        }
        return matched
    }

    private func makeMediaItem(
        asset: PHAsset,
        bucketId: String,
        bucketName: String,
        forceZaloFlag: Bool = false,
        exclusionSets: AssetClassificationSets
    ) -> PhoneMediaItem {
        let isVideo = asset.mediaType == .video
        let resources = PHAssetResource.assetResources(for: asset)
        let primary = selectPrimaryResource(from: resources, isVideo: isVideo)
        let fileName = primary?.originalFilename ?? (isVideo ? "IMG_\(asset.localIdentifier.prefix(8)).MOV" : "IMG_\(asset.localIdentifier.prefix(8)).HEIC")
        let sizeBytes = (primary?.value(forKey: "fileSize") as? CLong).map { Int64($0) } ?? 0
        let mime = MediaFormatters.inferMimeType(fileName: fileName, isVideo: isVideo)
        let takenDate = asset.creationDate ?? asset.modificationDate ?? Date()
        let takenMillis = Int64(takenDate.timeIntervalSince1970 * 1000.0)
        let isZaloOrApp = forceZaloFlag || isSavedFromExternalApp(asset: asset, fileName: fileName, sets: exclusionSets)

        return PhoneMediaItem(
            id: asset.localIdentifier,
            source: .photoLibrary(localIdentifier: asset.localIdentifier),
            bucketId: bucketId,
            bucketName: bucketName,
            relativePath: bucketName,
            fileName: fileName,
            mimeType: mime,
            sizeBytes: sizeBytes,
            takenMillis: takenMillis,
            isVideo: isVideo,
            isFromZaloOrExternalApp: isZaloOrApp
        )
    }

    /// Xuất bản gốc (HEIC/JPEG/MOV/MP4) của PHAsset ra tệp tạm giữ 100% chất lượng và EXIF.
    func exportOriginalFile(assetId: String) async throws -> (fileURL: URL, fileName: String, mimeType: String, sizeBytes: Int64) {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil)
        guard let asset = fetched.firstObject else {
            throw NSError(domain: "MitSync.Photos", code: 404, userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy ảnh/video gốc trên máy."])
        }
        let isVideo = asset.mediaType == .video
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = selectPrimaryResource(from: resources, isVideo: isVideo) else {
            throw NSError(domain: "MitSync.Photos", code: 405, userInfo: [NSLocalizedDescriptionKey: "Không đọc được dữ liệu gốc của tệp media."])
        }

        let originalName = resource.originalFilename.isEmpty
            ? (isVideo ? "video_\(Int(Date().timeIntervalSince1970)).mov" : "photo_\(Int(Date().timeIntervalSince1970)).heic")
            : resource.originalFilename
        let ext = (originalName as NSString).pathExtension
        let safeExt = ext.isEmpty ? (isVideo ? "mov" : "heic") : ext
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("mitsync_export_\(UUID().uuidString).\(safeExt)")

        let opts = PHAssetResourceRequestOptions()
        opts.isNetworkAccessAllowed = true // Tự tải bản gốc từ iCloud Photos nếu máy bật Tối ưu dung lượng

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: tempURL, options: opts) { error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume()
                }
            }
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: tempURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let mime = MediaFormatters.inferMimeType(fileName: originalName, isVideo: isVideo)
        return (tempURL, originalName, mime, size)
    }

    private func selectPrimaryResource(from resources: [PHAssetResource], isVideo: Bool) -> PHAssetResource? {
        if isVideo {
            return resources.first(where: { $0.type == .fullSizeVideo })
                ?? resources.first(where: { $0.type == .video })
                ?? resources.first
        } else {
            return resources.first(where: { $0.type == .fullSizePhoto })
                ?? resources.first(where: { $0.type == .photo })
                ?? resources.first
        }
    }

    // MARK: - External Folders (Files / iCloud Drive — tương đương SAF Android)
    func scanExternalFolders(_ bookmarks: [ExternalFolderBookmark], includeVideos: Bool) -> ([PhoneMediaItem], [ExternalFolderInfo]) {
        guard !bookmarks.isEmpty else { return ([], []) }
        var allItems: [PhoneMediaItem] = []
        var infos: [ExternalFolderInfo] = []

        for bm in bookmarks {
            var isStale = false
            guard let rootURL = try? URL(
                resolvingBookmarkData: bm.bookmarkData,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) else {
                infos.append(ExternalFolderInfo(id: bm.id, displayName: bm.displayName, itemCount: 0, videoCount: 0))
                continue
            }

            let accessed = rootURL.startAccessingSecurityScopedResource()
            defer { if accessed { rootURL.stopAccessingSecurityScopedResource() } }

            var folderItems: [PhoneMediaItem] = []
            walkDirectory(
                rootURL: rootURL,
                currentURL: rootURL,
                bookmark: bm,
                includeVideos: includeVideos,
                depth: 0,
                out: &folderItems
            )
            infos.append(
                ExternalFolderInfo(
                    id: bm.id,
                    displayName: bm.displayName,
                    itemCount: folderItems.count,
                    videoCount: folderItems.filter(\.isVideo).count
                )
            )
            allItems.append(contentsOf: folderItems)
        }

        allItems.sort { $0.takenMillis > $1.takenMillis }
        return (allItems, infos)
    }

    private func walkDirectory(
        rootURL: URL,
        currentURL: URL,
        bookmark: ExternalFolderBookmark,
        includeVideos: Bool,
        depth: Int,
        out: inout [PhoneMediaItem]
    ) {
        guard depth <= 2 else { return }
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: currentURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return }

        for url in children {
            let vals = try? url.resourceValues(forKeys: Set(keys))
            if vals?.isDirectory == true {
                walkDirectory(rootURL: rootURL, currentURL: url, bookmark: bookmark, includeVideos: includeVideos, depth: depth + 1, out: &out)
                continue
            }
            let ext = url.pathExtension.lowercased()
            let isVideo = MediaFormatters.supportedVideoExts.contains(ext)
            let isImage = MediaFormatters.supportedImageExts.contains(ext)
            guard isImage || (isVideo && includeVideos) else { continue }

            let size = Int64(vals?.fileSize ?? 0)
            guard size > 0 else { continue }

            let relPath = url.path.replacingOccurrences(of: rootURL.path, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let date = vals?.creationDate ?? vals?.contentModificationDate ?? Date()
            let takenMs = Int64(date.timeIntervalSince1970 * 1000.0)
            let itemId = "file:\(bookmark.id):\(relPath)"
            let mime = MediaFormatters.inferMimeType(fileName: url.lastPathComponent, isVideo: isVideo)

            out.append(
                PhoneMediaItem(
                    id: itemId,
                    source: .externalFile(bookmarkId: bookmark.id, fileURL: url),
                    bucketId: "ext:\(bookmark.id)",
                    bucketName: bookmark.displayName,
                    relativePath: "\(bookmark.displayName)/\(relPath)",
                    fileName: url.lastPathComponent,
                    mimeType: mime,
                    sizeBytes: size,
                    takenMillis: takenMs,
                    isVideo: isVideo,
                    isFromZaloOrExternalApp: true
                )
            )
        }
    }

    // MARK: - Thumbnails
    func loadThumbnail(for assetId: String, targetSize: CGSize) async -> UIImage? {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil)
        guard let asset = fetched.firstObject else { return nil }
        return await withCheckedContinuation { cont in
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .opportunistic
            opts.resizeMode = .fast
            opts.isNetworkAccessAllowed = true
            var resumed = false
            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: opts) { img, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !resumed && (!isDegraded || img != nil) {
                    resumed = true
                    cont.resume(returning: img)
                }
            }
        }
    }

    func loadExternalThumbnail(fileURL: URL, isVideo: Bool, bookmarks: [ExternalFolderBookmark]) async -> UIImage? {
        var scopeURL: URL?
        for bm in bookmarks {
            var stale = false
            if let root = try? URL(resolvingBookmarkData: bm.bookmarkData, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
               fileURL.path.hasPrefix(root.path) {
                if root.startAccessingSecurityScopedResource() {
                    scopeURL = root
                }
                break
            }
        }
        defer { scopeURL?.stopAccessingSecurityScopedResource() }

        if isVideo {
            let asset = AVURLAsset(url: fileURL)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 240)
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) {
                return UIImage(cgImage: cg)
            }
            return nil
        } else {
            guard let data = try? Data(contentsOf: fileURL), let img = UIImage(data: data) else { return nil }
            return img
        }
    }
}
