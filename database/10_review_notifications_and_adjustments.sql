-- Chạy sau 09_combined_explanations.sql. Giữ dữ liệu chấm công và thông báo cũ.
SET XACT_ABORT ON;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51011, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.notifications', N'review_read_date') IS NULL
    ALTER TABLE dbo.notifications ADD review_read_date DATETIME2(3) NULL;

IF OBJECT_ID(N'dbo.attendance_explanation_adjustments', N'U') IS NOT NULL
BEGIN
    EXEC(N'
        INSERT dbo.audit_logs (actor_employee_id, action, table_name, record_id, old_value, new_value,
                               action_time, created_date, created_user, updated_date, updated_user)
        SELECT a.actor_id, ''UPDATE'', ''attendance_logs'', a.attendance_log_id,
            (SELECT a.check_type AS check_type, a.old_check_time AS check_time, a.old_status AS status,
                    a.old_late_minutes AS late_minutes, a.old_method AS method
             FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER),
            (SELECT a.check_type AS check_type, a.new_check_time AS check_time, a.new_status AS status,
                    a.new_late_minutes AS late_minutes, ''EXPLAIN'' AS method, a.request_id AS source_request_id
             FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER),
            a.created_date, a.created_date, a.actor_id, a.created_date, a.actor_id
        FROM dbo.attendance_explanation_adjustments AS a WITH (TABLOCKX, HOLDLOCK);

        DROP TABLE dbo.attendance_explanation_adjustments;
    ');
END;

COMMIT;
