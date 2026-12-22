-- Các mã đặt lại chỉ lưu dưới dạng băm, cùng thời hạn UTC.
SET XACT_ABORT ON;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51012, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;
IF COL_LENGTH(N'dbo.employees', N'password_reset_hash') IS NULL
    ALTER TABLE dbo.employees ADD password_reset_hash CHAR(64) NULL,
        password_reset_expires_date DATETIME2(3) NULL;
COMMIT;
