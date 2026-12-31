-- Luot cap theo thang luu trong bang quy phep hien co.
SET XACT_ABORT ON;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51017, N'Hay chon AttendanceManagementDB_65131638.', 1;

IF COL_LENGTH(N'dbo.leave_balances', N'monthly_grants') IS NULL
    ALTER TABLE dbo.leave_balances ADD monthly_grants nvarchar(max) NULL;
