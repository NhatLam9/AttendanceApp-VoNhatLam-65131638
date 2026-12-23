using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize]
[Route("api/admin/dashboard")]
public sealed class AdminDashboardController(AttendanceDbContext db, TimeProvider time) : ControllerBase
{
    [HttpGet]
    [Authorize(Policy = WebPermissions.Dashboard)]
    public async Task<IActionResult> Get(CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        var date = DateOnly.FromDateTime(time.GetUtcNow().ToOffset(TimeSpan.FromHours(7)).DateTime);
        var canSeeAttendance = WebPermissions.Has(User, WebPermissions.Attendance);
        var canSeeAssignments = WebPermissions.Has(User, WebPermissions.Assignments);
        if (!canSeeAttendance && !canSeeAssignments)
            return Ok(new { date, allDepartments = scope.DepartmentId == 0, today = (object?)null, attendance = Array.Empty<object>() });

        const string sql = $$"""
            SELECT totals.WorkDate, COUNT(*) AS Assigned,
                   SUM(CASE WHEN totals.OnLeave = 0 AND totals.CheckedIn = 1 THEN 1 ELSE 0 END) AS CheckedIn,
                   SUM(CASE WHEN totals.OnLeave = 0 AND totals.Late = 1 THEN 1 ELSE 0 END) AS Late,
                   SUM(CASE WHEN totals.OnLeave = 0 AND totals.CheckedIn = 0 THEN 1 ELSE 0 END) AS Missing,
                   SUM(totals.OnLeave) AS OnLeave
            FROM (
                SELECT days.WorkDate, days.EmployeeId, MAX(CONVERT(int, days.IsOnLeave)) AS OnLeave,
                       MAX(days.CheckedIn) AS CheckedIn, MAX(days.Late) AS Late
                FROM (
                    SELECT a.work_date AS WorkDate, a.employee_id AS EmployeeId,
                           {{ApprovedLeaveCalendar.IsOnLeave}},
                           COALESCE(punch.CheckedIn, 0) AS CheckedIn, COALESCE(punch.Late, 0) AS Late
                    FROM dbo.shift_assignments AS a
                    JOIN dbo.employees AS e ON e.id = a.employee_id AND e.deleted = 0
                    JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
                    JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
                    OUTER APPLY (
                        SELECT MAX(1) AS CheckedIn, MAX(CASE WHEN al.status = 'Late' THEN 1 ELSE 0 END) AS Late
                        FROM dbo.attendance_logs AS al
                        WHERE {3} = 1 AND al.shift_assignment_id = a.id AND al.employee_id = a.employee_id
                          AND al.deleted = 0 AND al.check_type = 'IN'
                    ) AS punch
                    WHERE a.deleted = 0 AND a.work_date BETWEEN {0} AND {1}
                      AND ({2} = 0 OR e.department_id = {2})
                ) AS days
                GROUP BY days.WorkDate, days.EmployeeId
            ) AS totals
            GROUP BY totals.WorkDate
            """;
        var firstDate = canSeeAttendance ? date.AddDays(-6) : date;
        var rows = await db.Database.SqlQueryRaw<AttendanceDay>(sql, firstDate, date, scope.DepartmentId, canSeeAttendance)
            .ToDictionaryAsync(day => day.WorkDate, ct);
        var current = rows.GetValueOrDefault(date) ?? EmptyDay(date);
        return Ok(new
        {
            date,
            allDepartments = scope.DepartmentId == 0,
            today = new
            {
                current.Assigned,
                checkedIn = canSeeAttendance ? current.CheckedIn : (int?)null,
                late = canSeeAttendance ? current.Late : (int?)null,
                missing = canSeeAttendance ? current.Missing : (int?)null,
                onLeave = canSeeAttendance ? current.OnLeave : (int?)null
            },
            attendance = canSeeAttendance
                ? Enumerable.Range(0, 7).Select(index =>
                {
                    var day = firstDate.AddDays(index);
                    return rows.GetValueOrDefault(day) ?? EmptyDay(day);
                }).ToArray()
                : []
        });
    }

    [HttpGet("pending")]
    public async Task<IActionResult> Pending(CancellationToken ct)
    {
        var leave = WebPermissions.Has(User, WebPermissions.ReviewLeave);
        var explanations = WebPermissions.Has(User, WebPermissions.ReviewExplanations);
        if (!leave && !explanations) return Forbid();

        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        const string pendingSql = $$"""
            SELECT r.id AS Id, r.request_code AS Code, e.full_name AS EmployeeName,
                   t.type_code AS Kind, r.created_date AS CreatedUtc
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id AND e.deleted = 0
            WHERE r.deleted = 0 AND r.status = 'Pending' AND r.employee_id <> {0}
              AND ({1} = 0 OR e.department_id = {1})
              AND (({2} = 1 AND t.type_code = N'LEAVE') OR ({3} = 1 AND t.type_code = N'EXPLAIN'))
              AND ({4} = 1 OR NOT {{RequestReviewRouting.RequiresHr}})
            """;
        var pending = db.Database.SqlQueryRaw<PendingRequest>(pendingSql,
            scope.Actor, scope.DepartmentId, leave, explanations, User.IsInRole("HR"));
        var counts = await pending.GroupBy(row => row.Kind)
            .Select(group => new { Kind = group.Key, Count = group.Count() })
            .ToDictionaryAsync(row => row.Kind, row => row.Count, ct);
        var leaveCount = counts.GetValueOrDefault("LEAVE");
        var explanationCount = counts.GetValueOrDefault("EXPLAIN");
        var items = await pending.OrderBy(row => row.CreatedUtc).ThenBy(row => row.Id).Take(6).ToListAsync(ct);
        return Ok(new
        {
            total = leaveCount + explanationCount,
            leaveCount,
            explanationCount,
            items = items.Select(row => row with { CreatedUtc = DateTime.SpecifyKind(row.CreatedUtc, DateTimeKind.Utc) })
        });
    }

    private static AttendanceDay EmptyDay(DateOnly date) => new(date, 0, 0, 0, 0, 0);
    private sealed record AttendanceDay(DateOnly WorkDate, int Assigned, int CheckedIn, int Late, int Missing, int OnLeave);
    private sealed record PendingRequest(long Id, string Code, string EmployeeName, string Kind, DateTime CreatedUtc);
}
