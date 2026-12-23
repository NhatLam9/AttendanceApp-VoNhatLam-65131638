# Sao lưu và khôi phục SQL Server Express

Áp dụng cho `AttendanceManagementDB_65131638` trên instance `localhost\SQLEXPRESS`. Các ví dụ chạy trên máy Windows đang cài SQL Server Express. Đổi tên instance và đường dẫn cho phù hợp.

## Sao lưu thủ công

1. Cài `sqlcmd` và kiểm tra bằng `sqlcmd -?`.
2. Tạo thư mục riêng ngoài repo, ví dụ `D:\SQLBackups\AttendanceApp`. SQL Server ghi tệp theo đường dẫn nhìn từ máy chạy dịch vụ. Cấp quyền ghi thư mục cho tài khoản dịch vụ SQL Server (thường là `NT SERVICE\MSSQL$SQLEXPRESS` khi cài mặc định). Tài khoản Windows chạy script cần quyền `BACKUP DATABASE`, chẳng hạn là thành viên `db_backupoperator` trong CSDL.
3. Chạy từ thư mục gốc của repo.

```powershell
.\database\backup-sql-express.ps1 -BackupDirectory 'D:\SQLBackups\AttendanceApp'
```

Script tạo một tệp `.bak` mới mỗi lần chạy. Tên tệp chứa thời gian UTC và mã duy nhất. Bản sao lưu đầy đủ dùng `COPY_ONLY` và `CHECKSUM`. Nếu SQL Server báo lỗi, script trả mã thoát khác 0.

Thêm `-Verify` để chạy `RESTORE VERIFYONLY WITH CHECKSUM` ngay sau khi sao lưu. Tùy chọn này cần tài khoản SQL có quyền tạo CSDL. Lệnh xác minh kiểm tra khả năng đọc bộ sao lưu và checksum. Bước khôi phục bên dưới dùng để xác nhận dữ liệu thực sự mở được.

Nếu instance phát triển cục bộ dùng chứng chỉ tự ký và `sqlcmd` báo không tin cậy chứng chỉ, có thể truyền `-TrustServerCertificate` khi kết nối đến instance cục bộ đã biết.

## Sao lưu định kỳ bằng Windows Task Scheduler

SQL Server Express dùng Task Scheduler để chạy script theo lịch. Tạo tác vụ hằng ngày, ví dụ lúc **02:00 theo giờ máy chủ**.

| Cài đặt | Giá trị mẫu |
| --- | --- |
| Program/script | `powershell.exe` |
| Add arguments | `-NoProfile -NonInteractive -File "D:\Projects\AttendanceApp-VoNhatLam-65131638\database\backup-sql-express.ps1" -BackupDirectory "D:\SQLBackups\AttendanceApp"` |
| Run as | Tài khoản Windows đã được cấp quyền sao lưu trong SQL Server và chạy được `sqlcmd` |

Chạy thử tác vụ một lần bằng **Run**. Kiểm tra **Last Run Result** là `0x0` và tệp mới có trong thư mục đích. Nếu không tìm thấy `sqlcmd`, thêm thư mục chứa `sqlcmd.exe` vào `PATH` của tài khoản chạy tác vụ. Lưu thêm một bản sao trên ổ đĩa hoặc hệ thống lưu trữ khác có phân quyền, vì tệp chứa dữ liệu nhân sự. Xóa các bản cũ theo thời hạn lưu giữ của đơn vị sau khi xác nhận đã có bản mới dùng được.

## Khôi phục sang CSDL riêng

Mở SSMS, kết nối instance đích và chạy truy vấn trên `master` bằng tài khoản có quyền tạo CSDL. Instance đích cần cùng phiên bản SQL Server hoặc mới hơn instance đã tạo bản sao lưu. Tài khoản dịch vụ SQL Server cần quyền đọc tệp `.bak` và quyền ghi thư mục dữ liệu đích.

