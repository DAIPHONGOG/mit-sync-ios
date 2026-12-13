import BackgroundTasks
import Foundation
import Photos

/// Quản lý lập lịch đồng bộ nền trên iOS (BGProcessingTask + BGAppRefreshTask) và theo dõi ảnh mới trong PhotoKit.
final class BackgroundSyncManager: NSObject, PHPhotoLibraryChangeObserver {
    static let shared = BackgroundSyncManager()

    private let prefs = PrefsStore.shared
    private var debounceTask: Task<Void, Never>?
    private var registered = false
    private var observingPhotos = false

    func registerBackgroundTasks() {
        guard !registered else { return }
        registered = true

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: AppConstants.bgProcessingIdentifier,
            using: nil
        ) { [weak self] task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleProcessingTask(processingTask)
        }

        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: AppConstants.bgRefreshIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleRefreshTask(refreshTask)
        }
    }

    func applySchedule() {
        guard prefs.autoBackupEnabled,
              prefs.isLoggedIn,
              (!prefs.selectedAlbumIds.isEmpty || !prefs.externalFolders.isEmpty) else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: AppConstants.bgProcessingIdentifier)
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: AppConstants.bgRefreshIdentifier)
            stopObservingPhotoLibrary()
            return
        }

        scheduleProcessingTask()
        scheduleRefreshTask()
        startObservingPhotoLibrary()
    }

    private func scheduleProcessingTask() {
        let req = BGProcessingTaskRequest(identifier: AppConstants.bgProcessingIdentifier)
        req.requiresNetworkConnectivity = true
        req.requiresExternalPower = prefs.chargingOnly
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    private func scheduleRefreshTask() {
        let req = BGAppRefreshTaskRequest(identifier: AppConstants.bgRefreshIdentifier)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    private func handleProcessingTask(_ task: BGProcessingTask) {
        scheduleProcessingTask()
        let syncTask = Task { @MainActor in
            let ok = await BackupEngine.shared.runAndAwaitSync(isBackground: true)
            task.setTaskCompleted(success: ok)
        }
        task.expirationHandler = {
            syncTask.cancel()
            Task { @MainActor in
                BackupEngine.shared.cancelSync()
            }
        }
    }

    private func handleRefreshTask(_ task: BGAppRefreshTask) {
        scheduleRefreshTask()
        let syncTask = Task { @MainActor in
            let ok = await BackupEngine.shared.runAndAwaitSync(isBackground: true)
            task.setTaskCompleted(success: ok)
        }
        task.expirationHandler = {
            syncTask.cancel()
            Task { @MainActor in
                BackupEngine.shared.cancelSync()
            }
        }
    }

    // MARK: - Live Photo Library Observer (tự động đồng bộ ngay khi có ảnh mới chụp/lưu từ Zalo lúc app đang mở)
    func startObservingPhotoLibrary() {
        guard !observingPhotos else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return }
        PHPhotoLibrary.shared().register(self)
        observingPhotos = true
    }

    func stopObservingPhotoLibrary() {
        guard observingPhotos else { return }
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        observingPhotos = false
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        guard prefs.autoBackupEnabled, prefs.isLoggedIn else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.prefs.wifiOnly, !(await NetworkCheck.isOnWiFi()) { return }
            await MainActor.run {
                BackupEngine.shared.startSync(isBackground: false)
            }
        }
    }
}
