# AttendanceApp

Hệ thống quản lý chấm công và đơn từ nhân sự đa nền tảng.

| Thành phần | Công nghệ |
| --- | --- |
| Backend | ASP.NET Core Web API .NET 11, EF Core SQL Server, JWT Bearer và refresh token, OpenAPI, QuestPDF, ClosedXML, Firebase Admin SDK |
| Cơ sở dữ liệu | SQL Server Express |
| Web quản trị | React, TypeScript, Vite, Ant Design, Leaflet/OpenStreetMap |
| Mobile | Flutter/Dart cho Android và iOS, Geolocator, Mobile Scanner, Flutter Secure Storage và Firebase Cloud Messaging |

## Backend và SQL Server

Cài .NET 11 SDK. Trên Windows có thể dùng `winget install Microsoft.DotNet.SDK.11`. Lệnh `dotnet --version` ở thư mục gốc phải trả về SDK 11.0.x.

Nếu đã có cơ sở dữ liệu phát triển, dùng lại cấu hình hiện có. Với cơ sở dữ liệu mới, tạo `AttendanceManagementDB_65131638` trên SQL Server Express rồi chạy `database/01_schema.sql`, `database/02_seed_dev.sql` và `database/03_test_constraints.sql` theo thứ tự. Script seed dùng giá trị giữ chỗ cho mật khẩu, nên tài khoản thử nghiệm cần được thiết lập mật khẩu theo cơ chế băm của backend.

Đặt `ConnectionStrings:AttendanceDb` và `Jwt:SigningKey` trong .NET user-secrets hoặc biến môi trường. Khóa ký phải là chuỗi Base64 của ít nhất 32 byte ngẫu nhiên. Cấu hình Firebase Admin bằng thông tin xác thực của dự án phát triển khi triển khai gửi thông báo. Giữ khóa và chuỗi kết nối ngoài Git.

```cmd
dotnet run --project backend --launch-profile http
```

Mở `http://localhost:5175/health/db` để kiểm tra kết nối SQL Server và `http://localhost:5175/openapi/v1.json` để xem tài liệu API trong môi trường phát triển.

## Web quản trị

Dùng Node.js 22.12 trở lên.

```cmd
cd admin-web
npm ci
npm run dev
```

Mở địa chỉ Vite in ra. Vite chuyển tiếp `/api` đến `http://localhost:5175` mặc định. Có thể đặt biến môi trường `ATTENDANCE_API_TARGET` để đổi backend khi phát triển. Thử đăng nhập bằng tài khoản quản trị đã thiết lập trong cơ sở dữ liệu.

## Mobile

Cài Flutter SDK 3.50.2 và công cụ Android của Android Studio, sau đó chạy `flutter doctor`.

```cmd
cd mobile
flutter pub get
flutter run
```

Để bật FCM, liên kết ứng dụng với dự án Firebase của bạn bằng `flutterfire configure` và khởi tạo Firebase trong ứng dụng. Khi cấu hình iOS, bổ sung APNs trong Firebase và kiểm thử trên macOS. Các thư viện GPS, QR, bản đồ, xuất PDF/Excel và thông báo đã được khai báo để tích hợp khi làm các màn hình và API tương ứng. Chính sách CSDL giữ nguyên theo đề tài với xóa mềm, năm trường log và các tham chiếu logic giữa bảng.
