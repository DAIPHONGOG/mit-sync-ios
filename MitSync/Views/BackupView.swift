import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @ObservedObject var vm: MainViewModel
    @State private var showFolderPicker = false
    @State private var showMediaFilesPicker = false
    @State private var showZaloTips = false

    private let videoLimitOptions: [(mb: Int, label: String)] = [
        (100, "≤ 100 MB"),
        (200, "≤ 200 MB"),
        (500, "≤ 500 MB"),
        (0, "Không giới hạn")
    ]

    var body: some View {
        let counts = vm.syncedCountForSelectedScope()
        let pending = max(0, counts.total - counts.synced)
        let prog = vm.liveProgress

        ScrollView {
            LazyVStack(spacing: 14) {
                // 1. Thẻ Trạng thái & Nút Đồng bộ ngay
                MitCard {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(vm.siteTitle)
                                .font(.system(.title3, design: .rounded, weight: .heavy))
                                .foregroundStyle(MitColors.textPrimary)
                            Text("\(vm.displayName.isEmpty ? vm.username : vm.displayName) · \(vm.activeRouteLabel.isEmpty ? "Chưa kiểm tra đường truyền" : vm.activeRouteLabel)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(MitColors.sky)
                        }
                        Spacer()
                        Button {
                            Task {
                                await vm.refreshServerSummary()
                                await vm.scanPhoneMedia()
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.bold))
                                .foregroundStyle(MitColors.primary)
                                .frame(width: 44, height: 44)
                                .background(MitColors.primaryContainer.opacity(0.6))
                                .clipShape(Circle())
                        }
                        .accessibilityLabel("Làm mới trạng thái máy chủ và thư viện ảnh")
                    }

                    HStack(spacing: 8) {
                        StatChipView(
                            label: "Trên server",
                            value: "\(vm.totalServerPhotos)",
                            background: MitColors.primaryContainer.opacity(0.65),
                            foreground: MitColors.primaryStrong
                        )
                        StatChipView(
                            label: "Đã sao lưu",
                            value: "\(counts.synced)",
                            background: MitColors.successContainer,
                            foreground: MitColors.success
                        )
                        StatChipView(
                            label: "Chờ tải lên",
                            value: "\(pending)",
                            background: MitColors.skyContainer,
                            foreground: MitColors.sky
                        )
                    }

                    if prog.running {
                        VStack(alignment: .leading, spacing: 6) {
                            let mbText: String = prog.currentFileBytesTotal > 1_048_576
                                ? " · \(MediaFormatters.formatMB(prog.currentFileBytesSent)) / \(MediaFormatters.formatMB(prog.currentFileBytesTotal))"
                                : ""
                            let countText = prog.total > 0 ? " (\(prog.current)/\(prog.total))" : ""
                            Text("\(prog.phase)\(countText)\(mbText)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(MitColors.primaryStrong)

                            if prog.total > 0 {
                                let fileFrac = prog.currentFileBytesTotal > 0
                                    ? min(1.0, max(0.0, Double(prog.currentFileBytesSent) / Double(prog.currentFileBytesTotal)))
                                    : 0.0
                                let overall = min(1.0, max(0.0, (Double(max(0, prog.current - 1)) + fileFrac) / Double(prog.total)))
                                ProgressView(value: overall)
                                    .tint(MitColors.primary)
                            } else {
                                ProgressView()
                                    .tint(MitColors.primary)
                            }

                            if !prog.currentFile.isEmpty {
                                Text(prog.currentFile)
                                    .font(.caption2)
                                    .foregroundStyle(MitColors.textSecondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    } else if !prog.lastMessage.isEmpty {
                        Text(prog.lastMessage)
                            .font(.footnote)
                            .foregroundStyle(MitColors.textSecondary)
                    } else if vm.lastSyncAt > 0 {
                        Text("Lần đồng bộ gần nhất: \(MediaFormatters.formatDisplayTime(millis: vm.lastSyncAt))")
                            .font(.caption)
                            .foregroundStyle(MitColors.textSecondary)
                    }

                    if prog.running {
                        Button {
                            vm.cancelSync()
                        } label: {
                            Label("Tạm dừng đồng bộ", systemImage: "stop.circle.fill")
                                .font(.headline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 48)
                                .foregroundStyle(MitColors.error)
                                .background(MitColors.errorContainer)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    } else {
                        Button {
                            vm.syncNow()
                        } label: {
                            Label("Đồng bộ ngay (\(pending) mới)", systemImage: "arrow.triangle.2.circlepath")
                                .font(.headline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 48)
                                .background(MitColors.primary)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                // 2. Cài đặt Tự động sao lưu nền
                MitCard {
                    Text("Tự động sao lưu nền")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(MitColors.textPrimary)

                    ToggleRowView(
                        title: "Bật tự động đồng bộ nền",
                        subtitle: "Tự quét & đẩy ảnh/video mới qua iOS BackgroundTasks và khi mở app",
                        isOn: Binding(get: { vm.autoBackupEnabled }, set: { vm.setAutoBackup($0) })
                    )
                    Divider()
                    ToggleRowView(
                        title: "Chỉ đồng bộ khi có Wi-Fi",
                        subtitle: "Không tiêu tốn dung lượng 4G/5G",
                        isOn: Binding(get: { vm.wifiOnly }, set: { vm.setWifiOnly($0) })
                    )
                    Divider()
                    ToggleRowView(
                        title: "Chỉ đồng bộ khi đang sạc pin",
                        subtitle: "Phù hợp để sao lưu ban đêm khi iPhone cắm sạc",
                        isOn: Binding(get: { vm.chargingOnly }, set: { vm.setChargingOnly($0) })
                    )
                    Divider()
                    ToggleRowView(
                        title: "Bao gồm cả Video (Camera & Zalo)",
                        subtitle: "Video > 20 MB tự chia mảnh 8 MB bền bỉ (tối đa 2 GB)",
                        isOn: Binding(get: { vm.includeVideos }, set: { vm.setIncludeVideos($0) })
                    )

                    if vm.includeVideos {
                        Divider()
                        HStack {
                            Text("Giới hạn dung lượng video")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(MitColors.textPrimary)
                            Spacer()
                            Menu {
                                ForEach(videoLimitOptions, id: \.mb) { opt in
                                    Button(opt.label) { vm.setMaxVideoMb(opt.mb) }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(vm.maxVideoMb <= 0 ? "Không giới hạn" : "≤ \(vm.maxVideoMb) MB")
                                        .font(.subheadline.weight(.semibold))
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(MitColors.background)
                                .foregroundStyle(MitColors.primaryStrong)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .frame(minHeight: 44)
                        }
                    }

                    Divider()
                    HStack {
                        Text("Album đích trên server")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(MitColors.textPrimary)
                        Spacer()
                        Menu {
                            Button("Tự động (Theo tuổi bé + AI)") { vm.setTargetAlbum("auto") }
                            ForEach(vm.serverAlbums) { alb in
                                Button(alb.isPrivate ? "[Riêng tư] \(alb.name)" : alb.name) {
                                    vm.setTargetAlbum(alb.id)
                                }
                            }
                        } label: {
                            let label: String = vm.targetAlbumId == "auto"
                                ? "Tự động (Tuổi bé + AI)"
                                : (vm.serverAlbums.first(where: { $0.id == vm.targetAlbumId })?.name ?? vm.targetAlbumId)
                            HStack(spacing: 4) {
                                Text(label)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(MitColors.background)
                            .foregroundStyle(MitColors.primaryStrong)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .frame(minHeight: 44)
                    }
                }

                // 3. Khung Hỗ trợ Zalo iOS & Thư mục ngoài (Ứng dụng Tệp)
                MitCard(backgroundColor: MitColors.skyContainer, borderColor: MitColors.skyBorder) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles.tv.fill")
                            .foregroundStyle(MitColors.sky)
                            .accessibilityHidden(true)
                        Text("Lấy Ảnh & Video từ Zalo trên iPhone")
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(MitColors.skyStrong)
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showZaloTips.toggle()
                            }
                        } label: {
                            Text(showZaloTips ? "Ẩn mẹo" : "Hướng dẫn")
                                .font(.caption2.weight(.heavy))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(MitColors.surface)
                                .foregroundStyle(MitColors.skyStrong)
                                .clipShape(Capsule())
                        }
                    }

                    Text("Zalo trên iPhone không tự tạo thư mục riêng mà lưu ảnh (.JPG) & video (.MP4) vào Thư viện chung. Mít Sync v1.2 tự động tách riêng mục \"Ảnh & Video lưu từ Zalo / App\" bên dưới để bạn đồng bộ cực nhanh!")
                        .font(.caption)
                        .foregroundStyle(MitColors.textSecondary)

                    HStack(spacing: 8) {
                        Button {
                            vm.selectAllZaloAlbums()
                        } label: {
                            Label("Bật Ảnh/Video Zalo", systemImage: "checkmark.seal.fill")
                                .font(.caption.weight(.heavy))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(MitColors.sky)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        Button {
                            showMediaFilesPicker = true
                        } label: {
                            Label("Chọn tệp lẻ (Tệp)", systemImage: "doc.badge.plus")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(MitColors.surface)
                                .foregroundStyle(MitColors.primaryStrong)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(MitColors.border, lineWidth: 1)
                                )
                        }
                    }

                    Button {
                        showFolderPicker = true
                    } label: {
                        Label("Gắn cả thư mục từ ứng dụng Tệp (iCloud / Trên iPhone)", systemImage: "folder.badge.plus")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 42)
                            .background(MitColors.surface)
                            .foregroundStyle(MitColors.sky)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(MitColors.skyBorder, lineWidth: 1)
                            )
                    }

                    if showZaloTips {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("3 cách lấy 100% ảnh & video Zalo trên iPhone:")
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(MitColors.skyStrong)
                            Text("1. Tự động hoàn toàn: Mở Zalo → Cá nhân → Cài đặt → Tin nhắn → bật \"Tự động tải về\" / lưu ảnh cho nhóm Gia đình → bật mục \"Ảnh & Video lưu từ Zalo / App\" ngay bên dưới.")
                                .font(.caption2)
                                .foregroundStyle(MitColors.textPrimary)
                            Text("2. Chia sẻ trực tiếp không cần lưu máy: Nhấn giữ ảnh/video ngay trong khung chat Zalo → chọn Chia sẻ / Khác... → chọn Mít Sync.")
                                .font(.caption2)
                                .foregroundStyle(MitColors.textPrimary)
                            Text("3. Video/ảnh gửi dạng File gốc HD: Trong Zalo lưu vào Tệp, sau đó bấm \"Chọn tệp lẻ (Tệp)\" ở trên để đẩy thẳng lên khanhhuyen.store.")
                                .font(.caption2)
                                .foregroundStyle(MitColors.textPrimary)
                        }
                        .padding(10)
                        .background(MitColors.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !vm.externalFolders.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(vm.externalFolders) { folder in
                                HStack(spacing: 10) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(MitColors.sky)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(folder.displayName) (Tệp)")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(MitColors.textPrimary)
                                        Text("\(folder.itemCount) tệp (\(folder.videoCount) video)")
                                            .font(.caption2)
                                            .foregroundStyle(MitColors.textSecondary)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        vm.removeExternalFolder(id: folder.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(MitColors.error)
                                            .frame(width: 44, height: 44)
                                    }
                                    .accessibilityLabel("Gỡ thư mục \(folder.displayName)")
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(MitColors.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                }

                // 4. Danh sách Album trên iPhone
                HStack {
                    Text("Album trên iPhone (\(vm.selectedAlbumIds.count) đã chọn)")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(MitColors.textPrimary)
                    Spacer()
                }
                .padding(.top, 4)

                ForEach(vm.albums) { bucket in
                    let isSelected = vm.selectedAlbumIds.contains(bucket.id)
                    AlbumBucketRow(
                        bucket: bucket,
                        isSelected: isSelected,
                        onToggle: { vm.toggleAlbum(bucket.id) }
                    )
                }
            }
            .padding(16)
        }
        .background(MitColors.background)
        .sheet(isPresented: $showFolderPicker) {
            DocumentFolderPicker { url in
                vm.addExternalFolder(url: url)
            }
        }
        .sheet(isPresented: $showMediaFilesPicker) {
            DocumentMediaFilesPicker { urls in
                vm.uploadPickedMediaFiles(urls: urls)
            }
        }
    }
}

private struct ToggleRowView: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(MitColors.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(MitColors.textSecondary)
            }
        }
        .tint(MitColors.primary)
    }
}

private struct AlbumBucketRow: View {
    let bucket: PhoneAlbumBucket
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AssetThumbnailView(assetId: bucket.latestAssetId, size: CGSize(width: 120, height: 120))
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(bucket.name)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(MitColors.textPrimary)
                        .lineLimit(1)
                    if bucket.isZalo {
                        Text("Zalo")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(MitColors.sky)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(MitColors.skyContainer)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    if bucket.videoCount > 0 {
                        Text("\(bucket.videoCount) video")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(MitColors.success)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(MitColors.successContainer)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
                Text("\(bucket.subtitle) · \(bucket.photoCount) ảnh · \(bucket.videoCount) video")
                    .font(.caption)
                    .foregroundStyle(MitColors.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in onToggle() }))
                .labelsHidden()
                .tint(MitColors.primary)
                .accessibilityLabel("Bật đồng bộ album \(bucket.name)")
        }
        .padding(12)
        .background(isSelected ? MitColors.surfaceSelected : MitColors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isSelected ? MitColors.primary : MitColors.border, lineWidth: isSelected ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture(perform: onToggle)
    }
}

struct DocumentFolderPicker: UIViewControllerRepresentable {
    let onPicked: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPicked: (URL) -> Void
        init(onPicked: @escaping (URL) -> Void) { self.onPicked = onPicked }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let first = urls.first {
                onPicked(first)
            }
        }
    }
}

struct DocumentMediaFilesPicker: UIViewControllerRepresentable {
    let onPicked: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPicked: onPicked) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.image, .movie, .video, .mpeg4Movie, .quickTimeMovie]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPicked: ([URL]) -> Void
        init(onPicked: @escaping ([URL]) -> Void) { self.onPicked = onPicked }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if !urls.isEmpty {
                onPicked(urls)
            }
        }
    }
}
