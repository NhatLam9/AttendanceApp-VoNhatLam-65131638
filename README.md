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

Nếu đã có cơ sở dữ liệu phát triển, dùng lại cấu hình hiện có. Với cơ sở dữ liệu mới, tạo `AttendanceManagementDB_65131638` trên SQL Server Express rồi chạy `database/01_schema.sql`, `database/02_seed_dev.sql` và `database/03_test_constraints.sql` theo thứ tự. Với cơ sở dữ liệu mới hoặc hiện có, chạy thêm `database/05_push_notifications.sql` để thêm dữ liệu đăng ký thiết bị và hàng đợi FCM. Script seed dùng giá trị giữ chỗ cho mật khẩu, nên tài khoản thử nghiệm cần được thiết lập mật khẩu theo cơ chế băm của backend.

Đặt `ConnectionStrings:AttendanceDb` và `Jwt:SigningKey` trong .NET user-secrets hoặc biến môi trường. Khóa ký phải là chuỗi Base64 của ít nhất 32 byte ngẫu nhiên. Cấu hình Firebase Admin bằng thông tin xác thực của dự án phát triển khi triển khai gửi thông báo. Giữ khóa và chuỗi kết nối ngoài Git.

```cmd
dotnet run --project backend --launch-profile http
```

Mở `http://localhost:5175/health/db` để kiểm tra kết nối SQL Server và `http://localhost:5175/openapi/v1.json` để xem tài liệu API trong môi trường phát triển.

API đăng nhập `POST /api/auth/login` nhận tối đa 10 yêu cầu trong mỗi cửa sổ 60 giây cho một địa chỉ IP mà backend nhìn thấy. Yêu cầu vượt ngưỡng trả về HTTP 429 và thời gian chờ qua `Retry-After`. Bộ đếm lưu trong bộ nhớ của tiến trình backend. Khi triển khai qua reverse proxy, cấu hình xác thực proxy và địa chỉ client trước khi dùng ngưỡng này cho nhiều người dùng.

Lần sai thứ 3 của cùng một tài khoản khóa đăng nhập 30 giây. Sau khi hết khóa, bộ đếm tiếp tục từ 3. Lần sai thứ 5 khóa 60 giây. Các yêu cầu trong thời gian khóa trả HTTP 423 và `Retry-After`; bộ đếm không tăng. Đăng nhập đúng, hết đợt khóa 60 giây, hoặc 15 phút không có lần sai mới sẽ bắt đầu lại chu kỳ. Bộ đếm theo tài khoản nằm trong bộ nhớ của tiến trình backend.

## Sao lưu và khôi phục CSDL

Dùng `database/backup-sql-express.ps1` để tạo bản sao lưu SQL Server Express. Xem [hướng dẫn sao lưu định kỳ và khôi phục CSDL](database/backup-restore.md).

## Đổi và đặt lại mật khẩu

Trên Web Admin, mục **Tài khoản** hiển thị họ tên, mã nhân viên, phòng ban và chức vụ của người đang đăng nhập.

Chạy `database/11_password_recovery.sql` trước khi khởi động backend phiên bản này. Trên Flutter và Web Admin, mở hồ sơ để đổi mật khẩu hoặc chọn **Quên mật khẩu** ở màn hình đăng nhập. Người dùng có thể đăng nhập bằng tên đăng nhập hoặc email đăng ký. Khi quên mật khẩu, chỉ cần nhập email đã đăng ký. Nếu nhiều tài khoản dùng chung email, dùng tên đăng nhập và nhờ quản trị cập nhật email riêng trước khi xin mã. Mã gồm 6 chữ số, có hiệu lực 15 phút và chỉ dùng một lần.

Cấu hình SMTP trong user-secrets của backend hoặc biến môi trường. Ví dụ dùng Gmail với cổng STARTTLS 587:

```powershell
dotnet user-secrets set "PasswordEmail:Host" "smtp.gmail.com" --project .\backend
dotnet user-secrets set "PasswordEmail:Port" "587" --project .\backend
dotnet user-secrets set "PasswordEmail:Username" "<email gửi>" --project .\backend
dotnet user-secrets set "PasswordEmail:Password" "<mật khẩu ứng dụng SMTP>" --project .\backend
```

Mặc định địa chỉ gửi là địa chỉ SMTP. Có thể cấu hình `PasswordEmail:From` nếu nhà cung cấp cho phép dùng địa chỉ khác. Mặc định email quản trị nhận thông báo là `vonhatlam1805@gmail.com`. Đặt `PasswordEmail:AdminAddress` để thay thế. Cho SMTP dùng TLS ngầm, đặt `PasswordEmail:ImplicitTls=true` và chọn cổng tương ứng.

