-- Run after 15_request_display_codes.sql. Safe to run again.
SET XACT_ABORT ON;

IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51016, N'Hãy chạy script trong AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

DECLARE @create_sequences nvarchar(max);

SELECT @create_sequences = STRING_AGG(CONVERT(nvarchar(max), CONCAT(
    N'CREATE SEQUENCE dbo.', QUOTENAME(p.sequence_name), N' AS bigint START WITH ',
    COALESCE(existing.last_number, 0) + 1, N' INCREMENT BY 1 NO CYCLE;')), CHAR(10))
FROM (VALUES
    (N'AD', N'AdminDisplayCodeSequence'),
    (N'QL', N'ManagerDisplayCodeSequence'),
    (N'HR', N'HrDisplayCodeSequence')
) AS p(prefix, sequence_name)
OUTER APPLY (
    SELECT MAX(TRY_CONVERT(bigint, SUBSTRING(e.employee_code, 3, 28))) AS last_number
    FROM dbo.employees AS e
    WHERE UPPER(LEFT(e.employee_code, 2)) = p.prefix
      AND LEN(e.employee_code) > 2
      AND SUBSTRING(e.employee_code, 3, 28) NOT LIKE N'%[^0-9]%'
) AS existing
WHERE OBJECT_ID(N'dbo.' + p.sequence_name, N'SO') IS NULL;

IF @create_sequences IS NOT NULL
    EXEC sys.sp_executesql @create_sequences;

COMMIT;
