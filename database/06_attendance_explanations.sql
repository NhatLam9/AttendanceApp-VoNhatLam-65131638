-- Chạy sau 01_schema.sql trên database của dự án. Có thể chạy lại.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51004, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.requests', N'explain_check_type') IS NULL
    ALTER TABLE dbo.requests ADD explain_check_type VARCHAR(3) NULL, explain_check_time_utc DATETIME2(3) NULL;

IF COL_LENGTH(N'dbo.attendance_logs', N'source_request_id') IS NULL
    ALTER TABLE dbo.attendance_logs ADD source_request_id BIGINT NULL;

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.requests') AND name = N'CK_requests_explanation')
    EXEC(N'ALTER TABLE dbo.requests ADD CONSTRAINT CK_requests_explanation CHECK (
        (explain_check_type IS NULL AND explain_check_time_utc IS NULL) OR
        (explain_check_type IS NOT NULL AND explain_check_type IN (''IN'',''OUT'')
         AND explain_check_time_utc IS NOT NULL AND shift_assignment_id IS NOT NULL AND from_date = to_date)
    )');

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints
    WHERE parent_object_id = OBJECT_ID(N'dbo.attendance_logs') AND name = N'CK_attendance_logs_explanation_source')
BEGIN
    ALTER TABLE dbo.attendance_logs DROP CONSTRAINT CK_attendance_logs_method;
    ALTER TABLE dbo.attendance_logs ADD CONSTRAINT CK_attendance_logs_method
        CHECK (method IN ('GPS','QR','GPS_QR','WIFI','EXPLAIN'));
    EXEC(N'ALTER TABLE dbo.attendance_logs ADD CONSTRAINT CK_attendance_logs_explanation_source CHECK (
        (method = ''EXPLAIN'' AND source_request_id IS NOT NULL) OR
        (method <> ''EXPLAIN'' AND source_request_id IS NULL)
    )');
END;

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.requests') AND name = N'UX_requests_pending_explanation')
    EXEC(N'CREATE UNIQUE INDEX UX_requests_pending_explanation ON dbo.requests(shift_assignment_id, explain_check_type)
         WHERE deleted = 0 AND status = ''Pending'' AND explain_check_type IS NOT NULL');

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.attendance_logs') AND name = N'UX_attendance_explanation_source')
    EXEC(N'CREATE UNIQUE INDEX UX_attendance_explanation_source ON dbo.attendance_logs(source_request_id)
         WHERE source_request_id IS NOT NULL');

COMMIT;
