import SwiftUI
import UIKit

struct LoginView: View {
    @ObservedObject var vm: MainViewModel

    @State private var lanURL: String = ""
    @State private var publicURL: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var showPassword = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Header nhận diện thương hiệu Mít Sync
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [MitColors.primary, MitColors.primaryStrong],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 78, height: 78)
                            .shadow(color: MitColors.primary.opacity(0.28), radius: 14, y: 6)

                        Image(systemName: "icloud.and.arrow.up.fill")
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.white)
                            .accessibilityHidden(true)
                    }

                    Text("Mít Sync")
                        .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                        .foregroundStyle(MitColors.textPrimary)

                    Text("Sao lưu ảnh & video lên khanhhuyen.store (LAN + Internet)")
                        .font(.subheadline)
                        .foregroundStyle(MitColors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 20)

                MitCard {
                    HStack {
                        Text("Kết nối máy chủ")
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(MitColors.textPrimary)
                        Spacer()
                        Button {
                            if let clip = UIPasteboard.general.string,
                               let parsed = vm.parsePastedConfig(clip) {
                                lanURL = parsed.lan
                                publicURL = parsed.pub
                                if !parsed.user.isEmpty { username = parsed.user }
                                vm.infoMessage = "Đã dán cấu hình kết nối từ Web!"
                            } else {
                                vm.errorMessage = "Không tìm thấy JSON cấu hình hợp lệ trong bộ nhớ tạm."
                            }
                        } label: {
                            Label("Dán cấu hình", systemImage: "doc.on.clipboard")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(MitColors.sky)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(MitColors.skyContainer)
                                .clipShape(Capsule())
                        }
                        .frame(minHeight: 44)
                        .accessibilityLabel("Dán cấu hình máy chủ từ trình duyệt Web")
                    }

                    LabeledInputField(
                        title: "Địa chỉ LAN nhà (ưu tiên tốc độ cao)",
                        placeholder: AppConstants.defaultLanURL,
                        text: $lanURL,
                        keyboard: .URL
                    )

                    LabeledInputField(
                        title: "Địa chỉ Web công khai (khi ra ngoài)",
                        placeholder: AppConstants.defaultPublicURL,
                        text: $publicURL,
                        keyboard: .URL
                    )

                    LabeledInputField(
                        title: "Tên đăng nhập (VD: admin, bo-mit...)",
                        placeholder: "Nhập tên đăng nhập",
                        text: $username,
                        contentType: .username
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mật khẩu")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(MitColors.textSecondary)
                        HStack(spacing: 8) {
                            Group {
                                if showPassword {
                                    TextField("Nhập mật khẩu", text: $password)
                                        .textContentType(.password)
                                } else {
                                    SecureField("Nhập mật khẩu", text: $password)
                                        .textContentType(.password)
                                }
                            }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                                    .foregroundStyle(MitColors.textSecondary)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(showPassword ? "Ẩn mật khẩu" : "Hiện mật khẩu")
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 4)
                        .frame(minHeight: 46)
                        .background(MitColors.background)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(MitColors.border, lineWidth: 1)
                        )
                    }

                    if !vm.errorMessage.isEmpty {
                        Text(vm.errorMessage)
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(MitColors.error)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !vm.infoMessage.isEmpty {
                        Text(vm.infoMessage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(MitColors.skyStrong)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Task {
                            await vm.login(
                                lanURL: lanURL,
                                publicURL: publicURL,
                                username: username,
                                password: password
                            )
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if vm.isLoading {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "link.badge.plus")
                                    .accessibilityHidden(true)
                                Text("Đăng nhập & Kết nối")
                                    .font(.headline.weight(.bold))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 50)
                        .background(
                            (vm.isLoading || password.isEmpty)
                                ? MitColors.primary.opacity(0.45)
                                : MitColors.primary
                        )
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .disabled(vm.isLoading || password.isEmpty)

                    Text("Lưu ý: Chỉ tài khoản Quản trị hoặc Gia đình (có quyền tải ảnh) mới đăng nhập được Mít Sync.")
                        .font(.caption)
                        .foregroundStyle(MitColors.textSecondary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 32)
        }
        .background(MitColors.background.ignoresSafeArea())
        .onAppear {
            lanURL = vm.lanURL
            publicURL = vm.publicURL
            username = vm.username
        }
    }
}

private struct LabeledInputField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(MitColors.textSecondary)
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(MitColors.background)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(MitColors.border, lineWidth: 1)
                )
        }
    }
}
