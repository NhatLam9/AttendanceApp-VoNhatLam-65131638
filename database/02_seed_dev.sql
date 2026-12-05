/* =====================================================================
   02_seed_dev.sql - Dữ liệu mẫu cho môi trường phát triển (KHÔNG dùng khi triển khai thật)
   - password_hash chỉ là chuỗi giữ chỗ; mật khẩu thật do backend băm và đặt khi dựng chức năng đăng nhập.
   - Tọa độ điểm chấm công chỉ là ví dụ; đổi theo vị trí thực tế khi thử.
   - created_user/updated_user để mặc định 0 (người dùng hệ thống).
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
USE [AttendanceManagementDB_65131638];
GO

-- Vai trò
INSERT dbo.roles (role_code, role_name) VALUES
    (N'ADMIN',    N'Quản trị hệ thống'),
    (N'HR',       N'Nhân sự'),
    (N'MANAGER',  N'Quản lý phòng ban'),
    (N'EMPLOYEE', N'Nhân viên');

-- Phòng ban, chức vụ
INSERT dbo.departments (department_code, department_name) VALUES
    (N'HR',   N'Phòng Nhân sự'),
    (N'IT',   N'Phòng Công nghệ thông tin'),
    (N'SALE', N'Phòng Kinh doanh');

INSERT dbo.positions (position_code, position_name) VALUES
    (N'DIRECTOR', N'Giám đốc'),
    (N'MANAGER',  N'Trưởng phòng'),
    (N'STAFF',    N'Nhân viên');

-- Nhân viên mẫu (mật khẩu: giữ chỗ)
INSERT dbo.employees (employee_code, username, password_hash, full_name, email, department_id, position_id, role_id)
SELECT v.code, v.username, N'DEV_PLACEHOLDER_SET_BY_BACKEND', v.full_name, v.email,
       (SELECT id FROM dbo.departments WHERE department_code = v.dep  AND deleted = 0),
       (SELECT id FROM dbo.positions   WHERE position_code   = v.pos  AND deleted = 0),
       (SELECT id FROM dbo.roles       WHERE role_code       = v.role AND deleted = 0)
FROM (VALUES
    (N'AD001', N'admin', N'Quản Trị Hệ Thống', N'admin@example.com', N'IT',   N'DIRECTOR', N'ADMIN'),
    (N'HR001', N'hr01',  N'Nguyễn Thị Nhân Sự', N'hr01@example.com', N'HR',   N'MANAGER',  N'HR'),
    (N'QL001', N'ql01',  N'Trần Văn Quản Lý',  N'ql01@example.com',  N'IT',   N'MANAGER',  N'MANAGER'),
    (N'NV001', N'nv01',  N'Lê Văn Một',        N'nv01@example.com',  N'IT',   N'STAFF',    N'EMPLOYEE'),
    (N'NV002', N'nv02',  N'Phạm Thị Hai',      N'nv02@example.com',  N'IT',   N'STAFF',    N'EMPLOYEE')
) AS v(code, username, full_name, email, dep, pos, role);

-- Trưởng phòng IT
UPDATE dbo.departments
SET manager_employee_id = (SELECT id FROM dbo.employees WHERE employee_code = N'QL001' AND deleted = 0)
WHERE department_code = N'IT' AND deleted = 0;

-- Điểm chấm công (qr_secret sinh ngẫu nhiên)
INSERT dbo.work_locations (location_name, address, latitude, longitude, radius_m, wifi_ssid, wifi_bssid, qr_secret)
VALUES (N'Văn phòng chính', N'Địa chỉ ví dụ', 10.776889, 106.700806, 100, NULL, NULL,
        CONVERT(NVARCHAR(100), CRYPT_GEN_RANDOM(32), 2));

-- Ca làm việc
INSERT dbo.shifts (shift_code, shift_name, start_time, end_time, late_grace_min, early_leave_grace_min) VALUES
    (N'HC',   N'Ca hành chính', '08:00', '17:00', 10, 0),
    (N'SANG', N'Ca sáng',       '07:00', '12:00', 10, 0);

-- Loại đơn
INSERT dbo.request_types (type_code, type_name, deduct_leave) VALUES
    (N'LEAVE',   N'Xin nghỉ phép',          1),
    (N'EXPLAIN', N'Giải trình chấm công',   0);

-- Quỹ phép năm hiện tại cho mọi nhân viên
INSERT dbo.leave_balances (employee_id, balance_year, total_days, used_days)
SELECT e.id, YEAR(GETDATE()), 12, 0 FROM dbo.employees e WHERE e.deleted = 0;

-- Phân ca 14 ngày tới (thứ 2 - thứ 6) cho nhân viên NV001, NV002
-- 1900-01-01 là thứ Hai nên (số ngày % 7) < 5 tương ứng thứ 2..thứ 6, không phụ thuộc DATEFIRST
;WITH n AS (
    SELECT TOP (14) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS d FROM sys.all_objects
), days AS (
    SELECT CAST(DATEADD(DAY, d, CAST(GETDATE() AS DATE)) AS DATE) AS work_date FROM n
)
INSERT dbo.shift_assignments (employee_id, shift_id, work_location_id, work_date)
SELECT e.id,
       (SELECT id FROM dbo.shifts WHERE shift_code = N'HC' AND deleted = 0),
       (SELECT TOP 1 id FROM dbo.work_locations WHERE deleted = 0 ORDER BY id),
       dy.work_date
FROM dbo.employees e
CROSS JOIN days dy
WHERE e.employee_code IN (N'NV001', N'NV002') AND e.deleted = 0
  AND DATEDIFF(DAY, '19000101', dy.work_date) % 7 < 5;

-- Một đơn nghỉ phép mẫu đang chờ nộp bản cứng
INSERT dbo.requests (request_code, employee_id, request_type_id, from_date, to_date, leave_days, reason, status, created_user, updated_user)
SELECT N'REQ-0001', e.id,
       (SELECT id FROM dbo.request_types WHERE type_code = N'LEAVE' AND deleted = 0),
       DATEADD(DAY, 3, CAST(GETDATE() AS DATE)), DATEADD(DAY, 3, CAST(GETDATE() AS DATE)),
       1, N'Việc gia đình', 'Pending', e.id, e.id
FROM dbo.employees e WHERE e.employee_code = N'NV001' AND e.deleted = 0;
GO

PRINT N'Đã nạp dữ liệu mẫu.';
SELECT N'roles' AS bang, COUNT(*) AS so_dong FROM dbo.roles
UNION ALL SELECT N'departments', COUNT(*) FROM dbo.departments
UNION ALL SELECT N'positions', COUNT(*) FROM dbo.positions
UNION ALL SELECT N'employees', COUNT(*) FROM dbo.employees
UNION ALL SELECT N'work_locations', COUNT(*) FROM dbo.work_locations
UNION ALL SELECT N'shifts', COUNT(*) FROM dbo.shifts
UNION ALL SELECT N'request_types', COUNT(*) FROM dbo.request_types
UNION ALL SELECT N'leave_balances', COUNT(*) FROM dbo.leave_balances
UNION ALL SELECT N'shift_assignments', COUNT(*) FROM dbo.shift_assignments
UNION ALL SELECT N'requests', COUNT(*) FROM dbo.requests;
GO
