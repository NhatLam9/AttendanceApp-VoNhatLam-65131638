-- Chạy trên DB phát triển sau 01_schema.sql. Có thể chạy lại.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51003, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.device_tokens', N'session_id') IS NULL
BEGIN
    ALTER TABLE dbo.device_tokens ADD session_id BIGINT NULL;
    ALTER TABLE dbo.device_tokens ALTER COLUMN fcm_token NVARCHAR(500) COLLATE Latin1_General_100_BIN2 NOT NULL;
END;

IF COL_LENGTH(N'dbo.notifications', N'push_attempts') IS NULL
    ALTER TABLE dbo.notifications ADD
        push_attempts INT NOT NULL CONSTRAINT DF_notifications_push_attempts DEFAULT 0,
        push_next_attempt DATETIME2(3) NULL,
        push_lease_id UNIQUEIDENTIFIER NULL,
        push_completed_date DATETIME2(3) NULL;

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.device_tokens') AND name=N'UX_device_tokens_active_fid')
    EXEC(N'CREATE UNIQUE INDEX UX_device_tokens_active_fid ON dbo.device_tokens(fcm_token)
        WHERE deleted = 0 AND session_id IS NOT NULL');

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.notifications') AND name=N'IX_notifications_push')
    EXEC(N'CREATE INDEX IX_notifications_push ON dbo.notifications(push_next_attempt, id)
        INCLUDE (push_completed_date)
        WHERE deleted = 0 AND push_completed_date IS NULL AND ref_type = ''leave-review''');

COMMIT;
