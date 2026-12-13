import Photos
import SwiftUI
import UIKit

@main
struct MitSyncApp: App {
    @StateObject private var vm = MainViewModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        BackgroundSyncManager.shared.registerBackgroundTasks()
    }

    var body: some Scene {
        WindowGroup {
            RootContainerView(vm: vm)
                .task {
                    await vm.onAppearLoad()
                }
                .onOpenURL { url in
                    vm.handleIncomingURL(url)
                }
                .onChange(of: scenePhase) { newPhase in
                    switch newPhase {
                    case .active:
                        Task { await vm.onAppearLoad() }
                    case .background:
                        BackgroundSyncManager.shared.applySchedule()
                    default:
                        break
                    }
                }
        }
    }
}

struct RootContainerView: View {
    @ObservedObject var vm: MainViewModel
    @State private var selectedTab = 1

    var body: some View {
        Group {
            if !vm.isLoggedIn {
                LoginView(vm: vm)
            } else {
                VStack(spacing: 0) {
                    if !vm.errorMessage.isEmpty {
                        BannerToastView(message: vm.errorMessage, isError: true) {
                            vm.clearMessages()
                        }
                    } else if !vm.infoMessage.isEmpty {
                        BannerToastView(message: vm.infoMessage, isError: false) {
                            vm.clearMessages()
                        }
                    }

                    if !vm.hasPhotoPermission {
                        PhotoPermissionCard(
                            isDenied: vm.photoAuthStatus == .denied || vm.photoAuthStatus == .restricted,
                            onRequest: {
                                Task { await vm.requestPhotoPermission() }
                            }
                        )
                    }

                    TabView(selection: $selectedTab) {
                        PhotosView(vm: vm)
                            .tabItem {
                                Label("Ảnh & Video", systemImage: "photo.on.rectangle.angled")
                            }
                            .tag(0)

                        BackupView(vm: vm)
                            .tabItem {
                                Label("Sao lưu", systemImage: "icloud.and.arrow.up")
                            }
                            .tag(1)

                        SettingsView(vm: vm)
                            .tabItem {
                                Label("Cài đặt", systemImage: "gearshape.fill")
                            }
                            .tag(2)
                    }
                    .tint(MitColors.primary)
                }
                .background(MitColors.background.ignoresSafeArea())
            }
        }
    }
}

private struct PhotoPermissionCard: View {
    let isDenied: Bool
    let onRequest: () -> Void

    var body: some View {
        MitCard {
            Text("Cần quyền truy cập Ảnh & Video")
                .font(.headline.weight(.heavy))
                .foregroundStyle(MitColors.textPrimary)
            Text("Cho phép Mít Sync đọc ảnh, video gốc và ngày chụp để tự động sao lưu lên khanhhuyen.store.")
                .font(.footnote)
                .foregroundStyle(MitColors.textSecondary)
            Button {
                if isDenied, let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                } else {
                    onRequest()
                }
            } label: {
                Text(isDenied ? "Mở Cài đặt iPhone để cấp quyền" : "Cấp quyền ngay")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(MitColors.primary)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }
}
