using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Globalization;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Route("api/shift-assignments")]
public sealed class ShiftAssignmentsController(AttendanceDbContext db) : ControllerBase
{
    [Authorize(Policy = WebPermissions.Assignments)]
    [HttpGet]
    public async Task<ActionResult<WorkConfigurationPage<ShiftAssignmentItem>>> List(
        [FromQuery] ShiftAssignmentQuery query, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null || !InScope(scope, query.DepartmentId)) return Forbid();

        var from = query.From.GetValueOrDefault();
        var to = query.To.GetValueOrDefault();
        var assignments = db.Database.SqlQuery<ShiftAssignmentItem>($"""
            SELECT a.id AS Id, a.work_date AS WorkDate, e.employee_code AS EmployeeCode, e.full_name AS EmployeeName,
                   d.department_name AS DepartmentName, s.id AS ShiftId, s.shift_name AS ShiftName,
                   s.start_time AS StartTime, s.end_time AS EndTime, l.id AS LocationId, l.location_name AS LocationName
            FROM dbo.shift_assignments AS a
            JOIN dbo.employees AS e ON e.id = a.employee_id
            JOIN dbo.shifts AS s ON s.id = a.shift_id
            JOIN dbo.work_locations AS l ON l.id = a.work_location_id
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id
            WHERE a.deleted = 0 AND a.work_date BETWEEN {from} AND {to}
              AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
              AND ({query.DepartmentId ?? 0} = 0 OR e.department_id = {query.DepartmentId ?? 0})
            """);

        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            assignments = assignments.Where(a => a.EmployeeCode.Contains(keyword) || a.EmployeeName.Contains(keyword));
        if (query.ShiftId is long shiftId)
            assignments = assignments.Where(a => a.ShiftId == shiftId);

        if (query.LocationId is long locationId)
            assignments = assignments.Where(a => a.LocationId == locationId);

