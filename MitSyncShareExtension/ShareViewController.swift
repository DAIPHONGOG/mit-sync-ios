import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SharedMediaItem: Identifiable {
    let id = UUID()
    let tempURL: URL
    let fileName: String
    let mimeType: String
    let sizeBytes: Int64
    let takenDate: Date
}

/// Share Extension cho phép chọn ảnh/video trong Zalo iOS, Ảnh hoặc Tệp → bấm Chia sẻ → Mít Sync.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let host = UIHostingController(
            rootView: ShareUploadView(
                extensionContext: extensionContext,
                onDismiss: { [weak self] in
                    self?.extensionContext?.completeRequest(returningItems: nil)
                }
            )
        )
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
    }
}

private struct ShareUploadView: View {
    let extensionContext: NSExtensionContext?
    let onDismiss: () -> Void

    private let prefs = PrefsStore.shared
    private let api = MitApiClient(prefs: .shared)

    @State private var items: [SharedMediaItem] = []
    @State private var isPreparing = true
    @State private var caption = ""
    @State private var isUploading = false
    @State private var progressRatio: Double = 0
    @State private var statusMessage = ""
    @State private var isError = false
    @State private var completedSuccess = false

    private let pinkPrimary = Color(red: 0.925, green: 0.282, blue: 0.600)
    private let pinkBg = Color(red: 0.992, green: 0.957, blue: 0.973)

