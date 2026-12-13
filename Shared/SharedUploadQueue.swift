import Foundation

struct QueuedSharedFile: Identifiable, Codable, Sendable {
    let id: String
    let storedFileName: String
    let originalFileName: String
    let mimeType: String
    let sizeBytes: Int64
    let takenMillis: Int64
    let caption: String
}

/// Hàng đợi lưu trong App Group để chuyển nhanh video/ảnh Zalo nặng từ Share Extension sang App chính tải nền.
final class SharedUploadQueue {
    static let shared = SharedUploadQueue()

    private let fm = FileManager.default
    private let lock = NSLock()

    private var queueDir: URL {
        let base = fm.containerURL(forSecurityApplicationGroupIdentifier: AppConstants.appGroupId)
            ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("shared_upload_queue", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private var manifestURL: URL {
        queueDir.appendingPathComponent("queue.json")
    }

    func enqueue(tempFileURL: URL, originalFileName: String, mimeType: String, sizeBytes: Int64, takenDate: Date, caption: String) throws {
        lock.lock()
        defer { lock.unlock() }

        let id = UUID().uuidString
        let ext = (originalFileName as NSString).pathExtension
        let safeExt = ext.isEmpty ? "bin" : ext
        let storedName = "\(id).\(safeExt)"
        let destURL = queueDir.appendingPathComponent(storedName)

        if fm.fileExists(atPath: destURL.path) {
            try? fm.removeItem(at: destURL)
        }
        try fm.copyItem(at: tempFileURL, to: destURL)

        var list = readListUnlocked()
        list.append(
            QueuedSharedFile(
                id: id,
                storedFileName: storedName,
                originalFileName: originalFileName,
                mimeType: mimeType,
                sizeBytes: sizeBytes,
                takenMillis: Int64(takenDate.timeIntervalSince1970 * 1000.0),
                caption: caption
            )
        )
        writeListUnlocked(list)
    }

    func pendingItems() -> [(meta: QueuedSharedFile, fileURL: URL)] {
        lock.lock()
        defer { lock.unlock() }
        let list = readListUnlocked()
        return list.compactMap { item in
            let url = queueDir.appendingPathComponent(item.storedFileName)
            guard fm.fileExists(atPath: url.path) else { return nil }
            return (item, url)
        }
    }

    func pendingCount() -> Int {
        pendingItems().count
    }

    func remove(id: String) {
        lock.lock()
        defer { lock.unlock() }
        var list = readListUnlocked()
        if let idx = list.firstIndex(where: { $0.id == id }) {
            let removed = list.remove(at: idx)
            let fileURL = queueDir.appendingPathComponent(removed.storedFileName)
            try? fm.removeItem(at: fileURL)
            writeListUnlocked(list)
        }
    }

    private func readListUnlocked() -> [QueuedSharedFile] {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([QueuedSharedFile].self, from: data) else {
            return []
        }
        return decoded
    }

    private func writeListUnlocked(_ list: [QueuedSharedFile]) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }
}
