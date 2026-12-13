/* =====================================================================
   01_schema.sql
   Quy định (DB.docx):
     1) KHÔNG tạo FOREIGN KEY giữa các bảng. Cột tham chiếu (*_id) chỉ có INDEX;
        toàn vẹn dữ liệu do tầng service đảm bảo.
     2) MỌI bảng có đủ 5 trường: deleted, created_date, created_user,
        updated_date, updated_user (xóa mềm + log thao tác).
   Quy ước:
     - id BIGINT IDENTITY là khóa chính. created_user/updated_user = id nhân viên
       (lấy từ token); 0 = người dùng hệ thống.
     - Thời gian lưu UTC (SYSUTCDATETIME). Giờ làm việc (TIME) và ngày (DATE) là giờ/ngày địa phương.
     - Ràng buộc duy nhất dùng filtered index WHERE deleted = 0 để mã đã xóa mềm dùng lại được.
   ===================================================================== */
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET NOCOUNT ON;
USE [AttendanceManagementDB_65131638];
GO

/* ---------- 1. roles: vai trò ---------- */
CREATE TABLE dbo.roles (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_roles PRIMARY KEY,
    role_code     NVARCHAR(30)  NOT NULL,
    role_name     NVARCHAR(100) NOT NULL,
    deleted       BIT           NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT        NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT        NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX UX_roles_role_code ON dbo.roles(role_code) WHERE deleted = 0;
GO

/* ---------- 2. departments: phòng ban ---------- */
CREATE TABLE dbo.departments (
    id                  BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_departments PRIMARY KEY,
    department_code     NVARCHAR(30)  NOT NULL,
    department_name     NVARCHAR(150) NOT NULL,
    manager_employee_id BIGINT        NULL,          -- tham chiếu logic -> employees.id
    deleted             BIT           NOT NULL DEFAULT 0,
    created_date        DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user        BIGINT        NOT NULL DEFAULT 0,
    updated_date        DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user        BIGINT        NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX UX_departments_code ON dbo.departments(department_code) WHERE deleted = 0;
CREATE INDEX IX_departments_manager ON dbo.departments(manager_employee_id);
GO

/* ---------- 3. positions: chức vụ ---------- */
CREATE TABLE dbo.positions (
    id             BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_positions PRIMARY KEY,
    position_code  NVARCHAR(30)  NOT NULL,
    position_name  NVARCHAR(150) NOT NULL,
    deleted        BIT           NOT NULL DEFAULT 0,
    created_date   DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user   BIGINT        NOT NULL DEFAULT 0,
    updated_date   DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user   BIGINT        NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX UX_positions_code ON dbo.positions(position_code) WHERE deleted = 0;
GO

/* ---------- 4. employees: hồ sơ nhân viên kiêm tài khoản ---------- */
CREATE TABLE dbo.employees (
    id              BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_employees PRIMARY KEY,
    employee_code   NVARCHAR(30)  NOT NULL,
    username        NVARCHAR(50)  NOT NULL,
    password_hash   NVARCHAR(255) NOT NULL,          -- bản băm do backend tạo, KHÔNG lưu mật khẩu thô
    full_name       NVARCHAR(150) NOT NULL,
    email           NVARCHAR(150) NULL,
    phone           NVARCHAR(20)  NULL,
    department_id   BIGINT        NULL,              -- tham chiếu logic -> departments.id
    position_id     BIGINT        NULL,              -- tham chiếu logic -> positions.id
    role_id         BIGINT        NOT NULL,          -- tham chiếu logic -> roles.id
    is_locked       BIT           NOT NULL DEFAULT 0,
    last_login_date DATETIME2(3)  NULL,
    deleted         BIT           NOT NULL DEFAULT 0,
    created_date    DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user    BIGINT        NOT NULL DEFAULT 0,
    updated_date    DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user    BIGINT        NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX UX_employees_code     ON dbo.employees(employee_code) WHERE deleted = 0;
CREATE UNIQUE INDEX UX_employees_username ON dbo.employees(username)      WHERE deleted = 0;
CREATE INDEX IX_employees_department ON dbo.employees(department_id);
CREATE INDEX IX_employees_position   ON dbo.employees(position_id);
CREATE INDEX IX_employees_role       ON dbo.employees(role_id);
GO

/* ---------- 5. work_locations: điểm chấm công ---------- */
CREATE TABLE dbo.work_locations (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_work_locations PRIMARY KEY,
    location_name NVARCHAR(150) NOT NULL,
    address       NVARCHAR(300) NULL,
    latitude      DECIMAL(9,6)  NOT NULL,
    longitude     DECIMAL(9,6)  NOT NULL,
    radius_m      INT           NOT NULL,            -- bán kính hợp lệ (mét)
    wifi_ssid     NVARCHAR(100) NULL,                -- tùy chọn
    wifi_bssid    NVARCHAR(50)  NULL,                -- tùy chọn
    qr_secret     NVARCHAR(100) NOT NULL,            -- khóa ký HMAC cho QR động (30 giây)
    deleted       BIT           NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT        NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT        NOT NULL DEFAULT 0,
    CONSTRAINT CK_work_locations_lat    CHECK (latitude  BETWEEN -90  AND 90),
    CONSTRAINT CK_work_locations_lng    CHECK (longitude BETWEEN -180 AND 180),
    CONSTRAINT CK_work_locations_radius CHECK (radius_m > 0)
);
CREATE UNIQUE INDEX UX_work_locations_name ON dbo.work_locations(location_name) WHERE deleted = 0;
GO

/* ---------- 6. shifts: ca làm việc (trong cùng một ngày) ---------- */
CREATE TABLE dbo.shifts (
    id                   BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_shifts PRIMARY KEY,
    shift_code           NVARCHAR(30)  NOT NULL,
    shift_name           NVARCHAR(100) NOT NULL,
    start_time           TIME(0)       NOT NULL,
    end_time             TIME(0)       NOT NULL,
    late_grace_min       INT           NOT NULL DEFAULT 0,   -- số phút được phép đi muộn
    early_leave_grace_min INT          NOT NULL DEFAULT 0,   -- số phút được phép về sớm
    deleted              BIT           NOT NULL DEFAULT 0,
    created_date         DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user         BIGINT        NOT NULL DEFAULT 0,
    updated_date         DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user         BIGINT        NOT NULL DEFAULT 0,
    CONSTRAINT CK_shifts_time  CHECK (end_time > start_time),
    CONSTRAINT CK_shifts_grace CHECK (late_grace_min >= 0 AND early_leave_grace_min >= 0)
);
CREATE UNIQUE INDEX UX_shifts_code ON dbo.shifts(shift_code) WHERE deleted = 0;
GO

/* ---------- 7. shift_assignments: phân ca ---------- */
CREATE TABLE dbo.shift_assignments (
    id               BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_shift_assignments PRIMARY KEY,
    employee_id      BIGINT       NOT NULL,          -- -> employees.id
    shift_id         BIGINT       NOT NULL,          -- -> shifts.id
    work_location_id BIGINT       NOT NULL,          -- -> work_locations.id
    work_date        DATE         NOT NULL,
    deleted          BIT          NOT NULL DEFAULT 0,
    created_date     DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user     BIGINT       NOT NULL DEFAULT 0,
    updated_date     DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user     BIGINT       NOT NULL DEFAULT 0
);
-- Một nhân viên không được gán trùng cùng ca trong cùng ngày (trùng giờ giữa các ca khác nhau do service kiểm tra)
CREATE UNIQUE INDEX UX_shift_assignments_emp_shift_date
    ON dbo.shift_assignments(employee_id, shift_id, work_date) WHERE deleted = 0;
CREATE INDEX IX_shift_assignments_date_emp ON dbo.shift_assignments(work_date, employee_id);
CREATE INDEX IX_shift_assignments_shift    ON dbo.shift_assignments(shift_id);
CREATE INDEX IX_shift_assignments_location ON dbo.shift_assignments(work_location_id);
GO

/* ---------- 8. attendance_logs: chấm công vào/ra ---------- */
CREATE TABLE dbo.attendance_logs (
    id                  BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_attendance_logs PRIMARY KEY,
    employee_id         BIGINT        NOT NULL,        -- -> employees.id (lấy từ token)
    shift_assignment_id BIGINT        NULL,            -- -> shift_assignments.id
    check_type          VARCHAR(3)    NOT NULL,        -- IN / OUT
    check_time          DATETIME2(3)  NOT NULL,        -- giờ SERVER, UTC
    latitude            DECIMAL(9,6)  NULL,
    longitude           DECIMAL(9,6)  NULL,
    wifi_bssid          NVARCHAR(50)  NULL,
    method              VARCHAR(10)   NOT NULL,        -- GPS / QR / GPS_QR / WIFI
    status              VARCHAR(12)   NOT NULL,        -- OnTime / Late / EarlyLeave
    late_minutes        INT           NOT NULL DEFAULT 0,
    is_mock_location    BIT           NOT NULL DEFAULT 0,
    photo_path          NVARCHAR(300) NULL,            -- ảnh xác thực (tùy chọn)
    deleted             BIT           NOT NULL DEFAULT 0,
    created_date        DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user        BIGINT        NOT NULL DEFAULT 0,
    updated_date        DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user        BIGINT        NOT NULL DEFAULT 0,
    CONSTRAINT CK_attendance_logs_type   CHECK (check_type IN ('IN','OUT')),
    CONSTRAINT CK_attendance_logs_method CHECK (method IN ('GPS','QR','GPS_QR','WIFI')),
    CONSTRAINT CK_attendance_logs_status CHECK (status IN ('OnTime','Late','EarlyLeave')),
    CONSTRAINT CK_attendance_logs_late   CHECK (late_minutes >= 0),
    CONSTRAINT CK_attendance_logs_lat    CHECK (latitude  IS NULL OR latitude  BETWEEN -90  AND 90),
    CONSTRAINT CK_attendance_logs_lng    CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180)
);
CREATE INDEX IX_attendance_logs_emp_time ON dbo.attendance_logs(employee_id, check_time);
CREATE INDEX IX_attendance_logs_assign   ON dbo.attendance_logs(shift_assignment_id);
GO

/* ---------- 9. request_types: loại đơn ---------- */
CREATE TABLE dbo.request_types (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_request_types PRIMARY KEY,
    type_code     NVARCHAR(30)  NOT NULL,
    type_name     NVARCHAR(150) NOT NULL,
    deduct_leave  BIT           NOT NULL DEFAULT 0,    -- 1 = trừ vào quỹ phép khi duyệt
    deleted       BIT           NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT        NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT        NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX UX_request_types_code ON dbo.request_types(type_code) WHERE deleted = 0;
GO

/* ---------- 10. requests: đơn từ ---------- */
CREATE TABLE dbo.requests (
    id                   BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_requests PRIMARY KEY,
    request_code         NVARCHAR(30)  NOT NULL,
    employee_id          BIGINT        NOT NULL,       -- người tạo đơn (từ token) -> employees.id
    request_type_id      BIGINT        NOT NULL,       -- -> request_types.id
    from_date            DATE          NOT NULL,
    to_date              DATE          NOT NULL,
    shift_assignment_id  BIGINT        NULL,           -- ca được giải trình (nếu có)
    leave_days           DECIMAL(5,1)  NOT NULL DEFAULT 0,
    reason               NVARCHAR(500) NOT NULL,
    status               VARCHAR(10)   NOT NULL DEFAULT 'Pending',
    approver_employee_id BIGINT        NULL,           -- người duyệt/từ chối (từ token)
    approved_date        DATETIME2(3)  NULL,
    reject_reason        NVARCHAR(500) NULL,
    deleted              BIT           NOT NULL DEFAULT 0,
    created_date         DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user         BIGINT        NOT NULL DEFAULT 0,
    updated_date         DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user         BIGINT        NOT NULL DEFAULT 0,
    CONSTRAINT CK_requests_status CHECK (status IN ('Pending','Approved','Rejected','Cancelled')),
    CONSTRAINT CK_requests_dates  CHECK (to_date >= from_date),
    CONSTRAINT CK_requests_days   CHECK (leave_days >= 0)
);
CREATE UNIQUE INDEX UX_requests_code ON dbo.requests(request_code) WHERE deleted = 0;
CREATE INDEX IX_requests_emp_status ON dbo.requests(employee_id, status);
CREATE INDEX IX_requests_status     ON dbo.requests(status, from_date);
CREATE INDEX IX_requests_type       ON dbo.requests(request_type_id);
CREATE INDEX IX_requests_approver   ON dbo.requests(approver_employee_id);
CREATE INDEX IX_requests_active_employee_type_dates
    ON dbo.requests(employee_id, request_type_id, from_date)
    INCLUDE (to_date, status)
    WHERE deleted = 0;
GO

/* ---------- 11. leave_balances: quỹ phép theo năm ---------- */
CREATE TABLE dbo.leave_balances (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_leave_balances PRIMARY KEY,
    employee_id   BIGINT        NOT NULL,              -- -> employees.id
    balance_year  INT           NOT NULL,
    total_days    DECIMAL(5,1)  NOT NULL DEFAULT 0,
    used_days     DECIMAL(5,1)  NOT NULL DEFAULT 0,
    deleted       BIT           NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT        NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT        NOT NULL DEFAULT 0,
    CONSTRAINT CK_leave_balances_days CHECK (total_days >= 0 AND used_days >= 0),
    CONSTRAINT CK_leave_balances_active_capacity CHECK (deleted = 1 OR used_days <= total_days)
);
CREATE UNIQUE INDEX UX_leave_balances_emp_year ON dbo.leave_balances(employee_id, balance_year) WHERE deleted = 0;
GO

/* ---------- 12. monthly_timesheets: bảng công tổng hợp tháng ---------- */
CREATE TABLE dbo.monthly_timesheets (
    id             BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_monthly_timesheets PRIMARY KEY,
    employee_id    BIGINT        NOT NULL,             -- -> employees.id
    period_year    INT           NOT NULL,
    period_month   INT           NOT NULL,
    standard_days  DECIMAL(5,1)  NOT NULL DEFAULT 0,
    actual_days    DECIMAL(5,1)  NOT NULL DEFAULT 0,
    leave_days     DECIMAL(5,1)  NOT NULL DEFAULT 0,
    late_minutes   INT           NOT NULL DEFAULT 0,
    deleted        BIT           NOT NULL DEFAULT 0,
    created_date   DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user   BIGINT        NOT NULL DEFAULT 0,
    updated_date   DATETIME2(3)  NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user   BIGINT        NOT NULL DEFAULT 0,
    CONSTRAINT CK_monthly_timesheets_month CHECK (period_month BETWEEN 1 AND 12),
    CONSTRAINT CK_monthly_timesheets_vals  CHECK (standard_days >= 0 AND actual_days >= 0 AND leave_days >= 0 AND late_minutes >= 0)
);
CREATE UNIQUE INDEX UX_monthly_timesheets_emp_period
    ON dbo.monthly_timesheets(employee_id, period_year, period_month) WHERE deleted = 0;
GO

/* ---------- 13. notifications: thông báo ---------- */
CREATE TABLE dbo.notifications (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_notifications PRIMARY KEY,
    employee_id   BIGINT         NOT NULL,             -- người nhận -> employees.id
    title         NVARCHAR(200)  NOT NULL,
    content       NVARCHAR(1000) NOT NULL,
    is_read       BIT            NOT NULL DEFAULT 0,
    ref_type      VARCHAR(30)    NULL,                 -- vd: request, attendance
    ref_id        BIGINT         NULL,
    deleted       BIT            NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT         NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT         NOT NULL DEFAULT 0
);
CREATE INDEX IX_notifications_emp_read ON dbo.notifications(employee_id, is_read, created_date);
GO

/* ---------- 14. device_tokens: mã thiết bị nhận FCM ---------- */
CREATE TABLE dbo.device_tokens (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_device_tokens PRIMARY KEY,
    employee_id   BIGINT         NOT NULL,             -- -> employees.id
    fcm_token     NVARCHAR(500)  NOT NULL,
    platform      VARCHAR(10)    NOT NULL,             -- Android / iOS
    deleted       BIT            NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT         NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT         NOT NULL DEFAULT 0,
    CONSTRAINT CK_device_tokens_platform CHECK (platform IN ('Android','iOS'))
);
CREATE INDEX IX_device_tokens_emp ON dbo.device_tokens(employee_id);
GO

/* ---------- 15. refresh_tokens: phiên đăng nhập ---------- */
CREATE TABLE dbo.refresh_tokens (
    id            BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_refresh_tokens PRIMARY KEY,
    employee_id   BIGINT         NOT NULL,             -- -> employees.id
    token_hash    NVARCHAR(200)  NOT NULL,             -- chỉ lưu bản băm
    expires_date  DATETIME2(3)   NOT NULL,
    revoked_date  DATETIME2(3)   NULL,
    deleted       BIT            NOT NULL DEFAULT 0,
    created_date  DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user  BIGINT         NOT NULL DEFAULT 0,
    updated_date  DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user  BIGINT         NOT NULL DEFAULT 0
);
CREATE INDEX IX_refresh_tokens_hash ON dbo.refresh_tokens(token_hash);
CREATE INDEX IX_refresh_tokens_emp  ON dbo.refresh_tokens(employee_id);
GO

/* ---------- 16. audit_logs: nhật ký thao tác chi tiết ---------- */
CREATE TABLE dbo.audit_logs (
    id                 BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_audit_logs PRIMARY KEY,
    actor_employee_id  BIGINT         NOT NULL,        -- người thực hiện (từ token); 0 = hệ thống
    action             VARCHAR(30)    NOT NULL,        -- vd: CREATE, UPDATE, DELETE, LOGIN, APPROVE, REJECT
    table_name         VARCHAR(100)   NOT NULL,
    record_id          BIGINT         NULL,
    old_value          NVARCHAR(MAX)  NULL,
    new_value          NVARCHAR(MAX)  NULL,
    action_time        DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    ip_address         VARCHAR(45)    NULL,
    deleted            BIT            NOT NULL DEFAULT 0,
    created_date       DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    created_user       BIGINT         NOT NULL DEFAULT 0,
    updated_date       DATETIME2(3)   NOT NULL DEFAULT SYSUTCDATETIME(),
    updated_user       BIGINT         NOT NULL DEFAULT 0
);
CREATE INDEX IX_audit_logs_actor_time ON dbo.audit_logs(actor_employee_id, action_time);
CREATE INDEX IX_audit_logs_table_rec  ON dbo.audit_logs(table_name, record_id);
GO

PRINT N'Đã tạo 16 bảng (không khóa ngoại, đủ 5 trường log).';
GO
