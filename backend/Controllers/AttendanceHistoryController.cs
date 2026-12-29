using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using AttendanceApp.Data;
using AttendanceApp.Reports;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Policy = WebPermissions.Attendance)]
[Route("api/attendance-history")]
public sealed class AttendanceHistoryController(AttendanceDbContext db, TimeProvider time) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<IReadOnlyList<AdminAttendanceShift>>> List(
        [FromQuery] AttendanceHistoryQuery query, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();

        return Ok(await Load(query, scope.DepartmentId, ct));
    }

    [Authorize(Policy = WebPermissions.ExportAttendance)]
    [HttpGet("export/{format}")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Export(string format, [FromQuery] AttendanceHistoryQuery query, CancellationToken ct)
    {
        if (format is not ("pdf" or "xlsx")) return NotFound();
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();

        var rows = await Load(query, scope.DepartmentId, ct);
        var from = query.From.GetValueOrDefault();
        var to = query.To.GetValueOrDefault();
        var fileName = $"cham-cong-{from:yyyy-MM-dd}-{to:yyyy-MM-dd}.{format}";
        return format == "pdf"
            ? File(AttendanceReport.Pdf(rows, from, to), "application/pdf", fileName)
            : File(AttendanceReport.Excel(rows, from, to),
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", fileName);
    }

    [Authorize(Policy = WebPermissions.ExportAttendance)]
    [HttpGet("matrix/{format}")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> ExportMatrix(string format, [FromQuery] AttendanceMatrixQuery query, CancellationToken ct)
    {
        if (format is not ("pdf" or "xlsx")) return NotFound();
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();

        if (query.DepartmentId is long requestedDepartment &&
            scope.DepartmentId != 0 && requestedDepartment != scope.DepartmentId)
            return Forbid();

        var departmentId = query.DepartmentId ?? scope.DepartmentId;
        var department = departmentId == 0 ? null : await db.Database.SqlQuery<string>($"""
            SELECT department_name AS [Value] FROM dbo.departments WHERE id = {departmentId} AND deleted = 0
            """).SingleOrDefaultAsync(ct);
        if (departmentId != 0 && department is null)
            return Problem(statusCode: 400, detail: "Phòng ban đã chọn không còn hiệu lực. Vui lòng chọn lại.");

        var (from, to) = query.GetRange();
        var rows = await Load(new AttendanceHistoryQuery
        {
            From = from,
            To = to,
            IncludeScheduled = true,
            Keyword = query.Keyword
        }, departmentId, ct);
        var matrix = new AttendanceMatrixReport(rows, from, to,
            DateTimeOffset.UtcNow.ToOffset(TimeSpan.FromHours(7)), department);
        var monthlySummary = query.Period == "month" && (query.Summary || format == "xlsx")
            ? matrix.MonthlySummary(department ?? "Tất cả")
            : null;
        if (format == "pdf" && monthlySummary is not null)
            return File(monthlySummary.Pdf(), "application/pdf", $"tong-hop-cong-thang-{from:yyyy-MM}.pdf");

        var fileName = $"lich-su-in-out-{from:yyyy-MM-dd}-{to:yyyy-MM-dd}.{format}";
        return format == "pdf"
            ? File(matrix.Pdf(), "application/pdf", fileName)
            : File(matrix.Excel(monthlySummary),
                "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", fileName);
    }

    private async Task<IReadOnlyList<AdminAttendanceShift>> Load(
        AttendanceHistoryQuery query, long departmentId, CancellationToken ct)
    {
        const string sql = $$"""
            SELECT a.id AS Id, a.work_date AS WorkDate, e.employee_code AS EmployeeCode, e.full_name AS EmployeeName,
                   a.employee_id AS EmployeeId,
                   s.shift_name AS ShiftName, s.start_time AS StartTime, s.end_time AS EndTime,
                   l.location_name AS LocationName,
                   ci.check_time AS CheckInUtc, ci.status AS CheckInStatus, ci.late_minutes AS LateMinutes,
                   co.check_time AS CheckOutUtc, co.status AS CheckOutStatus,
                   CAST(CASE WHEN ci.method = 'EXPLAIN' THEN 1 ELSE 0 END AS bit) AS CheckInAdjusted,
                   CAST(CASE WHEN co.method = 'EXPLAIN' THEN 1 ELSE 0 END AS bit) AS CheckOutAdjusted,
                   {{ApprovedLeaveCalendar.IsOnLeave}}
            FROM dbo.shift_assignments AS a
            JOIN dbo.employees AS e ON e.id = a.employee_id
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
            WHERE a.deleted = 0 AND a.work_date BETWEEN {0} AND {1}
              AND ({2} = 0 OR e.department_id = {2})
            """;
        var rows = db.Database.SqlQueryRaw<HistoryRow>(
            sql, query.From.GetValueOrDefault(), query.To.GetValueOrDefault(), departmentId);

        var vietnamNow = time.GetUtcNow().ToOffset(TimeSpan.FromHours(7)).DateTime;
        var today = DateOnly.FromDateTime(vietnamNow);
        var localTime = TimeOnly.FromDateTime(vietnamNow);

        if (!query.IncludeScheduled && query.CheckInStatus != "Missing")
            rows = rows.Where(row => row.IsOnLeave || row.CheckInUtc != null || row.CheckOutUtc != null);
        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            rows = rows.Where(row => row.EmployeeCode.Contains(keyword) || row.EmployeeName.Contains(keyword));
        if (query.CheckInStatus == "OnLeave")
            rows = rows.Where(row => row.IsOnLeave);
        else if (query.CheckInStatus == "Missing")
            rows = rows.Where(row => !row.IsOnLeave && row.CheckInUtc == null && row.CheckOutUtc == null &&
                (row.WorkDate < today || (row.WorkDate == today && row.StartTime <= localTime)));
        else if (query.CheckInStatus is { } status)
            rows = rows.Where(row => !row.IsOnLeave && row.CheckInStatus == status);

        var history = await rows.OrderBy(row => row.WorkDate).ThenBy(row => row.StartTime)
            .ThenBy(row => row.EmployeeCode).ThenBy(row => row.Id).ToListAsync(ct);

        return history.Select(row => new AdminAttendanceShift(
            row.Id, row.WorkDate, row.EmployeeCode, row.EmployeeName, row.ShiftName,
            row.StartTime, row.EndTime, row.LocationName,
            ToPunch(row.CheckInUtc, row.CheckInStatus, row.LateMinutes.GetValueOrDefault(), row.CheckInAdjusted),
            ToPunch(row.CheckOutUtc, row.CheckOutStatus, 0, row.CheckOutAdjusted), row.IsOnLeave, row.EmployeeId)
        {
            HasStarted = row.WorkDate < today || (row.WorkDate == today && row.StartTime <= localTime)
        }).ToList();
    }

    private static AttendancePunch? ToPunch(DateTime? time, string? status, int lateMinutes, bool adjusted) =>
        time is DateTime utc && status is not null
            ? new AttendancePunch(status, new DateTimeOffset(DateTime.SpecifyKind(utc, DateTimeKind.Utc)), lateMinutes, adjusted)
            : null;

    private sealed record HistoryRow(long Id, DateOnly WorkDate, string EmployeeCode, string EmployeeName,
        string ShiftName, TimeOnly StartTime, TimeOnly EndTime, string LocationName, DateTime? CheckInUtc,
        string? CheckInStatus, int? LateMinutes, DateTime? CheckOutUtc, string? CheckOutStatus, bool IsOnLeave, long EmployeeId, bool CheckInAdjusted, bool CheckOutAdjusted);
}

public sealed class AttendanceHistoryQuery : IValidatableObject
{
    [Required] public DateOnly? From { get; init; }
    [Required] public DateOnly? To { get; init; }
    public bool IncludeScheduled { get; init; }
    [StringLength(150)] public string? Keyword { get; init; }
    [AllowedValues("OnTime", "Late", "Missing", "OnLeave", null)] public string? CheckInStatus { get; init; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (From is DateOnly from && To is DateOnly to && (to < from || to.DayNumber - from.DayNumber >= 7))
            yield return new ValidationResult("Chọn khoảng ngày hợp lệ, tối đa 7 ngày.", [nameof(To)]);
    }
}

public sealed class AttendanceMatrixQuery : IValidatableObject
{
    [Required] public DateOnly? Date { get; init; }
    [AllowedValues("week", "month")] public string Period { get; init; } = "week";
    public bool Summary { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? DepartmentId { get; init; }
    [StringLength(150)] public string? Keyword { get; init; }

    internal (DateOnly From, DateOnly To) GetRange()
    {
        var date = Date.GetValueOrDefault();
        if (Period == "month")
            return (new DateOnly(date.Year, date.Month, 1),
                new DateOnly(date.Year, date.Month, DateTime.DaysInMonth(date.Year, date.Month)));

        var monday = date.AddDays(-((int)date.DayOfWeek + 6) % 7);
        return (monday, monday.AddDays(6));
    }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (Period == "week" && Date is DateOnly date && date.DayNumber - ((int)date.DayOfWeek + 6) % 7 + 6 > DateOnly.MaxValue.DayNumber)
            yield return new ValidationResult("Tuần báo cáo vượt quá phạm vi ngày hợp lệ.", [nameof(Date)]);
    }
}

public sealed record AdminAttendanceShift(long Id, DateOnly WorkDate, string EmployeeCode, string EmployeeName,
    string ShiftName, TimeOnly StartTime, TimeOnly EndTime, string LocationName,
    AttendancePunch? CheckIn, AttendancePunch? CheckOut, bool IsOnLeave, long EmployeeId)
{
    public bool HasStarted { get; init; }
}