Khi thông tin yêu cầu quên mật khẩu khớp với tài khoản đang hoạt động, backend gửi mã đặt lại đến email đã đăng ký. Sau khi SMTP chấp nhận email chứa mã, backend gửi thông báo riêng cho quản trị gồm tên đăng nhập và trạng thái yêu cầu. Mã đặt lại chỉ có trong email người dùng.

Sau khi người dùng đổi hoặc đặt lại thành công, backend thu hồi các phiên cũ rồi xếp email thông báo riêng cho người dùng và quản trị. Hàng đợi gửi chạy trong tiến trình backend. Cần SMTP được cấu hình để gửi mail và chức năng quên mật khẩu hoạt động.

## Web quản trị

Dùng Node.js 22.12 trở lên.

```cmd
cd admin-web
npm ci
npm run dev
```

Mở địa chỉ Vite in ra. Vite chuyển tiếp `/api` đến `http://localhost:5175` mặc định. Có thể đặt biến môi trường `ATTENDANCE_API_TARGET` để đổi backend khi phát triển. Thử đăng nhập bằng tài khoản quản trị đã thiết lập trong cơ sở dữ liệu.

### Dashboard và phân quyền Web Admin

Chạy `database/14_web_permissions.sql` sau các bản cập nhật hiện có và trước khi khởi động backend mới. Cấu hình quyền dùng một cột JSON trong `roles`. Tài khoản vẫn nằm trong `employees` và được gán vai trò bằng `role_id`. Danh mục chức năng và thao tác được định nghĩa trong backend. CSDL giữ 16 bảng, không thêm khóa ngoại.

Sau đăng nhập, mục **Tổng quan** hiển thị số liệu và thao tác nhanh theo quyền. Mặc định HR xem toàn bộ phòng ban, Quản lý xem phòng ban của mình. Admin vào **Phân quyền** để thêm vai trò và cấp quyền, sau đó vào **Nhân sự** để gán vai trò cho tài khoản. Admin hệ thống giữ quyền quản trị tài khoản và phân quyền. API kiểm tra quyền hiện hành theo phiên ở mỗi yêu cầu, Web tải lại danh sách quyền khi cửa sổ được lấy lại tiêu điểm hoặc phiên được làm mới.

Khi thêm hoặc sửa hồ sơ nhân viên, vai trò **Quản lý phòng ban** tự gán chức vụ **Trưởng phòng** (mã chức vụ `MANAGER`), còn vai trò **Nhân viên** tự gán chức vụ **Nhân viên** (mã `STAFF`). Hai chức vụ này cần có trong danh mục. Hồ sơ cũ áp dụng quy tắc khi lưu lại.

### Mã đơn và luồng duyệt

Dừng backend, sao lưu CSDL, rồi chạy `database/15_request_display_codes.sql` sau bản `14_web_permissions.sql`. Script đổi mã đơn hiện có sang mẫu `GT-yyMMdd-0001` (giải trình) hoặc `NP-yyMMdd-0001` (nghỉ phép). Ngày trong mã là ngày tạo đơn theo giờ Việt Nam. Dãy số dùng chung, tăng liên tục và có thể có khoảng trống. Mã cũ vẫn tìm được trên lịch sử đơn và Web Admin để đối chiếu PDF/QR từng phát hành. ID đơn và liên kết dữ liệu giữ nguyên.

Chạy `database/16_employee_role_codes.sql` sau bản 15. Khi thêm tài khoản trên Web Admin, hệ thống sinh mã theo vai trò: `NV` cho Nhân viên, `AD` cho Quản trị hệ thống, `QL` cho Quản lý phòng ban và `HR` cho Quản lý nhân sự. Mỗi tiền tố có dãy số riêng, định dạng ít nhất ba chữ số. Vai trò tùy chỉnh dùng dãy `NV`. Đổi vai trò hoặc chức vụ không đổi mã hồ sơ đã cấp.

Tài khoản Nhân viên, Quản lý phòng ban và HR có thể nộp đơn cá nhân trên Flutter. Đơn của người có vai trò Quản lý phòng ban hoặc chức vụ Trưởng phòng/Giám đốc do HR được cấp quyền xử lý. Người nộp không thể duyệt hoặc từ chối đơn của chính mình. Phạm vi phòng ban vẫn do quyền được cấp quyết định.

