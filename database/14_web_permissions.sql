-- Run after 13_checkout_reminders.sql. Safe to run again.
SET XACT_ABORT ON;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51014, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;
IF COL_LENGTH(N'dbo.roles', N'web_permissions') IS NULL
    ALTER TABLE dbo.roles ADD web_permissions nvarchar(max) NULL;
COMMIT;
