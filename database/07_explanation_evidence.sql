-- Chạy sau 06_attendance_explanations.sql. Có thể chạy lại.
SET XACT_ABORT ON;
IF DB_NAME() <> N'AttendanceManagementDB_65131638'
    THROW 51007, N'Hãy chọn đúng database AttendanceManagementDB_65131638.', 1;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.attendance_explanation_evidence', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.attendance_explanation_evidence (
        request_id BIGINT NOT NULL PRIMARY KEY,
        content_type VARCHAR(20) NOT NULL,
        image_bytes VARBINARY(MAX) NOT NULL,
        CONSTRAINT FK_explanation_evidence_request FOREIGN KEY (request_id) REFERENCES dbo.requests(id),
        CONSTRAINT CK_explanation_evidence_type CHECK (content_type IN ('image/jpeg','image/png')),
        CONSTRAINT CK_explanation_evidence_size CHECK (DATALENGTH(image_bytes) BETWEEN 12 AND 2097152)
    );
END;
COMMIT;
