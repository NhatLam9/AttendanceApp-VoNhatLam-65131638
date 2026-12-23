namespace AttendanceApp.Data;

internal static class RequestReviewRouting
{
    // The employee opening the request is aliased e in leave, explanation and dashboard queries.
    public const string RequiresHr = """
        (EXISTS (
            SELECT 1 FROM dbo.roles AS rr
            WHERE rr.id = e.role_id AND rr.deleted = 0 AND rr.role_code = N'MANAGER'
        ) OR EXISTS (
            SELECT 1 FROM dbo.positions AS p
            WHERE p.id = e.position_id AND p.deleted = 0
              AND (UPPER(p.position_code) IN (N'DIRECTOR', N'MANAGER')
                   OR UPPER(p.position_name) IN (N'GIÁM ĐỐC', N'TRƯỞNG PHÒNG'))
        ))
        """;
}
