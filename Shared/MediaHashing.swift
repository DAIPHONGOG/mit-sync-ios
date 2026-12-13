import CryptoKit
import Foundation
import UniformTypeIdentifiers

enum MediaFormatters {
    private static let ymdFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df
    }()

    private static let displayTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "vi_VN")
        df.dateFormat = "HH:mm dd/MM/yyyy"
        return df
    }()

    static func formatDateYMD(millis: Int64) -> String {
        let date = millis > 0 ? Date(timeIntervalSince1970: Double(millis) / 1000.0) : Date()
        return ymdFormatter.string(from: date)
    }

    static func formatDateYMD(_ date: Date?) -> String {
        ymdFormatter.string(from: date ?? Date())
    }

    static func formatDisplayTime(millis: Int64) -> String {
        guard millis > 0 else { return "" }
        return displayTimeFormatter.string(from: Date(timeIntervalSince1970: Double(millis) / 1000.0))
    }

    static func formatMB(_ bytes: Int64) -> String {
        let mb = Double(max(0, bytes)) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    /// Băm SHA-256 theo luồng 64 KB — không ngốn RAM kể cả với video 4K dung lượng 2 GB.
    static func computeSHA256(fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 64 * 1024)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func inferMimeType(fileName: String, isVideo: Bool) -> String {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if !ext.isEmpty, let utType = UTType(filenameExtension: ext), let mime = utType.preferredMIMEType {
            return mime
        }
        switch ext {
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "mov": return "video/quicktime"
        case "mp4", "m4v": return "video/mp4"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        default: return isVideo ? "video/mp4" : "image/jpeg"
        }
    }

    static let supportedImageExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "jfif"]
    static let supportedVideoExts: Set<String> = ["mp4", "mov", "mkv", "webm", "3gp", "m4v", "avi"]
}
