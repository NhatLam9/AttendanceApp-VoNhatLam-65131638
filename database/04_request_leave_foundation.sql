/*
    Nâng cấp database hiện có cho đơn từ và quỹ phép.
    Có thể chạy lại. Giữ nguyên các bản ghi hiện có.
*/
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51001, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    IF EXISTS (
        SELECT 1 FROM dbo.leave_balances
        WHERE deleted = 0 AND used_days > total_days
    )
        THROW 51002, N'Có quỹ phép đang hiệu lực đã dùng vượt tổng. Hãy đối chiếu dữ liệu trước khi nâng cấp.', 1;

    IF NOT EXISTS (
        SELECT 1 FROM sys.check_constraints
        WHERE parent_object_id = OBJECT_ID(N'dbo.leave_balances', N'U')
          AND name = N'CK_leave_balances_active_capacity'
    )
    BEGIN
        ALTER TABLE dbo.leave_balances WITH CHECK
            ADD CONSTRAINT CK_leave_balances_active_capacity CHECK (deleted = 1 OR used_days <= total_days);
    END
    ELSE IF EXISTS (
        SELECT 1 FROM sys.check_constraints
        WHERE parent_object_id = OBJECT_ID(N'dbo.leave_balances', N'U')
          AND name = N'CK_leave_balances_active_capacity'
          AND (is_disabled = 1 OR is_not_trusted = 1)
    )
    BEGIN
        ALTER TABLE dbo.leave_balances WITH CHECK CHECK CONSTRAINT CK_leave_balances_active_capacity;
    END;

    IF NOT EXISTS (
        SELECT 1 FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'dbo.requests', N'U')
          AND name = N'IX_requests_active_employee_type_dates'
    )
    BEGIN
        CREATE INDEX IX_requests_active_employee_type_dates
            ON dbo.requests(employee_id, request_type_id, from_date)
            INCLUDE (to_date, status)
            WHERE deleted = 0;
    END;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

DECLARE @current_year INT = YEAR(DATEADD(HOUR, 7, SYSUTCDATETIME()));

SELECT name AS constraint_name, is_disabled, is_not_trusted
FROM sys.check_constraints
WHERE parent_object_id = OBJECT_ID(N'dbo.leave_balances', N'U')
  AND name = N'CK_leave_balances_active_capacity';

SELECT name AS index_name, is_disabled
FROM sys.indexes
WHERE object_id = OBJECT_ID(N'dbo.requests', N'U')
  AND name = N'IX_requests_active_employee_type_dates';

SELECT @current_year AS balance_year, COUNT(*) AS active_employees_missing_balance
FROM dbo.employees AS e
WHERE e.deleted = 0 AND e.is_locked = 0
  AND NOT EXISTS (
      SELECT 1 FROM dbo.leave_balances AS b
      WHERE b.employee_id = e.id AND b.balance_year = @current_year AND b.deleted = 0
  );

SELECT TOP (20) r.id, r.request_code, t.type_code, r.status, r.from_date, r.to_date, r.leave_days,
       CASE WHEN r.approver_employee_id IS NOT NULL AND r.approved_date IS NOT NULL
            THEN 1 ELSE 0 END AS has_review_metadata
FROM dbo.requests AS r
LEFT JOIN dbo.request_types AS t ON t.id = r.request_type_id
WHERE r.deleted = 0
ORDER BY r.id DESC;
