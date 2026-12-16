using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Text.Json.Serialization;
using AttendanceApp.Data;
using AttendanceApp.Rules;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize]
[Route("api/me/explanations")]
public sealed class AttendanceExplanationsController(AttendanceDbContext db) : ControllerBase
{
    private const string ReviewRoles = "ADMIN,HR,MANAGER";
    private static readonly TimeSpan VietnamOffset = TimeSpan.FromHours(7);

    [Authorize(Roles = "EMPLOYEE")]
    [HttpGet]
    public async Task<ActionResult<WorkConfigurationPage<ExplanationItem>>> Mine(
        [FromQuery] ExplanationQuery query, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        return await List(query, employeeId, 0, ct);
    }

    [Authorize(Roles = ReviewRoles)]
    [HttpGet("/api/admin/explanations")]
    public async Task<ActionResult<WorkConfigurationPage<ExplanationItem>>> ReviewList(
        [FromQuery] ExplanationQuery query, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        return await List(query, 0, scope.DepartmentId, ct);
    }

    private async Task<WorkConfigurationPage<ExplanationItem>> List(
        ExplanationQuery query, long employeeId, long departmentId, CancellationToken ct)
    {
        var rows = Items(employeeId, departmentId);
        if (query.Status is { } status) rows = rows.Where(row => row.Status == status);
        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            rows = rows.Where(row => row.EmployeeCode.Contains(keyword) || row.EmployeeName.Contains(keyword)
                || row.RequestCode.Contains(keyword));
        var total = await rows.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var page = offset >= total ? [] : await rows.OrderByDescending(row => row.Id)
            .Skip((int)offset).Take(query.PageSize).ToListAsync(ct);
        return new WorkConfigurationPage<ExplanationItem>(page.Select(AsUtc).ToList(), query.Page, query.PageSize, total);
    }

