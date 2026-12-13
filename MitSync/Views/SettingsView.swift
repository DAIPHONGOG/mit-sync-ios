import SwiftUI

struct SettingsView: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.openURL) private var openURL

    @State private var lanURL = ""
    @State private var publicURL = ""
    @State private var showLogoutConfirm = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                // 1. Tài khoản đang đồng bộ
                MitCard {
                    Text("Tài khoản đang đồng bộ")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(MitColors.textPrimary)

                    Text("\(vm.displayName.isEmpty ? vm.username : vm.displayName) (@\(vm.username))")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(MitColors.primaryStrong)

                    Text("Vai trò: \(vm.role == "admin" ? "Quản trị (Admin)" : "Gia đình")")
                        .font(.caption)
                        .foregroundStyle(MitColors.textSecondary)

                    Button {
                        let target = vm.publicURL.isEmpty ? AppConstants.defaultPublicURL : vm.publicURL
                        if let url = URL(string: target) {
                            openURL(url)
                        }
                    } label: {
                        let cleanHost = (vm.publicURL.isEmpty ? AppConstants.defaultPublicURL : vm.publicURL)
                            .replacingOccurrences(of: "https://", with: "")
                            .replacingOccurrences(of: "http://", with: "")
                        Label("Mở Album Web (\(cleanHost))", systemImage: "safari.fill")
                            .font(.subheadline.weight(.heavy))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .background(MitColors.sky)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                // 2. Cấu hình Server (LAN & khanhhuyen.store)
                MitCard {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi")
                            .foregroundStyle(MitColors.sky)
                            .accessibilityHidden(true)
                        Text("Cấu hình Server (LAN & Internet)")
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(MitColors.textPrimary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("LAN nội bộ (Intel NUC)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(MitColors.textSecondary)
                        TextField(AppConstants.defaultLanURL, text: $lanURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(MitColors.background)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Địa chỉ Web Public")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(MitColors.textSecondary)
                        TextField(AppConstants.defaultPublicURL, text: $publicURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(MitColors.background)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        Task { await vm.updateServerURLs(lan: lanURL, pub: publicURL) }
                    } label: {
                        Text("Lưu & Kiểm tra kết nối")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .background(MitColors.primary)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                // 3. Bảo trì & Quyền riêng tư
                MitCard {
                    Text("Bảo trì & Quyền riêng tư")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(MitColors.textPrimary)

                    Button {
                        let base = (vm.publicURL.isEmpty ? AppConstants.defaultPublicURL : vm.publicURL)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        if let url = URL(string: "\(base)/privacy") {
                            openURL(url)
                        }
                    } label: {
                        Text("Chính sách quyền riêng tư")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .foregroundStyle(MitColors.textPrimary)
                            .background(MitColors.background)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(MitColors.border, lineWidth: 1)
                            )
                    }

                    Button {
                        Task { await vm.resetLocalCache() }
                    } label: {
                        Text("Quét đối chiếu lại SHA-256 với NUC")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .foregroundStyle(MitColors.textPrimary)
                            .background(MitColors.background)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(MitColors.border, lineWidth: 1)
                            )
                    }

                    Button(role: .destructive) {
                        showLogoutConfirm = true
                    } label: {
                        Label("Đăng xuất thiết bị này", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .foregroundStyle(MitColors.error)
                            .background(MitColors.errorContainer.opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(MitColors.errorBorder, lineWidth: 1)
                            )
                    }
                }
            }
            .padding(16)
        }
        .background(MitColors.background)
        .onAppear {
            lanURL = vm.lanURL
            publicURL = vm.publicURL
        }
        .confirmationDialog("Đăng xuất khỏi Mít Sync?", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("Đăng xuất", role: .destructive) {
                Task { await vm.logout() }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Thiết bị sẽ ngừng tự động sao lưu cho đến khi bạn đăng nhập lại.")
        }
    }
}