Mục **Báo cáo** trên Web Admin mở biểu mẫu xuất bảng công theo kỳ. Badge **Đơn từ** chỉ đếm các đơn chờ mà tài khoản đang đăng nhập được xử lý.

### Xung đột chấm công và email nghỉ phép

Đơn đang chờ hoặc bị từ chối không chặn chấm công. Khi duyệt đơn, backend kiểm tra lượt vào và ra trong khoảng nghỉ. Nếu có lượt đã ghi, API báo xung đột để người duyệt đối chiếu. Ngày nghỉ đã duyệt chặn chấm công vào và ra. Lịch làm việc và các báo cáo vẫn có thể hiển thị ca với trạng thái nghỉ phép.

Khi đơn nghỉ phép được duyệt hoặc từ chối, backend lưu thông báo app cùng một mục chờ gửi email. Tiến trình nền sử dụng cấu hình SMTP `PasswordEmail` và gửi email kết quả kèm mã đơn đến địa chỉ hồ sơ của người nộp. Khi SMTP chưa được cấu hình, thông báo app vẫn hoạt động và email vẫn nằm trong hàng đợi. Email có địa chỉ hợp lệ được thử gửi tối đa bốn lần.

## Mobile

Cài Flutter SDK 3.50.2 và công cụ Android của Android Studio, sau đó chạy `flutter doctor`.

```cmd
cd mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5175
```

Lệnh trên dùng cho máy ảo Android với backend đang chạy trên cùng máy tính. Mỗi lần mở app từ đầu, app hiển thị **Đăng nhập nhân viên**. Sau khi đăng nhập thành công, app chuyển sang **Trang chủ**. Chọn **Chấm công**, **Lịch sử**, **Lịch làm việc**, **Đơn nghỉ phép** hoặc **Hồ sơ nhân viên** từ đây. Tài khoản cần có ca hôm nay và đứng trong bán kính của điểm chấm công được phân. Ca dùng ngày, giờ Việt Nam. Nhân viên có thể chấm công vào trước khi ca kết thúc và chấm công ra sau lượt vào trong cùng ngày.

Chọn **Lấy vị trí** để xem vị trí vừa đo, khoảng cách đến điểm được phân và bán kính cho phép. Bản đồ nền OpenStreetMap cần kết nối mạng. Khi nhấn **Chấm công vào** hoặc **Chấm công ra**, ứng dụng lấy vị trí mới và backend kiểm tra vùng trước khi lưu.

Chấm công mặc định dùng GPS. Để phát QR theo UC17, đăng nhập Web Admin bằng tài khoản Admin, vào **Cấu hình → Điểm chấm công**, chọn một dòng rồi chọn **Thao tác → Phát QR chấm công**. Giữ cửa sổ QR mở tại điểm chấm công. Mã tự làm mới và Flutter kiểm tra GPS cùng mã đã quét. Khi các điểm đã có màn hình phát mã, đặt `Attendance__RequireQr=true` cho backend để yêu cầu QR ở mọi lượt chấm công. Mã có định dạng `v1.<locationId>.<issuedAtUnixMs>.<hmacHex>` và hết hạn sau 30 giây. Chữ ký HMAC-SHA256 dùng 32 byte giải mã từ `qr_secret` của điểm chấm công để ký ba trường đầu, gồm các dấu chấm, dưới dạng ASCII.

## Hủy đơn nghỉ phép

Trên Flutter, vào **Trang chủ → Đơn nghỉ phép → Đơn đã gửi**. Chọn **Hủy đơn** trên đơn đang chờ duyệt rồi xác nhận. Đơn chuyển sang **Đã hủy** và vẫn hiển thị trong lịch sử. Backend giữ nguyên số ngày phép đã dùng và giải phóng số ngày đang dự kiến cho đơn chờ duyệt.

## Giải trình chấm công và bù công

Chạy các bản cập nhật SQL Server từ `database/06_attendance_explanations.sql` đến `database/10_review_notifications_and_adjustments.sql` theo thứ tự. Bản `07_explanation_evidence.sql` lưu ảnh trong `requests`. Bản `10_review_notifications_and_adjustments.sql` ghi lịch sử sửa lượt chấm công vào `audit_logs`. Với cơ sở dữ liệu đã chạy phiên bản cũ của hai bản này, sao lưu trước rồi dừng backend, chạy lại `07` và `10` để chuyển dữ liệu hiện có. Khởi động backend phiên bản mới sau khi cả hai script hoàn tất. Trong thư mục `mobile`, chạy `flutter pub get` để cài các gói đã khai báo, rồi khởi động lại app. Trong danh mục **Loại đơn**, cần loại `EXPLAIN` đang hoạt động.

