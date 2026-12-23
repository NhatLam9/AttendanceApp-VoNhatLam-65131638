-- Chạy sau 12_shift_reminders.sql. Có thể chạy lại.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51013, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.notifications', N'shift_ends_utc') IS NULL
    ALTER TABLE dbo.notifications ADD shift_ends_utc DATETIME2(3) NULL;

IF NOT EXISTS (
    SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.notifications')
      AND name = N'UX_notifications_active_shift_checkout_reminder'
)
    EXEC(N'CREATE UNIQUE INDEX UX_notifications_active_shift_checkout_reminder
        ON dbo.notifications(ref_id, employee_id, shift_ends_utc)
        WHERE ref_type = ''shift-checkout-reminder'' AND deleted = 0');

EXEC(N'
CREATE OR ALTER VIEW dbo.shift_reminder_events AS
SELECT r.assignment_id, r.employee_id, r.work_date, r.starts_utc AS due_utc,
       CAST(''shift-reminder'' AS varchar(30)) AS ref_type, N''Nhắc giờ vào ca'' AS title,
       r.notice_content, CAST(CASE WHEN r.checked_in = 0 THEN 1 ELSE 0 END AS bit) AS can_send
FROM dbo.shift_reminder_schedule AS r

UNION ALL

SELECT r.assignment_id, r.employee_id, r.work_date,
       DATEADD(SECOND, DATEDIFF(SECOND, CAST(''00:00'' AS time), s.end_time),
           DATEADD(HOUR, -7, CAST(r.work_date AS datetime2(3)))) AS due_utc,
       ''shift-checkout-reminder'', N''Nhắc chấm công ra'',
       CONCAT(N''Ca '', s.shift_name, N'' kết thúc lúc '', CONVERT(char(5), s.end_time, 108),
              N'' ngày '', CONVERT(char(10), r.work_date, 103), N''. Hãy chấm công ra khi kết thúc ca.''),
       CAST(CASE WHEN r.checked_in = 1 AND NOT EXISTS (
           SELECT 1 FROM dbo.attendance_logs AS al
           WHERE al.shift_assignment_id = r.assignment_id AND al.employee_id = r.employee_id
             AND al.deleted = 0 AND al.check_type = ''OUT''
       ) THEN 1 ELSE 0 END AS bit)
FROM dbo.shift_reminder_schedule AS r
JOIN dbo.shift_assignments AS a ON a.id = r.assignment_id
JOIN dbo.shifts AS s ON s.id = a.shift_id;
');

COMMIT;