1. Đổi đường dẫn trong khối lệnh bên dưới sang tệp đã sao lưu rồi chạy trong SSMS. Xác nhận cột `DatabaseName` trong kết quả `HEADERONLY` là `AttendanceManagementDB_65131638`. Ghi lại `LogicalName` của các dòng dữ liệu (type `D`) và nhật ký (type `L`) từ `FILELISTONLY`.

   ```sql
   USE master;
   DECLARE @backup nvarchar(4000) = N'D:\SQLBackups\AttendanceApp\ten-ban-sao-luu.bak';
   RESTORE HEADERONLY FROM DISK = @backup;
   RESTORE VERIFYONLY FROM DISK = @backup WITH FILE = 1, CHECKSUM;
   RESTORE FILELISTONLY FROM DISK = @backup WITH FILE = 1;
   ```

2. Thay đường dẫn `.bak`, hai tên logic và hai đường dẫn tệp đích trong mẫu. Dùng thư mục đã tồn tại trên máy SQL Server và tên tệp mới chưa được sử dụng. Nếu kết quả bước 1 có thêm tệp dữ liệu hoặc nhật ký, thêm một dòng `MOVE` cho mỗi tệp.

   ```sql
   USE master;
   DECLARE @backup nvarchar(4000) = N'D:\SQLBackups\AttendanceApp\ten-ban-sao-luu.bak';

   IF DB_ID(N'AttendanceManagementDB_65131638_Restore') IS NOT NULL
       THROW 51020, N'CSDL dich da ton tai. Hay chon ten moi.', 1;

   RESTORE DATABASE [AttendanceManagementDB_65131638_Restore]
   FROM DISK = @backup
   WITH FILE = 1, CHECKSUM, RECOVERY, STATS = 10,
       MOVE N'<LogicalName cua dong D>' TO N'D:\SQLData\AttendanceManagementDB_65131638_Restore.mdf',
       MOVE N'<LogicalName cua dong L>' TO N'D:\SQLData\AttendanceManagementDB_65131638_Restore_log.ldf';
   ```

3. Chạy `DBCC CHECKDB` trên CSDL vừa tạo. Kiểm tra số bảng, khóa ngoại và dữ liệu mẫu trước khi dùng bản khôi phục.

   ```sql
   DBCC CHECKDB(N'AttendanceManagementDB_65131638_Restore') WITH NO_INFOMSGS;
   USE [AttendanceManagementDB_65131638_Restore];
   SELECT COUNT(*) AS UserTables FROM sys.tables WHERE is_ms_shipped = 0; -- 16
   SELECT COUNT(*) AS ForeignKeys FROM sys.foreign_keys; -- 0
   SELECT COUNT(*) AS EmployeeRows FROM dbo.employees;
   SELECT COUNT(*) AS AttendanceRows FROM dbo.attendance_logs;
   ```

Để mở bản khôi phục bằng ứng dụng, trỏ `ConnectionStrings:AttendanceDb` của backend vào CSDL đã khôi phục và dùng phiên bản backend tương ứng với schema trong bản sao lưu. Với bản dùng để kiểm tra, chạy môi trường riêng và tắt SMTP, FCM để tránh gửi thông báo từ dữ liệu được sao chép. Các script nâng cấp trong repo kiểm tra tên CSDL gốc. Khi phục hồi trên instance mới chưa có CSDL gốc, có thể dùng tên `AttendanceManagementDB_65131638` cho đích bằng cách đổi cùng lúc tên trong lệnh `DB_ID` và `RESTORE DATABASE`.

[Lập lịch sao lưu SQL Server Express](https://learn.microsoft.com/en-us/troubleshoot/sql/database-engine/backup-restore/schedule-automate-backup-database) · [Tùy chọn RESTORE trên SQL Server](https://learn.microsoft.com/en-us/sql/t-sql/statements/restore-statements-arguments-transact-sql)
