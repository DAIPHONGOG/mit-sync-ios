import SwiftUI

struct PhotosView: View {
    @ObservedObject var vm: MainViewModel
    @State private var showMediaFilesPicker = false

    private let columns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    var body: some View {
        let visibleItems = vm.filteredPhoneMedia

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ảnh & Video trên iPhone")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(MitColors.textPrimary)
                    Text("\(visibleItems.count) tệp đang hiện · Chạm để chọn tải lên")
                        .font(.caption)
                        .foregroundStyle(MitColors.textSecondary)
                }
                Spacer()
                if !vm.selectedManualIds.isEmpty {
                    Button {
                        vm.uploadSelectedManual()
                    } label: {
                        Text("Tải (\(vm.selectedManualIds.count))")
                            .font(.caption.weight(.heavy))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .background(MitColors.primary)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .accessibilityLabel("Tải lên \(vm.selectedManualIds.count) tệp đã chọn")
                } else {
                    Button {
                        showMediaFilesPicker = true
                    } label: {
                        Label("Từ Tệp", systemImage: "doc.badge.plus")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 38)
                            .background(MitColors.skyContainer)
                            .foregroundStyle(MitColors.skyStrong)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(MitColors.surface)

            // Filter Chips (Tất cả / Zalo & App / Video / Chưa sao lưu)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MediaFilterTab.allCases) { tab in
                        let selected = vm.mediaFilter == tab
                        let cnt = vm.countForFilter(tab)
                        Button {
                            vm.mediaFilter = tab
                        } label: {
                            Text("\(tab.rawValue) (\(cnt))")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(selected ? MitColors.primary : MitColors.background)
                                .foregroundStyle(selected ? .white : MitColors.textPrimary)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? Color.clear : MitColors.border, lineWidth: 1)
                                )
                        }
                    }

                    if !visibleItems.isEmpty {
                        Button {
                            vm.selectAllUnsyncedInCurrentFilter()
                        } label: {
                            Text("Chọn chưa lưu")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(MitColors.skyContainer)
                                .foregroundStyle(MitColors.skyStrong)
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
            .background(MitColors.surface)

            Divider()

            if visibleItems.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: vm.mediaFilter == .zaloAndApps ? "bubble.left.and.bubble.right.fill" : "photo.on.rectangle.angled")
                        .font(.largeTitle)
                        .foregroundStyle(MitColors.primary.opacity(0.6))
                        .accessibilityHidden(true)
                    Text(vm.mediaFilter == .zaloAndApps
                         ? "Chưa thấy ảnh/video lưu từ Zalo trong Thư viện Ảnh.\nHãy bấm Lưu ảnh/video trong Zalo, hoặc nhấn giữ ảnh/video trong Zalo → Chia sẻ → Mít Sync, hoặc bấm nút \"Từ Tệp\" ở góc trên!"
                         : "Chưa tìm thấy ảnh hoặc video nào trong mục này.")
                        .font(.subheadline)
                        .foregroundStyle(MitColors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(visibleItems) { item in
                            let status = vm.statusByAssetId[item.id]
                            let inScope = item.isExternalFile
                                || vm.selectedAlbumIds.contains(item.bucketId)
                                || (item.isFromZaloOrExternalApp && vm.selectedAlbumIds.contains(AppConstants.virtualZaloSavedAlbumId))
                            let isPicked = vm.selectedManualIds.contains(item.id)

                            MediaGridCell(
                                item: item,
                                status: status,
                                inScope: inScope,
                                isPicked: isPicked,
                                onTap: { vm.toggleManualSelection(item.id) }
                            )
                        }
                    }
                    .padding(6)
                }
                .background(MitColors.background)
            }
        }
        .sheet(isPresented: $showMediaFilesPicker) {
            DocumentMediaFilesPicker { urls in
                vm.uploadPickedMediaFiles(urls: urls)
            }
        }
    }
}

private struct MediaGridCell: View {
    let item: PhoneMediaItem
    let status: SyncStatus?
    let inScope: Bool
    let isPicked: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            GeometryReader { geo in
                ZStack {
                    switch item.source {
                    case .photoLibrary(let localId):
                        AssetThumbnailView(assetId: localId, isVideo: item.isVideo, size: CGSize(width: 220, height: 220))
                            .frame(width: geo.size.width, height: geo.size.width)
                            .clipped()
                    case .externalFile(_, let url), .temporaryPickedFile(let url):
                        AssetThumbnailView(assetId: nil, externalURL: url, isVideo: item.isVideo, size: CGSize(width: 220, height: 220))
                            .frame(width: geo.size.width, height: geo.size.width)
                            .clipped()
                    }

                    // Zalo / App badge (top-left)
                    if item.isFromZaloOrExternalApp {
                        VStack {
                            HStack {
                                Text("Zalo/App")
                                    .font(.system(size: 8, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(MitColors.sky.opacity(0.88))
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                Spacer()
                            }
                            .padding(4)
                            Spacer()
                        }
                    }

                    // Video badge (bottom-left)
                    if item.isVideo {
                        VStack {
                            Spacer()
                            HStack {
                                HStack(spacing: 3) {
                                    Image(systemName: "video.fill")
                                        .font(.system(size: 9, weight: .bold))
                                    Text(MediaFormatters.formatMB(item.sizeBytes))
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.68))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                Spacer()
                            }
                            .padding(4)
                        }
                    }

                    // Status badge (top-right)
                    VStack {
                        HStack {
                            Spacer()
                            let badge = statusBadge
                            ZStack {
                                Circle()
                                    .fill(Color.white.opacity(0.92))
                                    .frame(width: 24, height: 24)
                                Image(systemName: badge.icon)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(badge.color)
                            }
                            .padding(4)
                        }
                        Spacer()
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isPicked ? MitColors.primary : Color.clear, lineWidth: isPicked ? 3 : 0)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.isVideo ? "Video" : "Ảnh") \(item.fileName), \(statusAccessibilityLabel)")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private var statusBadge: (icon: String, color: Color) {
        if isPicked { return ("checkmark.circle.fill", MitColors.primary) }
        switch status {
        case .synced: return ("checkmark.icloud.fill", MitColors.success)
        case .uploading: return ("icloud.and.arrow.up.fill", MitColors.sky)
        case .failed: return ("exclamationmark.circle.fill", MitColors.error)
        default:
            return inScope
                ? ("clock.fill", MitColors.warning)
                : ("icloud.slash.fill", Color.gray)
        }
    }

    private var statusAccessibilityLabel: String {
        if isPicked { return "đang chọn" }
        switch status {
        case .synced: return "đã sao lưu"
        case .uploading: return "đang tải lên"
        case .failed: return "lỗi tải lên"
        default: return inScope ? "chờ đồng bộ" : "chưa bật đồng bộ"
        }
    }
}
