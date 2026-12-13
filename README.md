# Mít Sync iOS — Ứng Dụng iPhone/iPad Tự Động Sao Lưu Ảnh & Video

Ứng dụng iOS thuần native viết bằng **Swift 5.10 + SwiftUI + PhotoKit + CryptoKit + SQLite3 + BackgroundTasks**, thiết kế đồng bộ hoàn toàn với bản Android (`F:\MitSyncAndroid`) và kết nối trực tiếp vào máy chủ **Web cho Mít** (`http://192.168.5.200:3000` LAN nhà / `https://khanhhuyen.store` Internet).

## Tính năng chính
- **Tự động định tuyến LAN & Internet (`khanhhuyen.store`):** Ưu tiên mạng nội bộ nhà (`192.168.5.200:3000`) cho tốc độ tối đa khi ở nhà; tự động chuyển sang `https://khanhhuyen.store` khi ra ngoài.
- **Giữ 100% ảnh gốc (`HEIC`/`JPEG`) & ngày chụp:** Đọc trực tiếp tài nguyên gốc từ `PHAssetResourceManager`, tự lấy bản gốc từ iCloud Photos nếu máy bật tối ưu dung lượng.
- **Lọc trùng SHA-256 theo lô (`/api/mobile/check-hashes`):** Băm SHA-256 theo luồng 64 KB (không ngốn RAM) và lưu cache vào SQLite3 cục bộ; bỏ qua 100% ảnh/video đã có trên server (kể cả trong thùng rác).
- **Tải Video nặng bền bỉ tới 2 GB:** Video trên 20 MB tự động chuyển sang chế độ **chia mảnh 8 MB** (`/api/photos/upload-chunk` + `/api/photos/upload-complete`) với cơ chế tự thử lại khi rớt mạng.
- **Sao lưu nền thông minh (`BGProcessingTask` + `BGAppRefreshTask`):** Chọn từng Album trên iPhone (`Gần đây / Camera`, `Zalo`, `Video`, `Yêu thích`...) và gắn thêm thư mục ngoài từ ứng dụng **Tệp (Files / iCloud Drive)**; tùy chọn *Chỉ Wi-Fi*, *Chỉ khi đang sạc*, *Giới hạn dung lượng video*, *Album đích*.
- **Share Extension cho Zalo iOS (`MitSyncShareExtension`):** Chọn ảnh/video ngay trong Zalo → bấm **Chia sẻ → Mít Sync** để đẩy thẳng lên `khanhhuyen.store` mà vẫn giữ nguyên ngày quay.
- **Giao diện chuẩn Apple HIG & UI/UX Pro Max:** Đồng bộ tông hồng dịu Mít Sync, hỗ trợ đầy đủ **Sáng & Tối (Light/Dark Mode)**, Dynamic Type và VoiceOver.

## Cấu trúc thư mục
- `project.yml` — Cấu hình **XcodeGen** sinh `MitSync.xcodeproj` gồm 2 target: `MitSync` và `MitSyncShareExtension`.
- `Shared/` — Mã nguồn dùng chung giữa App chính và Share Extension (`Models`, `PrefsStore` + Keychain App Group, `SyncDatabase` SQLite3, `MediaHashing`, `MitApiClient`).
- `MitSync/` — Ứng dụng chính (`App`, `Theme`, `Media`, `Sync`, `Views`, `Resources`).
- `MitSyncShareExtension/` — Tiện ích chia sẻ trực tiếp từ Zalo / Ảnh / Tệp.
- `.github/workflows/build-ios.yml` — Tự động biên dịch file `.ipa` trên GitHub Actions (`macos-15`) mà không cần máy Mac.
- `IOS_BUILD_AND_INSTALL_GUIDE.md` — Hướng dẫn chi tiết cách build `.ipa` và cài lên iPhone gia đình hoặc phát hành TestFlight/App Store.

## Cách kết nối nhanh (5 giây)
1. Mở `https://khanhhuyen.store` trên Safari iPhone → đăng nhập tài khoản Quản trị hoặc Gia đình → bấm thẻ tên tài khoản → bấm **Copy cấu hình**.
2. Mở ứng dụng **Mít Sync** → bấm **Dán cấu hình** → nhập mật khẩu → bấm **Đăng nhập & Kết nối**.
3. Tại tab **Sao lưu**, chọn Album `Gần đây / Camera` (và `Zalo` nếu có), bật **Tự động đồng bộ nền** rồi bấm **Đồng bộ ngay**.
