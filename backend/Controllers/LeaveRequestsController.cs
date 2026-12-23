using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Text.Json.Serialization;
using AttendanceApp.Data;
using AttendanceApp.Reports;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/requests/leave")]
public sealed class LeaveRequestsController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<IReadOnlyList<EmployeeLeaveRequest>>> List([FromQuery] RequestHistoryQuery query, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();

        var rows = OwnRequests(employeeId);
        if (query.Status is { } status) rows = rows.Where(row => row.Status == status);
        if (query.From is { } from) rows = rows.Where(row => row.ToDate >= from);
        if (query.To is { } to) rows = rows.Where(row => row.FromDate <= to);
        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            rows = rows.Where(row => row.RequestCode.Contains(keyword) ||
                (row.LegacyRequestCode != null && row.LegacyRequestCode.Contains(keyword)));
        return await rows.OrderByDescending(row => row.Id).ToListAsync(ct);
    }

    private IQueryable<EmployeeLeaveRequest> OwnRequests(long employeeId) =>
        db.Database.SqlQuery<EmployeeLeaveRequest>($"""
            SELECT r.id AS Id, r.request_code AS RequestCode, r.from_date AS FromDate, r.to_date AS ToDate,
                   r.leave_days AS LeaveDays, r.reason AS Reason, r.status AS Status, r.reject_reason AS RejectReason,
                   r.legacy_request_code AS LegacyRequestCode
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            WHERE r.employee_id = {employeeId} AND r.deleted = 0 AND t.type_code = N'LEAVE'
            """);

    [HttpPost("{id:long:min(1)}/cancel")]
    public async Task<ActionResult<EmployeeLeaveRequest>> Cancel(long id, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            // Use the same employee-first lock order as submission and administrative review.
            if (!await LockActiveEmployee(employeeId, ct)) return Forbid();

            var request = await OwnRequests(employeeId).SingleOrDefaultAsync(row => row.Id == id, ct);
            if (request is null) return LeaveNotFound();
            if (request.Status != "Pending")
                return ConflictDetail("Chỉ có thể hủy đơn nghỉ phép đang chờ duyệt.");

            var before = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            var updated = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.requests
                SET status = 'Cancelled', updated_user = {employeeId}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND employee_id = {employeeId} AND deleted = 0 AND status = 'Pending'
                """, ct);
            if (updated != 1)
                return ConflictDetail("Trạng thái đơn vừa thay đổi. Vui lòng tải lại danh sách.");

            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, employeeId, "CANCEL", AuditedTable.Requests, id, before, after, ct);
            await transaction.CommitAsync(ct);

            return request with { Status = "Cancelled" };
        }
        catch (SqlException error) when (error.Number is 1205 or 1222)
        {
            return ConflictDetail("Dữ liệu đơn vừa thay đổi. Vui lòng tải lại danh sách và thử lại.");
        }
    }

    [HttpGet("{id:long:min(1)}/pdf")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> DownloadPdf(long id, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();

        var request = await db.Database.SqlQuery<LeaveRequestPdfData>($"""
            SELECT r.request_code AS RequestCode, e.employee_code AS EmployeeCode, e.full_name AS EmployeeName,
                   d.department_name AS DepartmentName,
                   r.from_date AS FromDate, r.to_date AS ToDate, r.leave_days AS LeaveDays,
                   r.reason AS Reason, r.status AS Status, r.reject_reason AS RejectReason,
                   r.created_date AS CreatedUtc, r.approved_date AS ReviewedUtc, reviewer.full_name AS ReviewerName
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id
            LEFT JOIN dbo.employees AS reviewer ON reviewer.id = r.approver_employee_id
            WHERE r.id = {id} AND r.employee_id = {employeeId} AND r.deleted = 0 AND t.type_code = N'LEAVE'
            """).SingleOrDefaultAsync(ct);
        if (request is null) return LeaveNotFound();

        return File(LeaveRequestPdf.Render(request), "application/pdf", $"don-nghi-phep-{id}.pdf");
    }

    [HttpPost]
    [ProducesResponseType(typeof(LeaveRequestCreated), StatusCodes.Status201Created)]
    [ProducesResponseType(StatusCodes.Status409Conflict)]
    public async Task<ActionResult<LeaveRequestCreated>> Create(CreateLeaveRequest input, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();

        var from = input.FromDate!.Value;
        var to = input.ToDate!.Value;
        var reason = input.Reason.Trim();

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);

            // Serialize overlapping submissions for an employee before checking dates and the leave balance.
            if (!await LockActiveEmployee(employeeId, ct)) return Forbid();

            var type = await db.Database.SqlQuery<LeaveType>($"""
                SELECT id AS Id, deduct_leave AS DeductLeave
                FROM dbo.request_types WHERE type_code = N'LEAVE' AND deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (type is null)
                return ConflictDetail("Loại đơn xin nghỉ phép LEAVE chưa được cấu hình hoặc đã ngừng sử dụng.");

            var hasOverlap = await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value]
                FROM dbo.requests
                WHERE employee_id = {employeeId} AND request_type_id = {type.Id} AND deleted = 0
                  AND status IN ('Pending', 'Approved') AND from_date <= {to} AND to_date >= {from}
                """).AnyAsync(ct);
            if (hasOverlap)
                return ConflictDetail("Khoảng ngày đã có đơn nghỉ phép đang chờ duyệt hoặc đã duyệt.");

            var leaveDays = await db.Database.SqlQuery<int>($"""
                SELECT COUNT(DISTINCT a.work_date) AS [Value]
                FROM dbo.shift_assignments AS a
                JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
                JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
                WHERE a.employee_id = {employeeId} AND a.deleted = 0
                  AND a.work_date BETWEEN {from} AND {to}
                """).SingleAsync(ct);
            if (leaveDays == 0)
                return Problem(statusCode: StatusCodes.Status400BadRequest,
                    detail: "Khoảng ngày xin nghỉ chưa có ca làm việc được phân.");

            if (type.DeductLeave)
            {
                var balance = await db.Database.SqlQuery<LeaveBalance>($"""
                    SELECT total_days AS TotalDays, used_days AS UsedDays
                    FROM dbo.leave_balances
                    WHERE employee_id = {employeeId} AND balance_year = {from.Year} AND deleted = 0
                    """).SingleOrDefaultAsync(ct);
                if (balance is null)
                    return ConflictDetail("Bạn chưa được cấp quỹ phép cho năm đã chọn.");

                var yearStart = new DateOnly(from.Year, 1, 1);
                var yearEnd = new DateOnly(from.Year, 12, 31);
                var pendingDays = await db.Database.SqlQuery<decimal>($"""
                    SELECT COALESCE(SUM(leave_days), 0) AS [Value]
                    FROM dbo.requests
                    WHERE employee_id = {employeeId} AND request_type_id = {type.Id} AND deleted = 0
                      AND status = 'Pending' AND from_date BETWEEN {yearStart} AND {yearEnd}
                    """).SingleAsync(ct);
                if (leaveDays > balance.TotalDays - balance.UsedDays - pendingDays)
                    return ConflictDetail("Quỹ phép còn khả dụng không đủ sau khi tính các đơn đang chờ duyệt.");
            }

            var (requestCode, createdUtc) = await RequestDisplayCodes.CreateAsync(db, "NP", ct);
            var ids = await db.Database.SqlQuery<long>($"""
                INSERT INTO dbo.requests
                    (request_code, employee_id, request_type_id, from_date, to_date, leave_days, reason,
                     status, created_date, created_user, updated_user)
                OUTPUT INSERTED.id AS [Value]
                VALUES ({requestCode}, {employeeId}, {type.Id}, {from}, {to}, {leaveDays}, {reason},
                        'Pending', {createdUtc}, {employeeId}, {employeeId})
                """).ToListAsync(ct);

            var id = ids.Single();
            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, employeeId, "CREATE", AuditedTable.Requests, id, null, after, ct);
            await transaction.CommitAsync(ct);

            return StatusCode(StatusCodes.Status201Created,
                new LeaveRequestCreated(id, requestCode, from, to, leaveDays, "Pending"));
        }
        catch (SqlException error) when (error.Number is 1205 or 2601 or 2627)
        {
            return ConflictDetail("Dữ liệu đơn nghỉ phép vừa thay đổi. Vui lòng kiểm tra lại và thử lại nếu cần.");
        }
    }

    private Task<bool> LockActiveEmployee(long employeeId, CancellationToken ct) =>
        db.Database.SqlQuery<long>($"""
            SELECT e.id AS [Value]
            FROM dbo.employees AS e WITH (UPDLOCK, HOLDLOCK)
            JOIN dbo.roles AS r ON r.id = e.role_id AND r.deleted = 0
            WHERE e.id = {employeeId} AND e.deleted = 0 AND e.is_locked = 0 AND r.role_code IN (N'EMPLOYEE', N'MANAGER', N'HR')
            """).AnyAsync(ct);

    private ObjectResult LeaveNotFound() =>
        Problem(statusCode: 404, detail: "Không tìm thấy đơn nghỉ phép.");

    private ObjectResult ConflictDetail(string detail) =>
        Problem(statusCode: StatusCodes.Status409Conflict, detail: detail);

    private sealed record LeaveType(long Id, bool DeductLeave);
    private sealed record LeaveBalance(decimal TotalDays, decimal UsedDays);
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed class CreateLeaveRequest : IValidatableObject
{
    [Required] public DateOnly? FromDate { get; init; }
    [Required] public DateOnly? ToDate { get; init; }
    [Required, StringLength(500)] public string Reason { get; init; } = "";

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (FromDate is not DateOnly from || ToDate is not DateOnly to) yield break;
        if (to < from)
            yield return new ValidationResult("Ngày kết thúc phải từ ngày bắt đầu trở đi.", [nameof(ToDate)]);
        else if (from.Year != to.Year)
            yield return new ValidationResult("Hãy tách đơn nghỉ phép nếu khoảng ngày qua hai năm.", [nameof(ToDate)]);
    }
}

public sealed record LeaveRequestCreated(long Id, string RequestCode, DateOnly FromDate, DateOnly ToDate,
    int LeaveDays, string Status);

public sealed record EmployeeLeaveRequest(long Id, string RequestCode, DateOnly FromDate, DateOnly ToDate,
    decimal LeaveDays, string Reason, string Status, string? RejectReason, string? LegacyRequestCode = null);