        var total = await assignments.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var rows = offset >= total ? [] : await assignments.OrderBy(a => a.WorkDate).ThenBy(a => a.EmployeeCode)
            .ThenBy(a => a.StartTime).ThenBy(a => a.Id).Skip((int)offset).Take(query.PageSize).ToListAsync(ct);
        return new WorkConfigurationPage<ShiftAssignmentItem>(rows, query.Page, query.PageSize, total);
    }

    [Authorize(Policy = WebPermissions.FilterOptions)]
    [HttpGet("options")]
    public async Task<ActionResult<ShiftAssignmentOptions>> Options(CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();

        var departments = await db.Database.SqlQuery<EmployeeReferenceOption>($"""
            SELECT id AS Id, department_name AS Name FROM dbo.departments
            WHERE deleted = 0 AND ({scope.DepartmentId} = 0 OR id = {scope.DepartmentId})
            ORDER BY department_name, id
            """).ToListAsync(ct);
        var shifts = await db.Database.SqlQueryRaw<AssignmentShiftOption>("""
            SELECT id AS Id, shift_code AS Code, shift_name AS Name, start_time AS StartTime, end_time AS EndTime
            FROM dbo.shifts WHERE deleted = 0 ORDER BY shift_code, id
            """).ToListAsync(ct);
        var locations = await db.Database.SqlQueryRaw<EmployeeReferenceOption>("""
            SELECT id AS Id, location_name AS Name FROM dbo.work_locations WHERE deleted = 0 ORDER BY location_name, id
            """).ToListAsync(ct);
        return new ShiftAssignmentOptions(departments, shifts, locations);
    }

    [Authorize(Policy = WebPermissions.EditAssignments)]
    [HttpGet("employees")]
    public async Task<ActionResult<IReadOnlyList<AssignmentEmployeeOption>>> Employees(
        [FromQuery, StringLength(150)] string? keyword, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();

        var employees = db.Database.SqlQuery<AssignmentEmployeeOption>($"""
            SELECT e.id AS Id, e.employee_code AS Code, e.full_name AS Name
            FROM dbo.employees AS e WHERE e.deleted = 0
              AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
            """);
        if (keyword?.Trim() is { Length: > 0 } search)
            employees = employees.Where(e => e.Code.Contains(search) || e.Name.Contains(search));
        return await employees.OrderBy(e => e.Code).ThenBy(e => e.Id).Take(50).ToListAsync(ct);
    }

    [Authorize(Policy = WebPermissions.EditAssignments)]
    [HttpPost]
    [ProducesResponseType(typeof(ShiftAssignmentSaveResult), StatusCodes.Status201Created)]
    public async Task<ActionResult<ShiftAssignmentSaveResult>> Create(ShiftAssignmentInput input, CancellationToken ct)
    {
        var from = input.From.GetValueOrDefault();
        var to = input.To.GetValueOrDefault();
        var employeeId = input.EmployeeId ?? 0;
        var departmentId = input.DepartmentId ?? 0;
        var weekdaysOnly = input.WeekdaysOnly;

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null || !InScope(scope, input.DepartmentId)) return Forbid();

            var shift = await db.Database.SqlQuery<AssignmentShiftOption>($"""
                SELECT id AS Id, shift_code AS Code, shift_name AS Name, start_time AS StartTime, end_time AS EndTime
                FROM dbo.shifts WHERE id = {input.ShiftId} AND deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (shift is null) return Invalid(nameof(input.ShiftId), "Ca làm việc không còn hiệu lực.");
            if (!await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.work_locations WHERE id = {input.LocationId} AND deleted = 0
                """).AnyAsync(ct))
                return Invalid(nameof(input.LocationId), "Điểm chấm công không còn hiệu lực.");
            if (departmentId != 0 && !await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.departments WHERE id = {departmentId} AND deleted = 0
                """).AnyAsync(ct))
                return Invalid(nameof(input.DepartmentId), "Phòng ban không còn hiệu lực.");

            var leaveConflict = await FindLeaveConflict(from, to, employeeId, departmentId, scope, weekdaysOnly, ct);
            if (leaveConflict is not null) return leaveConflict;

            var conflict = await db.Database.SqlQuery<AssignmentConflict>($"""
                SELECT a.work_date AS WorkDate, e.employee_code AS EmployeeCode, s.shift_name AS ShiftName
                FROM dbo.shift_assignments AS a
                JOIN dbo.employees AS e ON e.id = a.employee_id
                JOIN dbo.shifts AS s ON s.id = a.shift_id
                WHERE e.deleted = 0 AND a.deleted = 0 AND a.work_date BETWEEN {from} AND {to}
                  AND ({employeeId} = 0 OR e.id = {employeeId})
                  AND ({departmentId} = 0 OR e.department_id = {departmentId})
                  AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
                  AND ({weekdaysOnly} = 0 OR (DATEDIFF(day, '19000101', a.work_date) % 7 + 7) % 7 < 5)
                  AND s.start_time < {shift.EndTime} AND s.end_time > {shift.StartTime}
                """).OrderBy(a => a.WorkDate).ThenBy(a => a.EmployeeCode).FirstOrDefaultAsync(ct);
            if (conflict is not null)
            {
                var date = conflict.WorkDate.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
                return Problem(statusCode: StatusCodes.Status409Conflict,
                    detail: $"{conflict.EmployeeCode} đã có ca {conflict.ShiftName} trùng giờ ngày {date}.");
            }

            var address = AuditTrail.ClientAddress(HttpContext);
            // Capture the actual inserted IDs so each assignment gets its own audit entry.
            var counts = await db.Database.SqlQuery<int>($"""
                DECLARE @created TABLE (id bigint NOT NULL PRIMARY KEY);
                ;WITH Dates AS (
                    SELECT CAST({from} AS date) AS WorkDate
                    UNION ALL
                    SELECT DATEADD(day, 1, WorkDate) FROM Dates WHERE WorkDate < {to}
                )
                INSERT INTO dbo.shift_assignments
                    (employee_id, shift_id, work_location_id, work_date, created_user, updated_user)
                OUTPUT INSERTED.id INTO @created (id)
                SELECT e.id, {input.ShiftId}, {input.LocationId}, dates.WorkDate, {scope.Actor}, {scope.Actor}
                FROM dbo.employees AS e
                CROSS JOIN Dates AS dates
                WHERE e.deleted = 0
                  AND ({employeeId} = 0 OR e.id = {employeeId})
                  AND ({departmentId} = 0 OR e.department_id = {departmentId})
                  AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
                  AND ({weekdaysOnly} = 0 OR (DATEDIFF(day, '19000101', dates.WorkDate) % 7 + 7) % 7 < 5);

                INSERT INTO dbo.audit_logs
                    (actor_employee_id, action, table_name, record_id, new_value, ip_address, created_user, updated_user)
                SELECT {scope.Actor}, 'CREATE', 'shift_assignments', a.id,
                       (SELECT a.employee_id, a.shift_id, a.work_location_id, a.work_date
                        FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER),
                       {address}, {scope.Actor}, {scope.Actor}
                FROM @created AS created
                JOIN dbo.shift_assignments AS a ON a.id = created.id;

                SELECT COUNT(*) AS [Value] FROM @created;
                """).ToListAsync(ct);
            var inserted = counts.Single();
            if (inserted == 0)
                return Invalid(nameof(input.EmployeeId), "Không có nhân viên hợp lệ trong phạm vi phân ca.");

            await transaction.CommitAsync(ct);
            return StatusCode(StatusCodes.Status201Created, new ShiftAssignmentSaveResult(inserted));
        }
        catch (SqlException error) when (error.Number is 1205 or 2601 or 2627)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: "Lịch phân ca đang thay đổi hoặc đã có ca trùng. Vui lòng tải lại lịch và thử lại.");
        }
    }

    [Authorize(Policy = WebPermissions.EditAssignments)]
    [HttpPut("{id:long:min(1)}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Update(long id, ShiftAssignmentUpdateInput input, CancellationToken ct)
    {
        var workDate = input.WorkDate.GetValueOrDefault();
        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();

            var employeeId = await LockAssignmentEmployee(id, scope, ct);
            if (employeeId == 0) return AssignmentNotFound();
            if (await HistoryConflict(id, "sửa", ct) is { } historyConflict) return historyConflict;

            var shift = await db.Database.SqlQuery<AssignmentShiftOption>($"""
                SELECT id AS Id, shift_code AS Code, shift_name AS Name, start_time AS StartTime, end_time AS EndTime
                FROM dbo.shifts WHERE id = {input.ShiftId} AND deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (shift is null) return Invalid(nameof(input.ShiftId), "Ca làm việc không còn hiệu lực.");
            if (!await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.work_locations WHERE id = {input.LocationId} AND deleted = 0
                """).AnyAsync(ct))
                return Invalid(nameof(input.LocationId), "Điểm chấm công không còn hiệu lực.");

            var leaveConflict = await FindLeaveConflict(workDate, workDate, employeeId, 0, scope, false, ct);
            if (leaveConflict is not null) return leaveConflict;

            var overlaps = await db.Database.SqlQuery<long>($"""
                SELECT a.id AS [Value]
                FROM dbo.shift_assignments AS a
                JOIN dbo.shifts AS s ON s.id = a.shift_id
                WHERE a.id <> {id} AND a.employee_id = {employeeId}
                  AND a.work_date = {workDate} AND a.deleted = 0
                  AND s.start_time < {shift.EndTime} AND s.end_time > {shift.StartTime}
                """).AnyAsync(ct);
            if (overlaps)
                return Problem(statusCode: StatusCodes.Status409Conflict,
                    detail: "Nhân viên đã có ca khác trùng giờ vào ngày đã chọn.");

            var before = await db.AuditSnapshotAsync(AuditedTable.ShiftAssignments, id, ct);
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.shift_assignments
                SET work_date = {workDate}, shift_id = {input.ShiftId}, work_location_id = {input.LocationId},
                    updated_date = SYSUTCDATETIME(), updated_user = {scope.Actor}
                WHERE id = {id}
                """, ct);
            var after = await db.AuditSnapshotAsync(AuditedTable.ShiftAssignments, id, ct);
            await db.WriteAuditAsync(HttpContext, scope.Actor, "UPDATE", AuditedTable.ShiftAssignments, id, before, after, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number is 1205 or 2601 or 2627)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: "Lịch phân ca vừa thay đổi hoặc có ca trùng. Hãy tải lại và thử lại.");
        }
    }

    [Authorize(Policy = WebPermissions.EditAssignments)]
    [HttpDelete("{id:long:min(1)}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Remove(long id, CancellationToken ct)
    {
        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();

            if (await LockAssignmentEmployee(id, scope, ct) == 0) return AssignmentNotFound();
            if (await HistoryConflict(id, "xóa", ct) is { } historyConflict) return historyConflict;

            var before = await db.AuditSnapshotAsync(AuditedTable.ShiftAssignments, id, ct);
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.shift_assignments
                SET deleted = 1, updated_date = SYSUTCDATETIME(), updated_user = {scope.Actor}
                WHERE id = {id}
                """, ct);
            await db.WriteAuditAsync(HttpContext, scope.Actor, "DELETE", AuditedTable.ShiftAssignments, id, before, null, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number == 1205)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: "Dữ liệu của ca đang thay đổi. Vui lòng thử lại.");
        }
    }

    private async Task<ObjectResult?> FindLeaveConflict(DateOnly from, DateOnly to, long employeeId,
        long departmentId, AssignmentScope scope, bool weekdaysOnly, CancellationToken ct)
    {
        const string sql = $$"""
            ;WITH Dates AS (
                SELECT CAST({0} AS date) AS WorkDate
                UNION ALL
                SELECT DATEADD(day, 1, WorkDate) FROM Dates WHERE WorkDate < {1}
            )
            SELECT TOP (1) dates.WorkDate, e.employee_code AS EmployeeCode, r.request_code AS RequestCode
            FROM Dates AS dates
            JOIN dbo.requests AS r ON dates.WorkDate BETWEEN r.from_date AND r.to_date
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id
            WHERE {{ApprovedLeaveCalendar.ApprovedLeave}} AND e.deleted = 0
              AND ({2} = 0 OR e.id = {2})
              AND ({3} = 0 OR e.department_id = {3})
              AND ({4} = 0 OR e.department_id = {4})
              AND ({5} = 0 OR (DATEDIFF(day, '19000101', dates.WorkDate) % 7 + 7) % 7 < 5)
            ORDER BY dates.WorkDate, e.employee_code, r.id
            """;
        var conflicts = await db.Database.SqlQueryRaw<AssignmentLeaveConflict>(
            sql, from, to, employeeId, departmentId, scope.DepartmentId, weekdaysOnly).ToListAsync(ct);
        if (conflicts.Count == 0) return null;

        var conflict = conflicts[0];
        var date = conflict.WorkDate.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
        return Problem(statusCode: StatusCodes.Status409Conflict,
            detail: $"Không thể lưu phân ca. Nhân viên {conflict.EmployeeCode} có đơn nghỉ phép " +
                $"{conflict.RequestCode} đã duyệt cho ngày {date}.");
    }

    private sealed record AssignmentLeaveConflict(DateOnly WorkDate, string EmployeeCode, string RequestCode);

    // Share the assignment write lock with check-in/out before checking its history.
    private Task<long> LockAssignmentEmployee(long id, AssignmentScope scope, CancellationToken ct) =>
        db.Database.SqlQuery<long>($"""
            SELECT a.employee_id AS [Value]
            FROM dbo.shift_assignments AS a WITH (UPDLOCK, HOLDLOCK)
            JOIN dbo.employees AS e ON e.id = a.employee_id
            WHERE a.id = {id} AND a.deleted = 0
              AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
            """).SingleOrDefaultAsync(ct);

    private ObjectResult AssignmentNotFound() => Problem(statusCode: StatusCodes.Status404NotFound,
        detail: "Không tìm thấy lượt phân ca trong phạm vi của bạn.");

    private async Task<ObjectResult?> HistoryConflict(long id, string action, CancellationToken ct)
    {
        if (await db.Database.SqlQuery<long>($"""
            SELECT id AS [Value] FROM dbo.attendance_logs WHERE shift_assignment_id = {id}
            """).AnyAsync(ct))
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: $"Ca này đã có lượt chấm công nên không thể {action}.");

        if (await db.Database.SqlQuery<long>($"""
            SELECT id AS [Value] FROM dbo.requests WHERE shift_assignment_id = {id} AND deleted = 0
            """).AnyAsync(ct))
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: $"Ca này đang được tham chiếu trong đơn giải trình nên không thể {action}.");

        return null;
    }

    private static bool InScope(AssignmentScope scope, long? departmentId) =>
        departmentId is null || scope.DepartmentId == 0 || scope.DepartmentId == departmentId;

    private ActionResult Invalid(string field, string message)
    {
        ModelState.AddModelError(field, message);
        return ValidationProblem(ModelState);
    }
}

public class ShiftAssignmentRange : IValidatableObject
{
    [Required] public DateOnly? From { get; init; }
    [Required] public DateOnly? To { get; init; }

    public virtual IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (From is DateOnly from && To is DateOnly to && (to < from || to.DayNumber - from.DayNumber >= 31))
            yield return new ValidationResult("Chọn khoảng ngày hợp lệ, tối đa 31 ngày.", [nameof(To)]);
    }
}

public sealed class ShiftAssignmentQuery : ShiftAssignmentRange
{
    [Range(1, int.MaxValue)] public int Page { get; init; } = 1;
    [Range(1, 100)] public int PageSize { get; init; } = 20;
    [StringLength(150)] public string? Keyword { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? DepartmentId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? ShiftId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? LocationId { get; init; }
}

public sealed class ShiftAssignmentInput : ShiftAssignmentRange
{
    [Range(typeof(long), "1", "9223372036854775807")] public long? EmployeeId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? DepartmentId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long ShiftId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long LocationId { get; init; }
    public bool WeekdaysOnly { get; init; }

    public override IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        foreach (var error in base.Validate(validationContext)) yield return error;
        if (EmployeeId.HasValue == DepartmentId.HasValue)
            yield return new ValidationResult("Chọn một nhân viên hoặc một phòng ban.", [nameof(EmployeeId)]);
        if (WeekdaysOnly && From is DateOnly from && To is DateOnly to &&
            from.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday &&
            to.DayNumber - from.DayNumber <= (from.DayOfWeek == DayOfWeek.Saturday ? 1 : 0))
            yield return new ValidationResult("Khoảng ngày không có ngày từ thứ Hai đến thứ Sáu.", [nameof(To)]);
    }
}

public sealed class ShiftAssignmentUpdateInput
{
    [Required] public DateOnly? WorkDate { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long ShiftId { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long LocationId { get; init; }
}

public sealed record ShiftAssignmentItem(long Id, DateOnly WorkDate, string EmployeeCode, string EmployeeName,
    string? DepartmentName, long ShiftId, string ShiftName, TimeOnly StartTime, TimeOnly EndTime, long LocationId, string LocationName);
public sealed record AssignmentShiftOption(long Id, string Code, string Name, TimeOnly StartTime, TimeOnly EndTime);
public sealed record AssignmentEmployeeOption(long Id, string Code, string Name);
public sealed record ShiftAssignmentOptions(IReadOnlyList<EmployeeReferenceOption> Departments,
    IReadOnlyList<AssignmentShiftOption> Shifts, IReadOnlyList<EmployeeReferenceOption> Locations);
public sealed record AssignmentConflict(DateOnly WorkDate, string EmployeeCode, string ShiftName);
public sealed record ShiftAssignmentSaveResult(int Count);
