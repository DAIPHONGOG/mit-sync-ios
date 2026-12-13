import Foundation
import UIKit

enum MitApiError: LocalizedError {
    case unauthorized(String)
    case serverError(String)
    case unreachable(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized(let msg): return msg
        case .serverError(let msg): return msg
        case .unreachable(let msg): return msg
        case .invalidResponse: return "Phản hồi từ máy chủ không hợp lệ."
        }
    }
}

/// Theo dõi tiến độ byte thực tế khi upload tệp qua URLSession.
private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate {
    let onProgress: @Sendable (Int64, Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        onProgress(totalBytesSent, totalBytesExpectedToSend)
    }
}

/// Client kết nối trực tiếp với server Web cho Mít (ưu tiên LAN nhà → tự chuyển về https://khanhhuyen.store).
final class MitApiClient {
    private let prefs: PrefsStore
    private let pingSession: URLSession
    private let apiSession: URLSession

    init(prefs: PrefsStore = .shared) {
        self.prefs = prefs

        let pingCfg = URLSessionConfiguration.ephemeral
        pingCfg.timeoutIntervalForRequest = 1.4
        pingCfg.timeoutIntervalForResource = 2.0
        pingCfg.waitsForConnectivity = false
        self.pingSession = URLSession(configuration: pingCfg)

        let apiCfg = URLSessionConfiguration.default
        apiCfg.timeoutIntervalForRequest = 30
        apiCfg.timeoutIntervalForResource = 600
        apiCfg.waitsForConnectivity = true
        self.apiSession = URLSession(configuration: apiCfg)
    }

    // MARK: - Endpoint Resolution (LAN First -> Public khanhhuyen.store)
    func resolveEndpoint(
        lanOverride: String? = nil,
        publicOverride: String? = nil
    ) async throws -> ResolvedEndpoint {
        let lan = cleanURL(lanOverride ?? prefs.lanURL)
        let pub = cleanURL(publicOverride ?? prefs.publicURL)

        if !lan.isEmpty, await tryPing(baseURL: lan, timeout: 1.2) {
            let short = lan.replacingOccurrences(of: "http://", with: "").replacingOccurrences(of: "https://", with: "")
            let ep = ResolvedEndpoint(baseURL: lan, isLan: true, label: "LAN nội bộ (\(short))")
            prefs.lastActiveRoute = ep.label
            return ep
        }
        if !pub.isEmpty, await tryPing(baseURL: pub, timeout: 4.5) {
            let short = pub.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            let ep = ResolvedEndpoint(baseURL: pub, isLan: false, label: "Internet (\(short))")
            prefs.lastActiveRoute = ep.label
            return ep
        }
        throw MitApiError.unreachable("Không kết nối được server LAN (\(lan)) lẫn Web (\(pub)). Hãy kiểm tra Wi-Fi / 4G.")
    }