    [Authorize(Roles = "EMPLOYEE")]
    [HttpPost]
    [RequestSizeLimit(3_000_000)]
    public async Task<ActionResult<ExplanationItem>> Create(ExplanationInput input, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        if (!TryEvidence(input.EvidenceBase64, out var evidence, out var contentType))
            return Problem(statusCode: 400, detail: "Ảnh minh chứng bắt buộc: JPG hoặc PNG, tối đa 2 MB.");

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var shift = await LockShift(input.AssignmentId, employeeId, 0, ct);
            if (shift is null) return MissingShift();
            var requested = ToUtc(shift.WorkDate, input.RequestedTime!.Value);
            if (PunchConflict(shift, input.CheckType, requested) is { } error) return ConflictDetail(error);

            var typeId = await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.request_types WHERE type_code = N'EXPLAIN' AND deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (typeId == 0) return ConflictDetail("Loại đơn giải trình EXPLAIN chưa được cấu hình.");

            var pending = await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.requests
                WHERE shift_assignment_id = {input.AssignmentId} AND explain_check_type = {input.CheckType}
                  AND status = 'Pending' AND deleted = 0
                """).AnyAsync(ct);
            if (pending) return ConflictDetail("Lượt chấm công này đã có đơn giải trình đang chờ duyệt.");

            var code = $"GT-{Guid.NewGuid():N}"[..28];
            var ids = await db.Database.SqlQuery<long>($"""
                INSERT INTO dbo.requests (request_code, employee_id, request_type_id, from_date, to_date,
                    shift_assignment_id, explain_check_type, explain_check_time_utc, reason, created_user, updated_user)
                OUTPUT INSERTED.id AS [Value]
                VALUES ({code}, {employeeId}, {typeId}, {shift.WorkDate}, {shift.WorkDate}, {input.AssignmentId},
                    {input.CheckType}, {requested}, {input.Reason.Trim()}, {employeeId}, {employeeId})
                """).ToListAsync(ct);
            var id = ids.Single();
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO dbo.attendance_explanation_evidence (request_id, content_type, image_bytes)
                VALUES ({id}, {contentType}, {evidence})
                """, ct);
            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, employeeId, "CREATE", AuditedTable.Requests, id, null, after, ct);
            var record = await Items(employeeId, 0).SingleAsync(row => row.Id == id, ct);
            await transaction.CommitAsync(ct);
            return StatusCode(StatusCodes.Status201Created, AsUtc(record));
        }
        catch (SqlException error) when (error.Number is 1205 or 1222 or 2601 or 2627)
        {
            return Changed();
        }
    }

    [Authorize(Roles = ReviewRoles)]
    [HttpGet("/api/admin/explanations/{id:long:min(1)}/evidence")]
    public async Task<IActionResult> Evidence(long id, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        if (!await Items(0, scope.DepartmentId).AnyAsync(row => row.Id == id, ct))
            return MissingRequest();
        var image = await db.Database.SqlQuery<EvidenceRow>($"""
            SELECT content_type AS ContentType, image_bytes AS ImageBytes
            FROM dbo.attendance_explanation_evidence WHERE request_id = {id}
            """).SingleOrDefaultAsync(ct);
        if (image is null) return Problem(statusCode: 404, detail: "Đơn cũ chưa có ảnh minh chứng.");
        Response.Headers["Cache-Control"] = "private, no-store";
        Response.Headers["X-Content-Type-Options"] = "nosniff";
        return File(image.ImageBytes, image.ContentType);
    }

    private sealed record EvidenceRow(string ContentType, byte[] ImageBytes);

    private static bool TryEvidence(string? encoded, out byte[] bytes, out string contentType)
    {
        bytes = [];
        contentType = "";
        if (string.IsNullOrWhiteSpace(encoded) || encoded.Length > 2_796_204) return false;
        try { bytes = Convert.FromBase64String(encoded); }
        catch (FormatException) { return false; }
        if (bytes.Length is < 12 or > 2_097_152) return false;
        if (bytes.AsSpan().StartsWith(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 }))
            contentType = "image/png";
        else if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255 &&
                 bytes[^2] == 255 && bytes[^1] == 217)
            contentType = "image/jpeg";
        return contentType.Length != 0;
    }

    [Authorize(Roles = ReviewRoles)]
    [HttpPost("/api/admin/explanations/{id:long:min(1)}/approve")]
    public Task<IActionResult> Approve(long id, CancellationToken ct) => Review(id, null, ct);

    [Authorize(Roles = ReviewRoles)]
    [HttpPost("/api/admin/explanations/{id:long:min(1)}/reject")]
    public Task<IActionResult> Reject(long id, RejectLeaveRequest input, CancellationToken ct) =>
        Review(id, input.Reason.Trim(), ct);

    private async Task<IActionResult> Review(long id, string? rejection, CancellationToken ct)
    {
        try
        {
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();
            var item = await Items(0, scope.DepartmentId).SingleOrDefaultAsync(row => row.Id == id, ct);
            if (item is null) return MissingRequest();

            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();
            var shift = await LockShift(item.AssignmentId, 0, scope.DepartmentId, ct);
            var request = await Items(0, scope.DepartmentId).SingleOrDefaultAsync(row => row.Id == id, ct);
            if (request is null) return MissingRequest();
            if (request.EmployeeId == scope.Actor)
                return ConflictDetail("Bạn không thể tự xử lý đơn giải trình của mình.");
            if (request.Status != "Pending") return Changed();

            var before = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            var status = rejection is null ? "Approved" : "Rejected";
            if (rejection is null)
            {
                if (shift is null || shift.WorkDate != request.WorkDate || shift.EmployeeId != request.EmployeeId ||
                    request.AssignmentId != item.AssignmentId) return MissingShift();

                var utc = request.RequestedUtc;
                if (PunchConflict(shift, request.CheckType, utc) is { } error) return ConflictDetail(error);
                var local = TimeOnly.FromDateTime(utc + VietnamOffset);
                var (punchStatus, late) = AttendanceRules.Classify(
                    request.CheckType == "IN", local, shift.StartTime, shift.EndTime, shift.LateGrace, shift.EarlyGrace);
                await db.Database.ExecuteSqlAsync($"""
                    INSERT INTO dbo.attendance_logs (employee_id, shift_assignment_id, check_type, check_time, method,
                        status, late_minutes, source_request_id, created_user, updated_user)
                    VALUES ({request.EmployeeId}, {request.AssignmentId}, {request.CheckType}, {utc}, 'EXPLAIN',
                        {punchStatus}, {late}, {id}, {scope.Actor}, {scope.Actor})
                    """, ct);
            }

            var updated = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.requests
                SET status = {status}, approver_employee_id = {scope.Actor}, approved_date = SYSUTCDATETIME(),
                    reject_reason = {rejection}, updated_user = {scope.Actor}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND status = 'Pending' AND deleted = 0
                """, ct);
            if (updated != 1) return Changed();

            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, scope.Actor, rejection is null ? "APPROVE" : "REJECT",
                AuditedTable.Requests, id, before, after, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number is 1205 or 1222 or 2601 or 2627)
        {
            return Changed();
        }
    }

    private IQueryable<ExplanationItem> Items(long employeeId, long departmentId) =>
        db.Database.SqlQuery<ExplanationItem>($"""
            SELECT r.id AS Id, r.request_code AS RequestCode, r.employee_id AS EmployeeId,
                   e.employee_code AS EmployeeCode, e.full_name AS EmployeeName,
                   d.department_name AS DepartmentName, reviewer.full_name AS ReviewerName,
                   r.shift_assignment_id AS AssignmentId, r.from_date AS WorkDate,
                   s.shift_name AS ShiftName, s.start_time AS StartTime, s.end_time AS EndTime,
                   r.explain_check_type AS CheckType, r.explain_check_time_utc AS RequestedUtc,
                   r.reason AS Reason, r.status AS Status, r.reject_reason AS RejectReason,
                   ci.check_time AS CheckInUtc, co.check_time AS CheckOutUtc
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id
            LEFT JOIN dbo.employees AS reviewer ON reviewer.id = r.approver_employee_id
            LEFT JOIN dbo.shift_assignments AS a ON a.id = r.shift_assignment_id
            LEFT JOIN dbo.shifts AS s ON s.id = a.shift_id
            OUTER APPLY (SELECT MIN(l.check_time) AS check_time FROM dbo.attendance_logs AS l
                         WHERE l.shift_assignment_id = r.shift_assignment_id AND l.employee_id = r.employee_id
                           AND l.check_type = 'IN' AND l.deleted = 0) AS ci
            OUTER APPLY (SELECT MIN(l.check_time) AS check_time FROM dbo.attendance_logs AS l
                         WHERE l.shift_assignment_id = r.shift_assignment_id AND l.employee_id = r.employee_id
                           AND l.check_type = 'OUT' AND l.deleted = 0) AS co
            WHERE r.deleted = 0 AND t.type_code = N'EXPLAIN'
              AND r.explain_check_type IS NOT NULL AND r.explain_check_time_utc IS NOT NULL
              AND ({employeeId} = 0 OR r.employee_id = {employeeId})
              AND ({departmentId} = 0 OR e.department_id = {departmentId})
            """);

    private Task<ExplanationShift?> LockShift(long assignmentId, long employeeId, long departmentId, CancellationToken ct)
    {
        const string sql = $$"""
            SELECT a.employee_id AS EmployeeId, a.work_date AS WorkDate, s.start_time AS StartTime, s.end_time AS EndTime,
                   s.late_grace_min AS LateGrace, s.early_leave_grace_min AS EarlyGrace,
                   ci.check_time AS CheckInUtc, co.check_time AS CheckOutUtc, {{ApprovedLeaveCalendar.IsOnLeave}}
            FROM dbo.shift_assignments AS a WITH (UPDLOCK, HOLDLOCK)
            JOIN dbo.shifts AS s ON s.id = a.shift_id
            JOIN dbo.employees AS e ON e.id = a.employee_id
            OUTER APPLY (SELECT MIN(l.check_time) AS check_time FROM dbo.attendance_logs AS l
                         WHERE l.shift_assignment_id = a.id AND l.employee_id = a.employee_id
                           AND l.check_type = 'IN' AND l.deleted = 0) AS ci
            OUTER APPLY (SELECT MIN(l.check_time) AS check_time FROM dbo.attendance_logs AS l
                         WHERE l.shift_assignment_id = a.id AND l.employee_id = a.employee_id
                           AND l.check_type = 'OUT' AND l.deleted = 0) AS co
            WHERE a.id = {0} AND a.deleted = 0 AND e.deleted = 0
              AND ({1} = 0 OR a.employee_id = {1}) AND ({2} = 0 OR e.department_id = {2})
            """;
        return db.Database.SqlQueryRaw<ExplanationShift>(sql, assignmentId, employeeId, departmentId).SingleOrDefaultAsync(ct);
    }

    private static ExplanationItem AsUtc(ExplanationItem row) => row with
    {
        RequestedUtc = DateTime.SpecifyKind(row.RequestedUtc, DateTimeKind.Utc),
        CheckInUtc = row.CheckInUtc is DateTime checkIn ? DateTime.SpecifyKind(checkIn, DateTimeKind.Utc) : null,
        CheckOutUtc = row.CheckOutUtc is DateTime checkOut ? DateTime.SpecifyKind(checkOut, DateTimeKind.Utc) : null
    };

    private bool TryEmployee(out long employeeId) =>
        long.TryParse(User.FindFirst("sub")?.Value, out employeeId) && employeeId > 0;

    private static DateTime ToUtc(DateOnly date, TimeOnly time) =>
        new DateTimeOffset(date.ToDateTime(time), VietnamOffset).UtcDateTime;

    private static string? PunchConflict(ExplanationShift shift, string checkType, DateTime proposedUtc)
    {
        var now = DateTime.UtcNow;
        var local = proposedUtc + VietnamOffset;
        if (shift.IsOnLeave) return "Ca này nằm trong đơn nghỉ phép đã duyệt.";
        if (now < ToUtc(shift.WorkDate, shift.EndTime)) return "Chỉ được giải trình khi ca đã kết thúc.";
        if (DateOnly.FromDateTime(local) != shift.WorkDate || proposedUtc > now)
            return "Giờ đề nghị phải thuộc ngày của ca và không được ở tương lai.";

        if (checkType == "IN")
        {
            if (shift.CheckInUtc is not null) return "Ca đã có lượt chấm công vào.";
            if (TimeOnly.FromDateTime(local) >= shift.EndTime || shift.CheckOutUtc < proposedUtc)
                return "Giờ vào phải trước khi ca kết thúc và không được sau giờ ra.";
        }
        else
        {
            if (shift.CheckOutUtc is not null) return "Ca đã có lượt chấm công ra.";
            if (shift.CheckInUtc is null || shift.CheckInUtc > proposedUtc)
                return "Ca phải có giờ vào và giờ ra đề nghị không được trước giờ vào.";
        }
        return null;
    }

    private ObjectResult MissingShift() => Problem(statusCode: 404, detail: "Không tìm thấy ca trong phạm vi của bạn.");
    private ObjectResult MissingRequest() => Problem(statusCode: 404, detail: "Không tìm thấy đơn giải trình trong phạm vi của bạn.");
    private ObjectResult Changed() => ConflictDetail("Đơn hoặc dữ liệu chấm công vừa thay đổi. Vui lòng tải lại danh sách.");
    private ObjectResult ConflictDetail(string detail) => Problem(statusCode: 409, detail: detail);

    private sealed record ExplanationShift(long EmployeeId, DateOnly WorkDate, TimeOnly StartTime, TimeOnly EndTime,
        int LateGrace, int EarlyGrace, DateTime? CheckInUtc, DateTime? CheckOutUtc, bool IsOnLeave);
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed class ExplanationInput
{
    [Range(typeof(long), "1", "9223372036854775807")] public long AssignmentId { get; init; }
    [Required, AllowedValues("IN", "OUT")] public string CheckType { get; init; } = "";
    [Required] public TimeOnly? RequestedTime { get; init; }
    [Required, StringLength(500)] public string Reason { get; init; } = "";
    [Required, StringLength(2796204)] public string EvidenceBase64 { get; init; } = "";
}

public sealed class ExplanationQuery
{
    [Range(1, int.MaxValue)] public int Page { get; init; } = 1;
    [Range(1, 100)] public int PageSize { get; init; } = 20;
    [StringLength(150)] public string? Keyword { get; init; }
    [AllowedValues("Pending", "Approved", "Rejected", "Cancelled", null)] public string? Status { get; init; }
}

public sealed record ExplanationItem(long Id, string RequestCode, long EmployeeId,
    string EmployeeCode, string EmployeeName, string? DepartmentName, string? ReviewerName, long AssignmentId, DateOnly WorkDate, string? ShiftName,
    TimeOnly? StartTime, TimeOnly? EndTime, string CheckType, DateTime RequestedUtc,
    string Reason, string Status, string? RejectReason, DateTime? CheckInUtc, DateTime? CheckOutUtc);
