using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/me/attendance/history")]
public sealed class MyAttendanceHistoryController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<IReadOnlyList<AttendanceHistoryShift>>> List(
        [FromQuery, Range(1, 9999)] int year, [FromQuery, Range(1, 12)] int month,
        [FromQuery] bool includeMissing, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();

        var from = new DateOnly(year, month, 1);
        var to = new DateOnly(year, month, DateTime.DaysInMonth(year, month));
        const string sql = $$"""
            SELECT a.id AS Id, a.work_date AS WorkDate, s.shift_name AS ShiftName,
                   s.start_time AS StartTime, s.end_time AS EndTime, l.location_name AS LocationName,
                   ci.check_time AS CheckInUtc, ci.status AS CheckInStatus, ci.late_minutes AS LateMinutes,
                   co.check_time AS CheckOutUtc, co.status AS CheckOutStatus,
                   CAST(CASE WHEN ci.method = 'EXPLAIN' THEN 1 ELSE 0 END AS bit) AS CheckInAdjusted,
                   CAST(CASE WHEN co.method = 'EXPLAIN' THEN 1 ELSE 0 END AS bit) AS CheckOutAdjusted,
                   {{ApprovedLeaveCalendar.IsOnLeave}}
            FROM dbo.shift_assignments AS a
            JOIN dbo.shifts AS s ON s.id = a.shift_id
            JOIN dbo.work_locations AS l ON l.id = a.work_location_id
            OUTER APPLY (
                SELECT TOP (1) log.check_time, log.status, log.late_minutes, log.method
                FROM dbo.attendance_logs AS log
                WHERE log.shift_assignment_id = a.id AND log.employee_id = a.employee_id
                  AND log.check_type = 'IN' AND log.deleted = 0
                ORDER BY log.check_time, log.id
            ) AS ci
            OUTER APPLY (
                SELECT TOP (1) log.check_time, log.status, log.method
                FROM dbo.attendance_logs AS log
                WHERE log.shift_assignment_id = a.id AND log.employee_id = a.employee_id
                  AND log.check_type = 'OUT' AND log.deleted = 0
                ORDER BY log.check_time, log.id
            ) AS co
            WHERE a.employee_id = {0} AND a.deleted = 0 AND a.work_date BETWEEN {1} AND {2}
            """;

        var source = db.Database.SqlQueryRaw<AttendanceHistoryRow>(sql, employeeId, from, to);
        if (!includeMissing)
            source = source.Where(row => row.IsOnLeave || row.CheckInUtc != null || row.CheckOutUtc != null);
        var rows = await source.OrderByDescending(row => row.WorkDate).ThenBy(row => row.StartTime)
            .ThenBy(row => row.Id).ToListAsync(ct);

        return rows.Select(row => new AttendanceHistoryShift(
            row.Id, row.WorkDate, row.ShiftName, row.StartTime, row.EndTime, row.LocationName,
            ToPunch(row.CheckInUtc, row.CheckInStatus, row.LateMinutes.GetValueOrDefault(), row.CheckInAdjusted),
            ToPunch(row.CheckOutUtc, row.CheckOutStatus, 0, row.CheckOutAdjusted), row.IsOnLeave)).ToList();
    }

    private static AttendancePunch? ToPunch(DateTime? time, string? status, int lateMinutes, bool adjusted) =>
        time is DateTime utc && status is not null
            ? new AttendancePunch(status, new DateTimeOffset(DateTime.SpecifyKind(utc, DateTimeKind.Utc)), lateMinutes, adjusted)
            : null;

    private sealed record AttendanceHistoryRow(long Id, DateOnly WorkDate, string ShiftName, TimeOnly StartTime,
        TimeOnly EndTime, string LocationName, DateTime? CheckInUtc, string? CheckInStatus, int? LateMinutes,
        DateTime? CheckOutUtc, string? CheckOutStatus, bool IsOnLeave, bool CheckInAdjusted, bool CheckOutAdjusted);
}

public sealed record AttendanceHistoryShift(long Id, DateOnly WorkDate, string ShiftName, TimeOnly StartTime,
    TimeOnly EndTime, string LocationName, AttendancePunch? CheckIn, AttendancePunch? CheckOut, bool IsOnLeave);
