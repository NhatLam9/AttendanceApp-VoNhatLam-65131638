using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Data;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Policy = WebPermissions.Leave)]
[Route("api/admin/leave-requests")]
public sealed class AdminLeaveRequestsController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<WorkConfigurationPage<AdminLeaveRequest>>> List(
        [FromQuery] ReviewRequestQuery query, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null || !scope.AllowsDepartment(query.DepartmentId)) return Forbid();
        var departmentId = query.DepartmentId ?? scope.DepartmentId;

        const string listSql = $$"""
            SELECT r.id AS Id, r.request_code AS RequestCode, r.employee_id AS EmployeeId,
                   CAST(CASE WHEN {{RequestReviewRouting.RequiresHr}} THEN 1 ELSE 0 END AS bit) AS RequiresHr, e.employee_code AS EmployeeCode,
                   e.full_name AS EmployeeName, d.department_name AS DepartmentName,
                   r.from_date AS FromDate, r.to_date AS ToDate, r.leave_days AS LeaveDays,
                   r.reason AS Reason, r.status AS Status, r.reject_reason AS RejectReason, r.created_date AS CreatedUtc, r.legacy_request_code AS LegacyRequestCode,
                   reviewer.full_name AS ReviewerName
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id
            LEFT JOIN dbo.employees AS reviewer ON reviewer.id = r.approver_employee_id
            WHERE r.deleted = 0 AND t.type_code = N'LEAVE'
              AND ({0} = 0 OR e.department_id = {0})
            """;
        var rows = db.Database.SqlQueryRaw<AdminLeaveRequest>(listSql, departmentId);

        if (query.From is { } from) rows = rows.Where(row => row.ToDate >= from);
        if (query.To is { } to) rows = rows.Where(row => row.FromDate <= to);
        if (query.Status is { } status)
            rows = rows.Where(row => row.Status == status);
        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            rows = rows.Where(row => row.EmployeeCode.Contains(keyword) || row.EmployeeName.Contains(keyword)
                || row.RequestCode.Contains(keyword)
                || (row.LegacyRequestCode != null && row.LegacyRequestCode.Contains(keyword)));

        var total = await rows.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var items = offset >= total ? [] : await rows.OrderByDescending(row => row.Id)
            .Skip((int)offset).Take(query.PageSize).ToListAsync(ct);

        return new WorkConfigurationPage<AdminLeaveRequest>(items.Select(row => row with
        {
            CreatedUtc = DateTime.SpecifyKind(row.CreatedUtc, DateTimeKind.Utc)
        }).ToList(), query.Page, query.PageSize, total);
    }

    [Authorize(Policy = WebPermissions.ReviewLeave)]
    [HttpPost("{id:long:min(1)}/approve")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public Task<IActionResult> Approve(long id, CancellationToken ct) => Review(id, null, ct);

    [Authorize(Policy = WebPermissions.ReviewLeave)]
    [HttpPost("{id:long:min(1)}/reject")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public Task<IActionResult> Reject(long id, RejectLeaveRequest input, CancellationToken ct) =>
        Review(id, input.Reason.Trim(), ct);

    private async Task<IActionResult> Review(long id, string? rejectReason, CancellationToken ct)
    {
        try
        {
            // Find the employee before taking request locks. Submission and review lock the employee first.
            var employeeId = await db.Database.SqlQuery<long>($"""
                SELECT employee_id AS [Value] FROM dbo.requests WHERE id = {id} AND deleted = 0
                """).SingleOrDefaultAsync(ct);

            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();

            var inScope = await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.employees WITH (UPDLOCK, HOLDLOCK)
                WHERE id = {employeeId} AND deleted = 0 AND ({scope.DepartmentId} = 0 OR department_id = {scope.DepartmentId})
                """).AnyAsync(ct);
            if (!inScope) return RequestNotFound();

            const string targetSql = $$"""
                SELECT r.request_code AS RequestCode, r.status AS Status, r.from_date AS FromDate, r.to_date AS ToDate,
                       r.leave_days AS LeaveDays, t.deduct_leave AS DeductLeave,
                       CAST(CASE WHEN {{RequestReviewRouting.RequiresHr}} THEN 1 ELSE 0 END AS bit) AS RequiresHr
                FROM dbo.requests AS r WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.request_types AS t ON t.id = r.request_type_id
                JOIN dbo.employees AS e ON e.id = r.employee_id
                WHERE r.id = {0} AND r.deleted = 0 AND r.employee_id = {1}
                  AND t.type_code = N'LEAVE'
                """;
            var request = await db.Database.SqlQueryRaw<ReviewTarget>(targetSql, id, employeeId).SingleOrDefaultAsync(ct);
            if (request is null) return RequestNotFound();
            if (scope.Actor == employeeId)
                return ReviewConflict("Bạn không thể xử lý đơn nghỉ phép của chính mình.");
            if (request.RequiresHr && !User.IsInRole("HR"))
                return Problem(statusCode: 403, detail: "Đơn của trưởng phòng hoặc giám đốc do HR có quyền xử lý.");
            if (request.Status != "Pending")
                return ReviewConflict("Đơn đã được xử lý. Vui lòng tải lại danh sách.");

            var approved = rejectReason is null;
            if (approved)
            {
                if (request.FromDate.Year != request.ToDate.Year || request.LeaveDays <= 0)
                    return ReviewConflict("Ngày nghỉ hoặc số ngày phép của đơn không hợp lệ.");

                var overlap = await db.Database.SqlQuery<long>($"""
                    SELECT r.id AS [Value]
                    FROM dbo.requests AS r
                    JOIN dbo.request_types AS t ON t.id = r.request_type_id
                    WHERE r.employee_id = {employeeId} AND r.deleted = 0 AND r.status = 'Approved'
                      AND t.type_code = N'LEAVE' AND r.from_date <= {request.ToDate} AND r.to_date >= {request.FromDate}
                    """).AnyAsync(ct);
                if (overlap)
                    return ReviewConflict("Khoảng ngày đã có đơn nghỉ phép khác được duyệt.");

                var hasPunches = await db.Database.SqlQuery<long>($"""
                    SELECT al.id AS [Value]
                    FROM dbo.attendance_logs AS al
                    LEFT JOIN dbo.shift_assignments AS a ON a.id = al.shift_assignment_id
                    WHERE al.employee_id = {employeeId} AND al.deleted = 0
                      AND COALESCE(a.work_date, CAST(DATEADD(HOUR, 7, al.check_time) AS date))
                          BETWEEN {request.FromDate} AND {request.ToDate}
                    """).AnyAsync(ct);
                if (hasPunches)
                    return ReviewConflict("Khoảng nghỉ đã có lượt chấm công. Hãy đối chiếu dữ liệu trước khi duyệt.");

                if (request.DeductLeave)
                {
                    var ledger = await LeaveQuotaLedger.LoadAsync(db, employeeId, request.FromDate.Year, ct);
                    if (ledger is null || ledger.AvailableFrom(request.FromDate.Month) < 0)
                        return ReviewConflict("Quỹ phép có thể đăng ký từ tháng bắt đầu nghỉ không đủ.");

                    var updatedBalance = await db.Database.ExecuteSqlAsync($"""
                        UPDATE dbo.leave_balances
                        SET used_days = used_days + {request.LeaveDays},
                            updated_user = {scope.Actor}, updated_date = SYSUTCDATETIME()
                        WHERE employee_id = {employeeId} AND balance_year = {request.FromDate.Year}
                          AND deleted = 0 AND total_days - used_days >= {request.LeaveDays}
                        """, ct);
                    if (updatedBalance != 1)
                        return ReviewConflict("Nhân viên chưa có quỹ phép hoặc quỹ phép còn lại không đủ.");
                }
            }

            var status = approved ? "Approved" : "Rejected";
            var before = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            var updated = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.requests
                SET status = {status}, approver_employee_id = {scope.Actor}, approved_date = SYSUTCDATETIME(),
                    reject_reason = {rejectReason}, updated_user = {scope.Actor}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND status = 'Pending' AND deleted = 0
                """, ct);
            if (updated != 1)
                return ReviewConflict("Đơn đã được xử lý. Vui lòng tải lại danh sách.");

            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, scope.Actor, approved ? "APPROVE" : "REJECT",
                AuditedTable.Requests, id, before, after, ct);

            var notificationBody = approved ? "Đơn nghỉ phép của bạn đã được duyệt." : "Đơn nghỉ phép của bạn đã bị từ chối.";
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO dbo.notifications (employee_id, title, content, ref_type, ref_id, created_user, updated_user)
                VALUES ({employeeId}, N'Đơn nghỉ phép', {notificationBody}, 'leave-review', {id}, {scope.Actor}, {scope.Actor}),
                       ({employeeId}, N'Kết quả đơn nghỉ phép',
                        CONCAT({notificationBody}, N' Mã đơn: ', {request.RequestCode},
                               N'. Mở ứng dụng Chấm công để xem chi tiết.'),
                        'leave-review-email', {id}, {scope.Actor}, {scope.Actor})
                """, ct);

            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number is 1205 or 1222)
        {
            return ReviewConflict("Dữ liệu đơn vừa thay đổi. Vui lòng tải lại danh sách và thử lại.");
        }
    }

    private ObjectResult RequestNotFound() => Problem(statusCode: StatusCodes.Status404NotFound,
        detail: "Không tìm thấy đơn nghỉ phép trong phạm vi của bạn.");

    private ObjectResult ReviewConflict(string detail) =>
        Problem(statusCode: StatusCodes.Status409Conflict, detail: detail);

    private sealed record ReviewTarget(string RequestCode, string Status, DateOnly FromDate, DateOnly ToDate, decimal LeaveDays, bool DeductLeave, bool RequiresHr);
}

public sealed class RejectLeaveRequest
{
    [Required, StringLength(500, ErrorMessage = "Lý do từ chối tối đa 500 ký tự.")]
    public string Reason { get; init; } = "";
}

public sealed record AdminLeaveRequest(long Id, string RequestCode, string EmployeeCode, string EmployeeName,
    string? DepartmentName, DateOnly FromDate, DateOnly ToDate, decimal LeaveDays, string Reason, string Status,
    string? RejectReason, string? ReviewerName, DateTime CreatedUtc, string? LegacyRequestCode, long EmployeeId, bool RequiresHr);
