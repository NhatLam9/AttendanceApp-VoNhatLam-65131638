namespace AttendanceApp.Data;

internal static class ApprovedLeaveCalendar
{
    public const string ApprovedLeave = "r.deleted = 0 AND r.status = 'Approved' AND t.type_code = N'LEAVE'";

    // These predicates use a for the shift assignment.
    public const string HasApprovedLeave = $$"""
        EXISTS (
            SELECT 1
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            WHERE r.employee_id = a.employee_id AND {{ApprovedLeave}}
              AND a.work_date BETWEEN r.from_date AND r.to_date
        )
        """;

    public const string IsOnLeave = $"CAST(CASE WHEN {HasApprovedLeave} THEN 1 ELSE 0 END AS bit) AS IsOnLeave";
}