    var totalSizeBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture {
                    if !isUploading { cleanupAndClose() }
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(pinkPrimary)
                            .frame(width: 40, height: 40)
                        Image(systemName: "icloud.and.arrow.up.fill")
                            .foregroundStyle(.white)
                            .font(.body.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tải lên \(prefs.siteTitle)")
                            .font(.headline.weight(.heavy))
                        Text(isPreparing
                             ? "Đang nhận tệp chia sẻ..."
                             : "Đã nhận \(items.count) tệp (hỗ trợ ảnh & video Zalo)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if !prefs.isLoggedIn {
                    Text("Bạn chưa đăng nhập ứng dụng Mít Sync. Hãy mở app Mít Sync trên iPhone để kết nối với khanhhuyen.store trước.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                    Button("Đóng") { cleanupAndClose() }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(pinkPrimary)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else if isPreparing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Đang chuẩn bị ảnh & video gốc...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
                } else if items.isEmpty {
                    Text("Không có tệp ảnh/video hợp lệ nào được chia sẻ.")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.red)
                    Button("Đóng") { cleanupAndClose() }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 46)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    Text("Đã nhận \(items.count) tệp (\(MediaFormatters.formatMB(totalSizeBytes))) từ Zalo / iOS")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    TextField("Ghi chú ngắn (tùy chọn)", text: $caption)
                        .disabled(isUploading)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    if isUploading {
                        ProgressView(value: progressRatio)
                            .tint(pinkPrimary)
                    }

                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isError ? .red : .green)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 10) {
                        Button("Đóng") { cleanupAndClose() }
                            .disabled(isUploading)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .background(Color(.secondarySystemBackground))
                            .foregroundStyle(.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                        Button {
                            if completedSuccess {
                                cleanupAndClose()
                            } else {
                                Task { await startUpload() }
                            }
                        } label: {
                            Text(isUploading ? "Đang tải..." : (completedSuccess ? "Xong" : "Tải lên ngay"))
                                .font(.subheadline.weight(.heavy))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 48)
                                .background(isUploading ? pinkPrimary.opacity(0.5) : pinkPrimary)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .disabled(isUploading)
                    }

                    if !completedSuccess && !isUploading {
                        Button {
                            queueToMainAppAndClose()
                        } label: {
                            Label("Chuyển sang Mít Sync tải nền (Video nặng)", systemImage: "tray.and.arrow.down.fill")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 40)
                                .background(Color(.secondarySystemBackground))
                                .foregroundStyle(pinkPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
            .padding(20)
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(pinkBg, lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
            .padding(.horizontal, 20)
        }
        .task {
            await extractSharedItems()
        }
    }

    private func extractSharedItems() async {
        defer { isPreparing = false }
        guard let inputItems = extensionContext?.inputItems as? [NSExtensionItem] else { return }

        var collected: [SharedMediaItem] = []
        for extItem in inputItems {
            guard let attachments = extItem.attachments else { continue }
            for provider in attachments {
                if let item = await loadItem(from: provider) {
                    collected.append(item)
                }
            }
        }
        items = collected
    }

    private func loadItem(from provider: NSItemProvider) async -> SharedMediaItem? {
        let preferredTypes: [(UTType, Bool)] = [
            (.movie, true),
            (.video, true),
            (.mpeg4Movie, true),
            (.quickTimeMovie, true),
            (.heic, false),
            (.png, false),
            (.jpeg, false),
            (.image, false),
            (.fileURL, false),
            (.data, false)
        ]

        for (utType, isVideoHint) in preferredTypes {
            if provider.hasItemConformingToTypeIdentifier(utType.identifier) {
                if let loaded = await copyFileRepresentation(provider: provider, typeId: utType.identifier, isVideoHint: isVideoHint) {
                    return loaded
                }
            }
        }

        // Fallback 1: Zalo chia sẻ URL trực tiếp tới tệp cục bộ
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
           let localURL = await loadLocalURLItem(provider: provider),
           let copied = copyFromExistingURL(localURL) {
            return copied
        }

        // Fallback 2: Zalo chia sẻ đối tượng UIImage trực tiếp từ bộ nhớ đệm
        if provider.canLoadObject(ofClass: UIImage.self),
           let memImage = await loadUIImageObject(provider: provider) {
            return memImage
        }

        return nil
    }

    private func loadLocalURLItem(provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL, url.isFileURL {
                    cont.resume(returning: url)
                } else if let data = item as? Data, let str = String(data: data, encoding: .utf8), let url = URL(string: str), url.isFileURL {
                    cont.resume(returning: url)
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    private func copyFromExistingURL(_ url: URL) -> SharedMediaItem? {
        let ext = url.pathExtension.lowercased()
        let isVid = MediaFormatters.supportedVideoExts.contains(ext)
        let isImg = MediaFormatters.supportedImageExts.contains(ext)
        guard isVid || isImg else { return nil }
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("share_url_\(UUID().uuidString).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            let attrs = try? FileManager.default.attributesOfItem(atPath: dest.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let taken = (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date) ?? Date()
            let name = url.lastPathComponent.isEmpty ? "zalo_media.\(ext)" : url.lastPathComponent
            let mime = MediaFormatters.inferMimeType(fileName: name, isVideo: isVid)
            return SharedMediaItem(tempURL: dest, fileName: name, mimeType: mime, sizeBytes: size, takenDate: taken)
        } catch {
            return nil
        }
    }

    private func loadUIImageObject(provider: NSItemProvider) async -> SharedMediaItem? {
        await withCheckedContinuation { cont in
            provider.loadObject(ofClass: UIImage.self) { obj, _ in
                guard let img = obj as? UIImage,
                      let data = img.jpegData(compressionQuality: 0.95) else {
                    cont.resume(returning: nil)
                    return
                }
                let name = "zalo_photo_\(Int(Date().timeIntervalSince1970)).jpg"
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("share_img_\(UUID().uuidString).jpg")
                do {
                    try data.write(to: dest, options: .atomic)
                    cont.resume(returning: SharedMediaItem(
                        tempURL: dest,
                        fileName: name,
                        mimeType: "image/jpeg",
                        sizeBytes: Int64(data.count),
                        takenDate: Date()
                    ))
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    private func copyFileRepresentation(provider: NSItemProvider, typeId: String, isVideoHint: Bool) async -> SharedMediaItem? {
        await withCheckedContinuation { cont in
            provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, _ in
                guard let url else {
                    cont.resume(returning: nil)
                    return
                }
                let ext = url.pathExtension.lowercased()
                let isVid = isVideoHint || MediaFormatters.supportedVideoExts.contains(ext)
                let isImg = MediaFormatters.supportedImageExts.contains(ext) || (!isVid && typeId != UTType.data.identifier)
                if !isVid && !isImg {
                    cont.resume(returning: nil)
                    return
                }

                let safeExt = ext.isEmpty ? (isVid ? "mp4" : "jpg") : ext
                let originalName = url.lastPathComponent.isEmpty
                    ? (isVid ? "zalo_video_\(Int(Date().timeIntervalSince1970)).\(safeExt)" : "shared_\(Int(Date().timeIntervalSince1970)).\(safeExt)")
                    : url.lastPathComponent
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("share_\(UUID().uuidString).\(safeExt)")

                do {
                    try FileManager.default.copyItem(at: url, to: dest)
                    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                    let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                    let taken = (attrs?[.creationDate] as? Date) ?? (attrs?[.modificationDate] as? Date) ?? Date()
                    let mime = MediaFormatters.inferMimeType(fileName: originalName, isVideo: isVid)
                    cont.resume(returning: SharedMediaItem(
                        tempURL: dest,
                        fileName: originalName,
                        mimeType: mime,
                        sizeBytes: size,
                        takenDate: taken
                    ))
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    private func startUpload() async {
        isUploading = true
        isError = false
        progressRatio = 0
        statusMessage = "Đang kết nối khanhhuyen.store..."

        do {
            let ep = try await api.resolveEndpoint()
            let totalCount = items.count
            for (idx, item) in items.enumerated() {
                statusMessage = "Đang tải \(idx + 1)/\(totalCount): \(item.fileName) (\(ep.label))"
                try await api.uploadMediaFile(
                    fileURL: item.tempURL,
                    fileName: item.fileName,
                    mimeType: item.mimeType,
                    sizeBytes: item.sizeBytes,
                    takenDateYMD: MediaFormatters.formatDateYMD(item.takenDate),
                    albumId: prefs.targetAlbumId,
                    caption: caption,
                    endpoint: ep,
                    onProgress: { sent, totalBytes in
                        Task { @MainActor in
                            let frac = totalBytes > 0 ? min(1.0, max(0.0, Double(sent) / Double(totalBytes))) : 0.5
                            progressRatio = (Double(idx) + frac) / Double(totalCount)
                            if totalBytes > 1_048_576 {
                                statusMessage = "Đang tải \(idx + 1)/\(totalCount): \(MediaFormatters.formatMB(sent)) / \(MediaFormatters.formatMB(totalBytes))"
                            }
                        }
                    }
                )
                progressRatio = Double(idx + 1) / Double(totalCount)
            }
            completedSuccess = true
            statusMessage = "Đã tải xong \(totalCount) tệp lên \(prefs.siteTitle)!"
        } catch {
            isError = true
            statusMessage = error.localizedDescription
        }
        isUploading = false
    }

    private func queueToMainAppAndClose() {
        var queued = 0
        for item in items {
            if (try? SharedUploadQueue.shared.enqueue(
                tempFileURL: item.tempURL,
                originalFileName: item.fileName,
                mimeType: item.mimeType,
                sizeBytes: item.sizeBytes,
                takenDate: item.takenDate,
                caption: caption
            )) != nil {
                queued += 1
            }
        }
        isError = false
        completedSuccess = true
        statusMessage = "Đã đưa \(queued) tệp vào hàng đợi Mít Sync! Mở app Mít Sync để tự động tải nền."
        if let url = URL(string: "mitsync://process-queue") {
            extensionContext?.open(url, completionHandler: nil)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            cleanupAndClose()
        }
    }

    private func cleanupAndClose() {
        for it in items {
            try? FileManager.default.removeItem(at: it.tempURL)
        }
        onDismiss()
    }
}
