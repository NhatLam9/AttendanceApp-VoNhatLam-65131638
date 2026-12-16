-- Chạy sau 06 và 07, trước khi deploy backend mới. Có thể chạy lại.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51010, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;
BEGIN TRANSACTION;
IF COL_LENGTH(N'dbo.requests', N'explain_out_time_utc') IS NULL
    ALTER TABLE dbo.requests ADD explain_out_time_utc DATETIME2(3) NULL;
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.requests')
    AND name=N'CK_requests_explanation_out')
    EXEC(N'ALTER TABLE dbo.requests WITH CHECK ADD CONSTRAINT CK_requests_explanation_out CHECK (
        explain_out_time_utc IS NULL OR (explain_check_type = ''IN'' AND explain_check_time_utc IS NOT NULL
        AND explain_out_time_utc > explain_check_time_utc))');
-- Một đơn có thể phát sinh hai lượt IN/OUT, mỗi loại chỉ một lần.
IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.attendance_logs')
    AND name=N'UX_attendance_explanation_source')
    DROP INDEX UX_attendance_explanation_source ON dbo.attendance_logs;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.attendance_logs')
    AND name=N'UX_attendance_explanation_source_punch')
    EXEC(N'CREATE UNIQUE INDEX UX_attendance_explanation_source_punch
        ON dbo.attendance_logs(source_request_id, check_type) WHERE source_request_id IS NOT NULL');
COMMIT;
