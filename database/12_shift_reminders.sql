-- Chạy sau các bản cập nhật 05–11. Có thể chạy lại.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51012, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.notifications', N'shift_starts_utc') IS NULL
    ALTER TABLE dbo.notifications ADD shift_starts_utc DATETIME2(3) NULL;

IF NOT EXISTS (
    SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.notifications')
      AND name = N'UX_notifications_active_shift_reminder'
)
    EXEC(N'CREATE UNIQUE INDEX UX_notifications_active_shift_reminder
        ON dbo.notifications(ref_id, employee_id, shift_starts_utc)
        WHERE ref_type = ''shift-reminder'' AND deleted = 0');

EXEC(N'
CREATE OR ALTER VIEW dbo.shift_reminder_schedule AS
SELECT a.id AS assignment_id, a.employee_id, a.work_date,
       CONCAT(N''Ca '', s.shift_name, N'' bắt đầu lúc '', CONVERT(char(5), s.start_time, 108),
              N'' ngày '', CONVERT(char(10), a.work_date, 103), N''. Hãy chuẩn bị chấm công.'') AS notice_content,
       DATEADD(SECOND, DATEDIFF(SECOND, CAST(''00:00'' AS time), s.start_time),
           DATEADD(HOUR, -7, CAST(a.work_date AS datetime2(3)))) AS starts_utc,
       CAST(CASE WHEN EXISTS (
           SELECT 1 FROM dbo.attendance_logs AS al
           WHERE al.shift_assignment_id = a.id AND al.employee_id = a.employee_id
             AND al.deleted = 0 AND al.check_type = ''IN''
       ) THEN 1 ELSE 0 END AS bit) AS checked_in
FROM dbo.shift_assignments AS a
JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
JOIN dbo.employees AS e ON e.id = a.employee_id AND e.deleted = 0 AND e.is_locked = 0
JOIN dbo.roles AS er ON er.id = e.role_id AND er.deleted = 0 AND er.role_code = ''EMPLOYEE''
WHERE a.deleted = 0 AND NOT EXISTS (
    SELECT 1 FROM dbo.requests AS r
    JOIN dbo.request_types AS t ON t.id = r.request_type_id
    WHERE r.employee_id = a.employee_id AND r.deleted = 0 AND r.status = ''Approved''
      AND t.type_code = N''LEAVE'' AND a.work_date BETWEEN r.from_date AND r.to_date
);
');

COMMIT;