1. Trên Flutter, vào **Trang chủ → Lịch sử**. Bật **Hiện ca chưa chấm công** nếu ca chưa có lượt nào. Chọn **Giải trình ca này**, nhập giờ, lý do và chọn ảnh minh chứng JPG/PNG tối đa 2 MB cho lượt còn thiếu.
2. Trên Web Admin, vào **Đơn giải trình** để xem giờ đề nghị, ca, các lượt đã ghi và ảnh minh chứng. Có thể duyệt và bù công hoặc từ chối kèm lý do.
3. Lượt bù công xuất hiện trong lịch sử và báo cáo. Nhân viên xem kết quả từng đơn qua nút **Đơn giải trình** trên thanh tiêu đề của **Lịch sử chấm công**.

Giải trình áp dụng cho ca đã kết thúc. Nếu cần giải trình cả lượt vào và lượt ra của cùng ca, nhập cả hai giờ và đính kèm một ảnh trong cùng đơn. Ngày và giờ đề nghị theo giờ Việt Nam.

## Theo dõi đơn đã gửi trên Flutter

Trong **Đơn từ**, chọn **Đơn nghỉ phép** hoặc **Đơn giải trình** rồi dùng **Lọc đơn đã gửi** để tìm theo mã đơn, trạng thái và khoảng ngày áp dụng. Đơn đang **Chờ duyệt** có nút **Hủy đơn**. Hủy đơn giải trình giữ đơn trong lịch sử và cho phép gửi lại giải trình cho ca đó nếu ca vẫn đủ điều kiện. Nếu người duyệt đã xử lý trước, ứng dụng tải lại trạng thái mới.

Mỗi đơn giải trình đã gửi có nút **Tải PDF**. Tệp dùng mẫu A4, điền thông tin nhân viên, ca, giờ đề nghị, lý do và trạng thái. Mã QR chứa mã đơn để đối chiếu trong Web Admin. Chỉ chủ đơn có thể tải tệp.

## Xuất PDF đơn nghỉ phép

Trên Flutter, vào **Trang chủ → Đơn nghỉ phép → Đơn đã gửi**, chọn **Tải PDF** ở đơn cần lưu. Hệ điều hành mở bảng chia sẻ để lưu tệp hoặc gửi đi. Tệp hiển thị trạng thái hiện tại, thời gian nghỉ, lý do và kết quả xử lý nếu đã có. QR trong PDF chứa mã đơn để tra cứu nội bộ.

## Xuất báo cáo chấm công

Trong **Web Admin → Lịch sử ghi nhận**, chọn tuần, chế độ hiển thị và áp dụng bộ lọc rồi chọn **Xuất PDF** hoặc **Xuất Excel**. Tệp dùng cùng bộ lọc và phạm vi phòng ban như bảng, có giờ vào, giờ ra theo giờ Việt Nam và trạng thái nghỉ phép. PDF được tạo bằng QuestPDF, tệp Excel bằng ClosedXML.

Chọn **Báo cáo chấm công** nếu cần ma trận IN/OUT theo nhân viên và ngày. Báo cáo gồm toàn bộ ca đã phân trong kỳ. Có thể chọn **Phòng ban** và tìm theo mã hoặc họ tên trước khi xuất Excel hoặc PDF. Admin và HR chọn trong các phòng ban đang hoạt động. Quản lý chỉ xuất được dữ liệu phòng ban của mình. Vàng nhạt là nghỉ phép đã duyệt. Đỏ nhạt là ca đã kết thúc còn thiếu IN, OUT hoặc cả hai. Ô trống là ngày không có ca. Excel cố định cột thông tin nhân viên khi cuộn. PDF chia cột ngày thành từng nhóm tối đa bảy ngày để in vừa trang ngang.