    private func tryPing(baseURL: String, timeout: TimeInterval) async -> Bool {
        guard let url = URL(string: "\(baseURL)/api/mobile/ping") else { return false }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeout
        do {
            let (data, resp) = try await pingSession.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return false }
            let body = String(data: data, encoding: .utf8) ?? ""
            return body.contains("\"web-cho-mit\"")
        } catch {
            return false
        }
    }

    // MARK: - Login & Summary
    func login(lanURL: String, publicURL: String, username: String, password: String) async throws -> LoginResponse {
        let ep = try await resolveEndpoint(lanOverride: lanURL, publicOverride: publicURL)
        guard let url = URL(string: "\(ep.baseURL)/api/mobile/login") else { throw MitApiError.invalidResponse }

        let deviceLabel = await MainActor.run { () -> String in
            let model = UIDevice.current.model
            let name = UIDevice.current.name
            if name.lowercased().contains(model.lowercased()) {
                return name
            }
            return "\(model) \(name)"
        }

        let payload: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "deviceName": String(deviceLabel.prefix(64)),
            "platform": "ios"
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await apiSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw MitApiError.invalidResponse }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if !(200...299).contains(http.statusCode) {
            let msg = (json["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw MitApiError.serverError(msg?.isEmpty == false ? msg! : "Đăng nhập thất bại (\(http.statusCode))")
        }

        guard let token = json["token"] as? String,
              let userObj = json["user"] as? [String: Any] else {
            throw MitApiError.invalidResponse
        }
        let albums = parseAlbums(json["albums"] as? [[String: Any]] ?? [])
        return LoginResponse(
            token: token,
            username: userObj["username"] as? String ?? username,
            displayName: userObj["displayName"] as? String ?? "",
            role: userObj["role"] as? String ?? "",
            siteTitle: json["siteTitle"] as? String ?? AppConstants.defaultSiteTitle,
            albums: albums,
            endpoint: ep
        )
    }

    func fetchSummary(endpoint: ResolvedEndpoint? = nil) async throws -> SummaryResponse {
        let ep: ResolvedEndpoint
        if let endpoint { ep = endpoint } else { ep = try await resolveEndpoint() }
        guard let url = URL(string: "\(ep.baseURL)/api/mobile/summary") else { throw MitApiError.invalidResponse }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(prefs.token)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await apiSession.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw MitApiError.invalidResponse }
        if http.statusCode == 401 {
            throw MitApiError.unauthorized("Phiên đăng nhập đã hết hạn hoặc bị thu hồi.")
        }
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if !(200...299).contains(http.statusCode) {
            let msg = json["error"] as? String ?? "Lỗi tải thông tin (\(http.statusCode))"
            throw MitApiError.serverError(msg)
        }
        let albums = parseAlbums(json["albums"] as? [[String: Any]] ?? [])
        return SummaryResponse(
            totalServerPhotos: json["totalServerPhotos"] as? Int ?? 0,
            siteTitle: json["siteTitle"] as? String ?? AppConstants.defaultSiteTitle,
            albums: albums,
            endpoint: ep
        )
    }

    // MARK: - Batch SHA-256 Deduplication
    func checkExistingHashes(_ hashes: [String], endpoint: ResolvedEndpoint) async throws -> Set<String> {
        if hashes.isEmpty { return [] }
        guard let url = URL(string: "\(endpoint.baseURL)/api/mobile/check-hashes") else {
            throw MitApiError.invalidResponse
        }

        var existing = Set<String>()
        let batchSize = 250
        var offset = 0
        while offset < hashes.count {
            let end = min(offset + batchSize, hashes.count)
            let batch = Array(hashes[offset..<end])
            offset = end

            let payload: [String: Any] = [
                "hashes": batch,
                "includeTrash": true
            ]
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(prefs.token)", forHTTPHeaderField: "Authorization")
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)

            let (data, resp) = try await apiSession.data(for: req)
            guard let http = resp as? HTTPURLResponse else { throw MitApiError.invalidResponse }
            if http.statusCode == 401 {
                throw MitApiError.unauthorized("Phiên đăng nhập đã hết hạn.")
            }
            if !(200...299).contains(http.statusCode) {
                throw MitApiError.serverError("Lỗi kiểm tra ảnh trùng (\(http.statusCode))")
            }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = json["existing"] as? [String] {
                for h in arr { existing.insert(h.lowercased()) }
            }
        }
        return existing
    }

    // MARK: - Upload Media (Auto Direct Multipart OR 8 MB Chunked for Large Videos)
    func uploadMediaFile(
        fileURL: URL,
        fileName: String,
        mimeType: String,
        sizeBytes: Int64,
        takenDateYMD: String,
        albumId: String,
        caption: String = "",
        endpoint: ResolvedEndpoint,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws {
        let resolvedSize: Int64
        if sizeBytes > 0 {
            resolvedSize = sizeBytes
        } else {
            let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
            resolvedSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }

        if resolvedSize > AppConstants.chunkUploadThresholdBytes {
            try await uploadChunkedFile(
                fileURL: fileURL,
                fileName: fileName,
                mimeType: mimeType,
                totalSize: resolvedSize,
                takenDateYMD: takenDateYMD,
                albumId: albumId,
                caption: caption,
                endpoint: endpoint,
                onProgress: onProgress
            )
        } else {
            try await uploadSingleMultipart(
                fileURL: fileURL,
                fileName: fileName,
                mimeType: mimeType,
                sizeBytes: resolvedSize,
                takenDateYMD: takenDateYMD,
                albumId: albumId,
                caption: caption,
                endpoint: endpoint,
                onProgress: onProgress
            )
        }
    }

    private func uploadSingleMultipart(
        fileURL: URL,
        fileName: String,
        mimeType: String,
        sizeBytes: Int64,
        takenDateYMD: String,
        albumId: String,
        caption: String,
        endpoint: ResolvedEndpoint,
        onProgress: (@Sendable (Int64, Int64) -> Void)?
    ) async throws {
        guard let url = URL(string: "\(endpoint.baseURL)/api/photos/upload") else {
            throw MitApiError.invalidResponse
        }

        let boundary = "Boundary-MitSync-\(UUID().uuidString)"
        let tempBodyURL = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: tempBodyURL) }

        let fileDatesJSON = (try? String(data: JSONEncoder().encode([takenDateYMD]), encoding: .utf8)) ?? "[\"\(takenDateYMD)\"]"
        var fields: [(String, String)] = [
            ("albumId", albumId.isEmpty ? "auto" : albumId),
            ("uploader", prefs.displayName.isEmpty ? prefs.username : prefs.displayName),
            ("takenDate", takenDateYMD),
            ("skipDuplicates", "true"),
            ("fileDates", fileDatesJSON)
        ]
        if !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fields.append(("caption", caption.trimmingCharacters(in: .whitespacesAndNewlines)))
        }

        try writeMultipartFile(
            to: tempBodyURL,
            boundary: boundary,
            fields: fields,
            fileFieldName: "files",
            fileName: fileName,
            mimeType: mimeType.isEmpty ? "application/octet-stream" : mimeType,
            sourceFileURL: fileURL
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(prefs.token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let delegate = onProgress.map { cb in
            UploadProgressDelegate { sent, expected in
                let total = sizeBytes > 0 ? sizeBytes : expected
                cb(min(sent, total), total)
            }
        }

        let (data, resp) = try await apiSession.upload(for: req, fromFile: tempBodyURL, delegate: delegate)
        guard let http = resp as? HTTPURLResponse else { throw MitApiError.invalidResponse }
        if http.statusCode == 401 {
            throw MitApiError.unauthorized("Phiên đăng nhập đã hết hạn hoặc bị thu hồi.")
        }
        if !(200...299).contains(http.statusCode) {
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let err = json["error"] as? String
            throw MitApiError.serverError(err?.isEmpty == false ? err! : "Tải lên thất bại (\(http.statusCode))")
        }
        onProgress?(sizeBytes, sizeBytes)
    }

    private func uploadChunkedFile(
        fileURL: URL,
        fileName: String,
        mimeType: String,
        totalSize: Int64,
        takenDateYMD: String,
        albumId: String,
        caption: String,
        endpoint: ResolvedEndpoint,
        onProgress: (@Sendable (Int64, Int64) -> Void)?
    ) async throws {
        guard let chunkURL = URL(string: "\(endpoint.baseURL)/api/photos/upload-chunk"),
              let completeURL = URL(string: "\(endpoint.baseURL)/api/photos/upload-complete") else {
            throw MitApiError.invalidResponse
        }

        let chunkSize = AppConstants.chunkSizeBytes
        let totalChunks = Int((totalSize + Int64(chunkSize) - 1) / Int64(chunkSize))
        let uploadId = "ios_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(24))"

        let reader = try FileHandle(forReadingFrom: fileURL)
        defer { try? reader.close() }

        var sentTotal: Int64 = 0
        for idx in 0..<totalChunks {
            try Task.checkCancellation()
            try reader.seek(toOffset: UInt64(idx) * UInt64(chunkSize))
            let slice = reader.readData(ofLength: chunkSize)
            if slice.isEmpty { break }

            let boundary = "Boundary-Chunk-\(UUID().uuidString)"
            var body = Data()
            func appendField(_ name: String, _ value: String) {
                body.append("--\(boundary)\r\n".data(using: .utf8)!)
                body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
                body.append("\(value)\r\n".data(using: .utf8)!)
            }
            appendField("uploadId", uploadId)
            appendField("chunkIndex", "\(idx)")
            appendField("totalChunks", "\(totalChunks)")
            appendField("totalSize", "\(totalSize)")
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"chunk\"; filename=\"part_\(idx).bin\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
            body.append(slice)
            body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

            var req = URLRequest(url: chunkURL)
            req.httpMethod = "POST"
            req.setValue("Bearer \(prefs.token)", forHTTPHeaderField: "Authorization")
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

            let baseSent = sentTotal
            let delegate = onProgress.map { cb in
                UploadProgressDelegate { sentInChunk, _ in
                    let est = min(baseSent + sentInChunk, totalSize)
                    cb(est, totalSize)
                }
            }

            var lastErr: Error?
            var succeeded = false
            for attempt in 0..<3 {
                do {
                    let (data, resp) = try await apiSession.upload(for: req, from: body, delegate: delegate)
                    guard let http = resp as? HTTPURLResponse else { throw MitApiError.invalidResponse }
                    if http.statusCode == 401 {
                        throw MitApiError.unauthorized("Phiên đăng nhập đã hết hạn.")
                    }
                    if !(200...299).contains(http.statusCode) {
                        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
                        throw MitApiError.serverError(json["error"] as? String ?? "Lỗi gửi mảnh \(idx + 1)/\(totalChunks)")
                    }
                    succeeded = true
                    break
                } catch let e as MitApiError {
                    if case .unauthorized = e { throw e }
                    lastErr = e
                } catch {
                    lastErr = error
                }
                if attempt < 2 {
                    try await Task.sleep(nanoseconds: UInt64((attempt + 1) * 1_200_000_000))
                }
            }
            if !succeeded {
                throw lastErr ?? MitApiError.serverError("Không thể gửi mảnh \(idx + 1)/\(totalChunks).")
            }
            sentTotal += Int64(slice.count)
            onProgress?(min(sentTotal, totalSize), totalSize)
        }

        // Complete chunk merge on server
        let completePayload: [String: Any] = [
            "uploadId": uploadId,
            "totalChunks": totalChunks,
            "originalName": fileName,
            "mimeType": mimeType,
            "albumId": albumId.isEmpty ? "auto" : albumId,
            "uploader": prefs.displayName.isEmpty ? prefs.username : prefs.displayName,
            "takenDate": takenDateYMD,
            "skipDuplicates": "true",
            "caption": caption.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        var completeReq = URLRequest(url: completeURL)
        completeReq.httpMethod = "POST"
        completeReq.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        completeReq.setValue("Bearer \(prefs.token)", forHTTPHeaderField: "Authorization")
        completeReq.httpBody = try JSONSerialization.data(withJSONObject: completePayload)

        let (data, resp) = try await apiSession.data(for: completeReq)
        guard let http = resp as? HTTPURLResponse else { throw MitApiError.invalidResponse }
        if http.statusCode == 401 {
            throw MitApiError.unauthorized("Phiên đăng nhập đã hết hạn.")
        }
        if !(200...299).contains(http.statusCode) {
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            throw MitApiError.serverError(json["error"] as? String ?? "Lỗi ghép mảnh trên máy chủ (\(http.statusCode))")
        }
        onProgress?(totalSize, totalSize)
    }

    func logout() async {
        let tok = prefs.token
        guard !tok.isEmpty else { return }
        if let ep = try? await resolveEndpoint(),
           let url = URL(string: "\(ep.baseURL)/api/logout") {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            req.httpBody = Data("{}".utf8)
            _ = try? await apiSession.data(for: req)
        }
    }

    // MARK: - Helpers
    private func writeMultipartFile(
        to destURL: URL,
        boundary: String,
        fields: [(String, String)],
        fileFieldName: String,
        fileName: String,
        mimeType: String,
        sourceFileURL: URL
    ) throws {
        FileManager.default.createFile(atPath: destURL.path, contents: nil)
        let writer = try FileHandle(forWritingTo: destURL)
        defer { try? writer.close() }

        for (k, v) in fields {
            let part = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n"
            writer.write(Data(part.utf8))
        }

        let safeName = fileName.replacingOccurrences(of: "\"", with: "_")
        let header = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fileFieldName)\"; filename=\"\(safeName)\"\r\nContent-Type: \(mimeType)\r\n\r\n"
        writer.write(Data(header.utf8))

        let reader = try FileHandle(forReadingFrom: sourceFileURL)
        defer { try? reader.close() }
        while autoreleasepool(invoking: {
            let chunk = reader.readData(ofLength: 64 * 1024)
            if chunk.isEmpty { return false }
            writer.write(chunk)
            return true
        }) {}

        writer.write(Data("\r\n--\(boundary)--\r\n".utf8))
    }

    private func parseAlbums(_ raw: [[String: Any]]) -> [ServerAlbum] {
        raw.compactMap { dict in
            guard let id = dict["id"] as? String else { return nil }
            return ServerAlbum(
                id: id,
                name: dict["name"] as? String ?? id,
                isPrivate: dict["isPrivate"] as? Bool ?? false
            )
        }
    }

    private func cleanURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}
