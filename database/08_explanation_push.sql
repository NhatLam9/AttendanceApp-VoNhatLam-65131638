-- Chạy sau 05_push_notifications.sql và 07_explanation_evidence.sql.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51008, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;

IF COL_LENGTH(N'dbo.notifications', N'push_completed_date') IS NULL
    THROW 51009, N'Hãy chạy 05_push_notifications.sql trước.', 1;

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.notifications')
               AND name = N'IX_notifications_explanation_push')
    EXEC(N'CREATE INDEX IX_notifications_explanation_push ON dbo.notifications(push_next_attempt, id)
        INCLUDE (push_completed_date)
        WHERE deleted = 0 AND push_completed_date IS NULL AND ref_type = ''explanation-review''');
