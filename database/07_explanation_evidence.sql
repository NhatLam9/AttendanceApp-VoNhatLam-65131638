-- Chạy sau 06_attendance_explanations.sql. Có thể chạy lại.
SET XACT_ABORT ON;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51007, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;

BEGIN TRANSACTION;

IF COL_LENGTH(N'dbo.requests', N'explain_evidence_bytes') IS NULL
    ALTER TABLE dbo.requests ADD explain_evidence_bytes VARBINARY(MAX) NULL;
IF COL_LENGTH(N'dbo.requests', N'explain_evidence_type') IS NULL
    ALTER TABLE dbo.requests ADD explain_evidence_type VARCHAR(20) NULL;

IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.requests')
               AND name = N'CK_requests_explanation_evidence')
    EXEC(N'ALTER TABLE dbo.requests WITH CHECK ADD CONSTRAINT CK_requests_explanation_evidence CHECK (
        (explain_evidence_bytes IS NULL AND explain_evidence_type IS NULL)
        OR (explain_check_type IS NOT NULL AND explain_evidence_bytes IS NOT NULL
            AND explain_evidence_type IS NOT NULL AND explain_evidence_type IN (''image/jpeg'', ''image/png'')
            AND DATALENGTH(explain_evidence_bytes) BETWEEN 12 AND 2097152)
    )');

IF OBJECT_ID(N'dbo.attendance_explanation_evidence', N'U') IS NOT NULL
BEGIN
    EXEC(N'
        UPDATE r
        SET explain_evidence_bytes = e.image_bytes, explain_evidence_type = e.content_type
        FROM dbo.requests AS r
        JOIN dbo.attendance_explanation_evidence AS e WITH (TABLOCKX, HOLDLOCK) ON e.request_id = r.id
        WHERE r.explain_evidence_bytes IS NULL;

        IF EXISTS (
            SELECT 1 FROM dbo.attendance_explanation_evidence AS e
            LEFT JOIN dbo.requests AS r ON r.id = e.request_id
            WHERE r.explain_evidence_bytes IS NULL OR r.explain_evidence_type IS NULL
               OR r.explain_evidence_type <> e.content_type
               OR DATALENGTH(r.explain_evidence_bytes) <> DATALENGTH(e.image_bytes)
               OR r.explain_evidence_bytes <> e.image_bytes
        )
            THROW 51012, N''Có ảnh minh chứng cũ chưa được chuyển nguyên vẹn.'', 1;

        DROP TABLE dbo.attendance_explanation_evidence;
    ');
END;

COMMIT;