Trong **Báo cáo chấm công**, chọn **Tháng → Tải Excel** để lấy thêm sheet **Tổng hợp công tháng** hoặc chọn **Tháng → Tải PDF tổng hợp** để in theo mẫu. Mẫu có kỳ báo cáo, bộ phận, ngày xuất, trạng thái **Tạm tính**, dòng tổng cộng và ba ô ký. Chọn **Tải PDF IN/OUT** để tải chi tiết từng ngày. Mỗi nhân viên có một dòng nếu được phân ca trong tháng. Công chuẩn là số ngày có ca, kể cả ca sắp tới và ngày nghỉ phép. Công thực tế tính một ngày khi có ít nhất một ca đủ IN/OUT đúng thứ tự và không thuộc ngày nghỉ phép. Ngày nghỉ phép đã duyệt chỉ tính trên ngày có phân ca trong tháng. Phút đi trễ cộng theo lượt vào của từng ca không nghỉ phép, kể cả ca còn thiếu OUT. Báo cáo tính theo dữ liệu hiện tại, gồm lượt đã bù công, và áp dụng bộ lọc tên hoặc mã nhân viên cùng phạm vi phòng ban của tài khoản.

## Thông báo Firebase Cloud Messaging

Khi đơn nghỉ phép được duyệt hoặc từ chối, backend lưu thông báo cùng giao dịch. Tiến trình gửi dùng Firebase Installation ID của thiết bị đã đăng ký trong phiên đăng nhập còn hiệu lực. Thông báo trên màn hình khóa hướng nhân viên vào ứng dụng để xem kết quả.

1. Chạy `database/05_push_notifications.sql`. Tạo dự án Firebase và đăng ký app Android hoặc iOS với đúng application ID hoặc bundle ID.
2. Cho backend dùng Application Default Credentials với quyền gửi FCM. Khi phát triển có thể đặt `GOOGLE_APPLICATION_CREDENTIALS` trỏ đến tệp service account nằm ngoài Git. Đặt `Firebase__ProjectId` bằng ID dự án để chạy tiến trình gửi.
3. Với Android, đặt `google-services.json` vào `mobile/android/app`. Từ thư mục `mobile`, chạy `flutter run --dart-define=ENABLE_FCM=true --dart-define=API_BASE_URL=http://10.0.2.2:5175` trên máy ảo Android có Google Play Services. Đăng nhập bằng tài khoản nhân viên và cấp quyền thông báo.
4. Với iOS, thêm `GoogleService-Info.plist` vào target Runner trong Xcode. Cấu hình khóa APNs trong Firebase, bật Push Notifications và Background Modes → Remote notifications trong Xcode. Chạy với `--dart-define=ENABLE_FCM=true` trên thiết bị iOS và dùng địa chỉ backend mà thiết bị truy cập được.

Ứng dụng vẫn chạy được với cấu hình khởi động mặc định. Khi có Firebase, thông báo được kiểm tra bằng cách gửi đơn từ tài khoản nhân viên rồi duyệt hoặc từ chối trên Web Admin.

Tài liệu [cấu hình Firebase cho Android](https://firebase.google.com/docs/android/setup), [đăng ký Firebase Cloud Messaging](https://firebase.google.com/docs/cloud-messaging/flutter/get-started) và [cấu hình Firebase Admin SDK](https://firebase.google.com/docs/admin/setup).

### Nhắc chấm công vào và ra (UC6)

Chạy `database/12_shift_reminders.sql` rồi `database/13_checkout_reminders.sql` theo thứ tự trước khi khởi động backend. Các bản cập nhật dùng bảng `notifications` hiện có, giữ nguyên 16 bảng và không thêm khóa ngoại.

Backend tạo lời nhắc khoảng **15 phút trước giờ vào ca hoặc tan ca** theo giờ Việt Nam. Lời nhắc chấm công ra dành cho nhân viên đã chấm công vào và chưa chấm công ra ở ca đó. Hai loại lời nhắc có tên ca, mốc giờ tương ứng và xuất hiện ở **Trang chủ → Thông báo**. Backend đối chiếu lịch phân ca hiện tại trước khi gửi, bỏ qua ca đã hủy và ngày nghỉ phép đã duyệt. Khi mốc giờ thay đổi, lời nhắc cũ của mốc chưa đến được gỡ khỏi danh sách. Thông báo đã đến thiết bị có thể vẫn còn trong khay hệ thống.

Bật `--dart-define=ENABLE_FCM=true` và làm theo cấu hình Firebase ở trên để nhận thông báo khi app chạy nền. Nếu chỉ cần xem thông báo trong app và cập nhật chuông khi app đang mở, có thể chạy với `--dart-define=ENABLE_NOTICE_POLL=true`.

## Kiểm thử tự động

Thư mục `backend.Tests` dùng xUnit cho các quy tắc không cần SQL Server: khoảng cách GPS, mã QR động, phân loại đi trễ/về sớm, khóa đăng nhập sai và kiểm tra dữ liệu đầu vào của chấm công, đơn nghỉ phép.

```cmd
dotnet test backend.Tests
```
