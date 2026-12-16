-- Chạy sau 09_combined_explanations.sql. Giữ dữ liệu chấm công và thông báo cũ.
SET XACT_ABORT ON;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51011, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;
BEGIN TRANSACTION;
IF COL_LENGTH(N'dbo.notifications', N'review_read_date') IS NULL
    ALTER TABLE dbo.notifications ADD review_read_date DATETIME2(3) NULL;
IF OBJECT_ID(N'dbo.attendance_explanation_adjustments', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.attendance_explanation_adjustments (
        id BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        attendance_log_id BIGINT NOT NULL,
        request_id BIGINT NOT NULL,
        check_type VARCHAR(3) NOT NULL,
        old_check_time DATETIME2(3) NOT NULL,
        old_status NVARCHAR(32) NOT NULL,
        old_late_minutes INT NULL,
        old_method NVARCHAR(32) NOT NULL,
        new_check_time DATETIME2(3) NOT NULL,
        new_status NVARCHAR(32) NOT NULL,
        new_late_minutes INT NULL,
        actor_id BIGINT NOT NULL,
        created_date DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME()
    );
    CREATE UNIQUE INDEX UX_explanation_adjustment_request_punch
        ON dbo.attendance_explanation_adjustments(request_id, check_type);
END;
COMMIT;
