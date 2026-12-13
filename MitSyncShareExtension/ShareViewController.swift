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
            (.image, false),
            (.fileURL, false)
        ]

        for (utType, isVideoHint) in preferredTypes {
            if provider.hasItemConformingToTypeIdentifier(utType.identifier) {
                if let loaded = await copyFileRepresentation(provider: provider, typeId: utType.identifier, isVideoHint: isVideoHint) {
                    return loaded
                }
            }
        }
        return nil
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
                let isImg = MediaFormatters.supportedImageExts.contains(ext) || !isVid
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

    private func cleanupAndClose() {
        for it in items {
            try? FileManager.default.removeItem(at: it.tempURL)
        }
        onDismiss()
    }
}
