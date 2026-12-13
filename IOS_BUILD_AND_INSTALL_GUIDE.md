# Hướng Dẫn Build & Cài Đặt Mít Sync Lên iPhone (Từ Máy Windows)

Vì Apple chỉ cho phép biên dịch ứng dụng iOS trên macOS/Xcode, dự án `F:\MitSyncIOS` đã được cấu hình sẵn **XcodeGen (`project.yml`)** và **GitHub Actions (`macos-15`)** để bạn build ra file `.ipa` miễn phí ngay từ máy Windows.

---

## Cách 1: Build `.ipa` miễn phí trên GitHub Actions & cài bằng Sideloadly / AltStore (Khuyên dùng cho gia đình)

### Bước 1: Tạo file `.ipa` tự động (không cần máy Mac)
1. Tạo một kho lưu trữ **GitHub Private** mới (ví dụ: `mit-sync-ios`).
2. Đẩy toàn bộ thư mục `F:\MitSyncIOS` lên nhánh `main` của kho vừa tạo:
   ```powershell
   cd F:\MitSyncIOS
   git init
   git add .
   git commit -m "Khoi tao Mit Sync iOS v1.1.0"
   git branch -M main
   git remote add origin https://github.com/<tai-khoan-cua-ban>/mit-sync-ios.git
   git push -u origin main
   ```
3. Mở GitHub → tab **Actions** → chọn workflow **Build MitSync iOS IPA** → chờ khoảng 3–4 phút.
4. Bấm vào lượt chạy hoàn tất → tải về artifact **`MitSync-iOS-IPA`** và giải nén lấy file **`MitSync-iOS-v1.1.0-unsigned.ipa`**.

### Bước 2: Cài lên iPhone từ Windows bằng Sideloadly (hoặc AltStore / SideStore)
1. Cài **Sideloadly** trên Windows ([sideloadly.io](https://sideloadly.io)) và kết nối iPhone qua cáp USB.
2. Kéo file `MitSync-iOS-v1.1.0-unsigned.ipa` vào Sideloadly, nhập Apple ID của bạn → bấm **Start**.
3. Trên iPhone: vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → bấm **Tin cậy** chứng chỉ Apple ID của bạn.
4. *(Lưu ý với Apple ID miễn phí)*: Chứng chỉ gia hạn mỗi 7 ngày (bật Wi-Fi Refresh trong Sideloadly hoặc dùng SideStore để tự gia hạn trên iPhone). Nếu không dùng Share Extension với tài khoản miễn phí có giới hạn App ID, có thể chọn gỡ Extension khi ký hoặc dùng tài khoản Apple Developer.

---

## Cách 2: Mở bằng Xcode trên máy Mac để phát hành TestFlight / App Store
1. Cài XcodeGen trên Mac:
   ```bash
   brew install xcodegen
   ```
2. Sinh project Xcode:
   ```bash
   cd MitSyncIOS
   xcodegen generate
   open MitSync.xcodeproj
   ```
3. Trong Xcode → chọn target **`MitSync`** và **`MitSyncShareExtension`** → tab **Signing & Capabilities**:
   - Chọn **Team** Apple Developer của bạn.
   - Đảm bảo **App Groups** (`group.store.khanhhuyen.mitsync`) được bật khớp nhau ở cả 2 target.
4. Chọn **Product → Archive** → **Distribute App → TestFlight & App Store**.
5. Chính sách quyền riêng tư đã sẵn sàng tại: `https://khanhhuyen.store/privacy`.

---

## Lưu ý về Sao lưu nền trên iOS
- Khác với Android, iOS quản lý chặt tác vụ nền bằng `BGTaskScheduler`. Ứng dụng tự chạy mạnh nhất khi:
  - Bật **Làm mới ứng dụng trong nền (Background App Refresh)** cho Mít Sync trong Cài đặt iPhone.
  - Cắm sạc iPhone kết nối Wi-Fi nhà (ban đêm) — `BGProcessingTask` sẽ tự chạy và đẩy toàn bộ ảnh/video mới trong ngày qua LAN tốc độ cao.
- Với ảnh/video trong **Zalo iOS**, bạn chỉ cần chọn ảnh/video trong Zalo → bấm **Chia sẻ → Mít Sync** để tải thẳng lên `khanhhuyen.store` ngay lập tức mà không cần lưu về Thư viện Ảnh.
