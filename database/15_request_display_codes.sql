-- Stop the backend before running this script, after 14_web_permissions.sql.
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51015, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF OBJECT_ID(N'dbo.RequestDisplayCodeSequence', N'SO') IS NULL
    EXEC(N'CREATE SEQUENCE dbo.RequestDisplayCodeSequence AS bigint START WITH 1 INCREMENT BY 1 NO CYCLE;');

IF OBJECT_ID(N'dbo.EmployeeDisplayCodeSequence', N'SO') IS NULL
BEGIN
    DECLARE @first_employee bigint;
    SELECT @first_employee = COALESCE(MAX(TRY_CONVERT(bigint, SUBSTRING(employee_code, 3, 28))), 0) + 1
    FROM dbo.employees
    WHERE UPPER(LEFT(employee_code, 2)) = N'NV'
      AND SUBSTRING(employee_code, 3, 28) NOT LIKE N'%[^0-9]%';
    DECLARE @employee_sequence_sql nvarchar(200) = CONCAT(
        N'CREATE SEQUENCE dbo.EmployeeDisplayCodeSequence AS bigint START WITH ',
        @first_employee, N' INCREMENT BY 1 NO CYCLE;');
    EXEC(@employee_sequence_sql);
END;

IF COL_LENGTH(N'dbo.requests', N'legacy_request_code') IS NULL
    ALTER TABLE dbo.requests ADD legacy_request_code nvarchar(30) NULL;

EXEC(N'
    DECLARE @changes table (
        id bigint PRIMARY KEY, previous_code nvarchar(30) NOT NULL, new_code nvarchar(30) NOT NULL
    );

    CREATE TABLE #request_codes (
        id bigint PRIMARY KEY, prefix char(2) NOT NULL, day_code char(6) NOT NULL, serial bigint NOT NULL
    );

    INSERT #request_codes (id, prefix, day_code, serial)
    SELECT r.id, CASE WHEN t.type_code = N''LEAVE'' THEN ''NP'' ELSE ''GT'' END,
           CONVERT(char(6), DATEADD(HOUR, 7, r.created_date), 12),
           NEXT VALUE FOR dbo.RequestDisplayCodeSequence OVER (ORDER BY r.created_date, r.id)
    FROM dbo.requests AS r
    JOIN dbo.request_types AS t ON t.id = r.request_type_id
    WHERE t.type_code IN (N''LEAVE'', N''EXPLAIN'') AND r.legacy_request_code IS NULL
      AND r.request_code NOT LIKE
          (CASE WHEN t.type_code = N''LEAVE'' THEN N''NP-'' ELSE N''GT-'' END)
          + N''[0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9]%'';

    UPDATE r
    SET legacy_request_code = r.request_code,
        request_code = CONCAT(m.prefix, ''-'', m.day_code, ''-'',
            CASE WHEN m.serial < 1000 THEN RIGHT(CONCAT(''000'', m.serial), 4)
                 ELSE CONVERT(varchar(19), m.serial) END),
        updated_user = 0, updated_date = SYSUTCDATETIME()
    OUTPUT INSERTED.id, DELETED.request_code, INSERTED.request_code INTO @changes
    FROM dbo.requests AS r JOIN #request_codes AS m ON m.id = r.id;

    INSERT dbo.audit_logs (actor_employee_id, action, table_name, record_id, old_value, new_value)
    SELECT 0, ''UPDATE'', ''requests'', c.id,
           (SELECT c.previous_code AS request_code FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT c.new_code AS request_code FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM @changes AS c;
');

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
JOIN dbo.roles AS er ON er.id = e.role_id AND er.deleted = 0 AND er.role_code IN (''EMPLOYEE'', ''MANAGER'', ''HR'')
WHERE a.deleted = 0 AND NOT EXISTS (
    SELECT 1 FROM dbo.requests AS r
    JOIN dbo.request_types AS t ON t.id = r.request_type_id
    WHERE r.employee_id = a.employee_id AND r.deleted = 0 AND r.status = ''Approved''
      AND t.type_code = N''LEAVE'' AND a.work_date BETWEEN r.from_date AND r.to_date
);
');

COMMIT;
