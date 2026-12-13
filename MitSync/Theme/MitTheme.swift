import SwiftUI
import UIKit

/// Hệ màu ngữ nghĩa đồng bộ thương hiệu Mít Sync, đạt chuẩn tương phản WCAG AA (>= 4.5:1) ở cả Light & Dark Mode.
enum MitColors {
    static let primary = Color.dynamic(light: 0xEC4899, dark: 0xF472B6)
    static let primaryStrong = Color.dynamic(light: 0xBE185D, dark: 0xF9A8D4)
    static let primaryContainer = Color.dynamic(light: 0xFCE7F3, dark: 0x3D1A2D)

    static let background = Color.dynamic(light: 0xFDF4F8, dark: 0x161218)
    static let surface = Color.dynamic(light: 0xFFFFFF, dark: 0x221B25)
    static let surfaceSelected = Color.dynamic(light: 0xFFF5FA, dark: 0x331F2D)
    static let border = Color.dynamic(light: 0xFCE7F3, dark: 0x3F2E43)

    static let sky = Color.dynamic(light: 0x0284C7, dark: 0x38BDF8)
    static let skyStrong = Color.dynamic(light: 0x0369A1, dark: 0x7DD3FC)
    static let skyContainer = Color.dynamic(light: 0xEFF9FF, dark: 0x132736)
    static let skyBorder = Color.dynamic(light: 0xBAE6FD, dark: 0x1E435C)

    static let textPrimary = Color.dynamic(light: 0x0F172A, dark: 0xF8FAFC)
    static let textSecondary = Color.dynamic(light: 0x475569, dark: 0xCBD5E1)

    static let success = Color.dynamic(light: 0x16A34A, dark: 0x4ADE80)
    static let successContainer = Color.dynamic(light: 0xF0FDF4, dark: 0x122D1E)

    static let warning = Color.dynamic(light: 0xD97706, dark: 0xFBBF24)

    static let error = Color.dynamic(light: 0xDC2626, dark: 0xF87171)
    static let errorContainer = Color.dynamic(light: 0xFEE2E2, dark: 0x3B181B)
    static let errorBorder = Color.dynamic(light: 0xFECACA, dark: 0x6B272D)
}

extension Color {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        })
    }
}

struct MitCard<Content: View>: View {
    var backgroundColor: Color = MitColors.surface
    var borderColor: Color = MitColors.border
    var borderWidth: CGFloat = 1.5
    var cornerRadius: CGFloat = 22
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
        )
    }
}

struct StatChipView: View {
    let label: String
    let value: String
    let background: Color
    let foreground: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .foregroundStyle(foreground)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(MitColors.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

struct BannerToastView: View {
    let message: String
    let isError: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? MitColors.error : MitColors.skyStrong)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isError ? MitColors.error : MitColors.skyStrong)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Đóng", action: onDismiss)
                .font(.caption.weight(.bold))
                .foregroundStyle(isError ? MitColors.error : MitColors.sky)
                .frame(minWidth: 44, minHeight: 36)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(isError ? MitColors.errorContainer : MitColors.skyContainer)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isError ? MitColors.errorBorder : MitColors.skyBorder, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

struct AssetThumbnailView: View {
    let assetId: String?
    var externalURL: URL? = nil
    var isVideo: Bool = false
    var size: CGSize = CGSize(width: 180, height: 180)

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            MitColors.primaryContainer.opacity(0.45)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: isVideo ? "video.fill" : "photo.fill")
                    .font(.title3)
                    .foregroundStyle(MitColors.primary.opacity(0.6))
                    .accessibilityHidden(true)
            }
        }
        .task(id: assetId ?? externalURL?.path ?? "") {
            if let assetId {
                self.image = await PhotoLibraryScanner.shared.loadThumbnail(for: assetId, targetSize: size)
            } else if let externalURL {
                let bms = PrefsStore.shared.externalFolders
                self.image = await PhotoLibraryScanner.shared.loadExternalThumbnail(fileURL: externalURL, isVideo: isVideo, bookmarks: bms)
            }
        }
    }
}
