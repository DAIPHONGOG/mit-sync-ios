import Foundation
import Security

/// Lưu cấu hình đồng bộ và phiên đăng nhập dùng chung giữa App chính và Share Extension qua App Group.
final class PrefsStore {
    static let shared = PrefsStore()

    private let defaults: UserDefaults
    private let tokenFallbackKey = "mit_sync_token_fallback"

    init() {
        self.defaults = UserDefaults(suiteName: AppConstants.appGroupId) ?? .standard
    }

    var lanURL: String {
        get { defaults.string(forKey: "lan_url") ?? AppConstants.defaultLanURL }
        set { defaults.set(Self.cleanURL(newValue), forKey: "lan_url") }
    }

    var publicURL: String {
        get { defaults.string(forKey: "public_url") ?? AppConstants.defaultPublicURL }
        set { defaults.set(Self.cleanURL(newValue), forKey: "public_url") }
    }

    var token: String {
        get {
            if let secure = readKeychain(account: "session_token"), !secure.isEmpty {
                return secure
            }
            return defaults.string(forKey: tokenFallbackKey) ?? ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                deleteKeychain(account: "session_token")
                defaults.removeObject(forKey: tokenFallbackKey)
            } else {
                _ = writeKeychain(account: "session_token", value: trimmed)
                // Đồng bộ bản sao vào App Group container để Share Extension đọc được kể cả khi cài Sideload miễn phí
                defaults.set(trimmed, forKey: tokenFallbackKey)
            }
        }
    }

    var username: String {
        get { defaults.string(forKey: "username") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "username") }
    }

    var displayName: String {
        get { defaults.string(forKey: "display_name") ?? "" }
        set { defaults.set(newValue, forKey: "display_name") }
    }

    var role: String {
        get { defaults.string(forKey: "role") ?? "" }
        set { defaults.set(newValue, forKey: "role") }
    }

    var siteTitle: String {
        get { defaults.string(forKey: "site_title") ?? AppConstants.defaultSiteTitle }
        set { defaults.set(newValue.isEmpty ? AppConstants.defaultSiteTitle : newValue, forKey: "site_title") }
    }

    var selectedAlbumIds: Set<String> {
        get { Set(defaults.stringArray(forKey: "selected_album_ids") ?? []) }
        set { defaults.set(Array(newValue), forKey: "selected_album_ids") }
    }

    var externalFolders: [ExternalFolderBookmark] {
        get {
            guard let data = defaults.data(forKey: "external_folders") else { return [] }
            return (try? JSONDecoder().decode([ExternalFolderBookmark].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "external_folders")
            }
        }
    }

    var targetAlbumId: String {
        get {
            let v = defaults.string(forKey: "target_album_id") ?? "auto"
            return v.isEmpty ? "auto" : v
        }
        set { defaults.set(newValue.isEmpty ? "auto" : newValue, forKey: "target_album_id") }
    }

    var autoBackupEnabled: Bool {
        get { defaults.bool(forKey: "auto_backup_enabled") }
        set { defaults.set(newValue, forKey: "auto_backup_enabled") }
    }

    var wifiOnly: Bool {
        get {
            if defaults.object(forKey: "wifi_only") == nil { return true }
            return defaults.bool(forKey: "wifi_only")
        }
        set { defaults.set(newValue, forKey: "wifi_only") }
    }

    var chargingOnly: Bool {
        get { defaults.bool(forKey: "charging_only") }
        set { defaults.set(newValue, forKey: "charging_only") }
    }

    var includeVideos: Bool {
        get {
            if defaults.object(forKey: "include_videos") == nil { return true }
            return defaults.bool(forKey: "include_videos")
        }
        set { defaults.set(newValue, forKey: "include_videos") }
    }

    /// 0 = không giới hạn; ngược lại giới hạn MB tối đa cho mỗi video
    var maxVideoMb: Int {
        get {
            if defaults.object(forKey: "max_video_mb") == nil { return 500 }
            return defaults.integer(forKey: "max_video_mb")
        }
        set {
            let clamped = newValue <= 0 ? 0 : min(max(newValue, 50), 2000)
            defaults.set(clamped, forKey: "max_video_mb")
        }
    }

    var lastActiveRoute: String {
        get { defaults.string(forKey: "last_active_route") ?? "" }
        set { defaults.set(newValue, forKey: "last_active_route") }
    }

    var lastSyncAt: Int64 {
        get { Int64(defaults.double(forKey: "last_sync_at")) }
        set { defaults.set(Double(newValue), forKey: "last_sync_at") }
    }

    var cachedAlbums: [ServerAlbum] {
        get {
            guard let data = defaults.data(forKey: "cached_albums") else { return [] }
            return (try? JSONDecoder().decode([ServerAlbum].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "cached_albums")
            }
        }
    }

    var isLoggedIn: Bool {
        !token.isEmpty
    }

    func clearSession() {
        token = ""
        defaults.removeObject(forKey: "role")
        defaults.removeObject(forKey: "display_name")
        defaults.set(false, forKey: "auto_backup_enabled")
    }

    private static func cleanURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    // MARK: - Keychain Helpers
    private func writeKeychain(account: String, value: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        deleteKeychain(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.keychainService,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    private func readKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return str
    }

    private func deleteKeychain(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
