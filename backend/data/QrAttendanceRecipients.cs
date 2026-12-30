namespace AttendanceApp.Data;

internal static class QrAttendanceRecipients
{
    public const int PushLifetimeSeconds = 120;

    public const string ActiveShifts = $$"""
        SELECT DISTINCT a.employee_id, a.work_location_id
        FROM dbo.shift_assignments AS a
        JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
        JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
        JOIN dbo.employees AS e ON e.id = a.employee_id AND e.deleted = 0 AND e.is_locked = 0
        JOIN dbo.roles AS role ON role.id = e.role_id AND role.deleted = 0
        CROSS JOIN (SELECT DATEADD(HOUR, 7, SYSUTCDATETIME()) AS local_now) AS clock
        WHERE a.deleted = 0 AND a.work_date = CAST(clock.local_now AS date)
          AND s.start_time <= CAST(clock.local_now AS time) AND s.end_time > CAST(clock.local_now AS time)
          AND role.role_code IN ('EMPLOYEE', 'MANAGER', 'HR')
          AND NOT {{ApprovedLeaveCalendar.HasApprovedLeave}}
        """;
}
