using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/me/schedule")]
public sealed class MyScheduleController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<IReadOnlyList<PersonalShift>>> List(
        [FromQuery] ShiftAssignmentRange range, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
        {
            return Forbid();
        }

        var from = range.From.GetValueOrDefault();
        var to = range.To.GetValueOrDefault();
        const string sql = $$"""
            SELECT a.id AS Id, a.work_date AS WorkDate, s.shift_name AS ShiftName,
                   s.start_time AS StartTime, s.end_time AS EndTime,
                   l.location_name AS LocationName, l.address AS Address,
                   {{ApprovedLeaveCalendar.IsOnLeave}}
            FROM dbo.shift_assignments AS a
            JOIN dbo.shifts AS s ON s.id = a.shift_id
            JOIN dbo.work_locations AS l ON l.id = a.work_location_id
            WHERE a.employee_id = {0} AND a.deleted = 0
              AND a.work_date BETWEEN {1} AND {2}
            """;

        return await db.Database.SqlQueryRaw<PersonalShift>(sql, employeeId, from, to)
            .OrderBy(a => a.WorkDate).ThenBy(a => a.StartTime).ThenBy(a => a.Id).ToListAsync(ct);
    }
}

public sealed record PersonalShift(long Id, DateOnly WorkDate, string ShiftName, TimeOnly StartTime,
    TimeOnly EndTime, string LocationName, string? Address, bool IsOnLeave);
