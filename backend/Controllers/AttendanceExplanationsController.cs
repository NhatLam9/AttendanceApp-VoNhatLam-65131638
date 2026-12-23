using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Text.Json.Serialization;
using AttendanceApp.Data;
using AttendanceApp.Rules;
using AttendanceApp.Reports;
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
    private static readonly TimeSpan VietnamOffset = TimeSpan.FromHours(7);

    [Authorize(Roles = StaffSelfService.Roles)]
    [HttpGet]
    public async Task<ActionResult<WorkConfigurationPage<ExplanationItem>>> Mine(
        [FromQuery] PagedRequestHistoryQuery query, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        return await List(query, employeeId, 0, ct);
    }

    [Authorize(Roles = StaffSelfService.Roles)]
    [HttpGet("{id:long:min(1)}/pdf")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> DownloadPdf(long id, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();

        var request = await db.Database.SqlQuery<ExplanationPdfData>($"""
            SELECT r.request_code AS RequestCode, e.employee_code AS EmployeeCode, e.full_name AS EmployeeName,
                   d.department_name AS DepartmentName, p.position_name AS PositionName,
                   e.phone AS Phone, e.email AS Email, r.from_date AS WorkDate,
                   s.shift_name AS ShiftName, s.start_time AS StartTime, s.end_time AS EndTime,
                   l.location_name AS LocationName, r.explain_check_type AS CheckType,
                   r.explain_check_time_utc AS RequestedUtc, r.explain_out_time_utc AS RequestedOutUtc,
                   r.reason AS Reason, r.status AS Status, r.reject_reason AS RejectReason,
                   r.created_date AS CreatedUtc, t.deduct_leave AS DeductLeave,
                   CAST(CASE WHEN r.explain_evidence_bytes IS NULL THEN 0 ELSE 1 END AS bit) AS HasEvidence,
                   punches.CheckInUtc, punches.CheckOutUtc
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id
            LEFT JOIN dbo.positions AS p ON p.id = e.position_id
            LEFT JOIN dbo.shift_assignments AS a ON a.id = r.shift_assignment_id
            LEFT JOIN dbo.shifts AS s ON s.id = a.shift_id
            LEFT JOIN dbo.work_locations AS l ON l.id = a.work_location_id
            OUTER APPLY (
                SELECT MIN(CASE WHEN x.check_type = 'IN' THEN x.check_time END) AS CheckInUtc,
                       MIN(CASE WHEN x.check_type = 'OUT' THEN x.check_time END) AS CheckOutUtc
                FROM dbo.attendance_logs AS x
                WHERE x.shift_assignment_id = r.shift_assignment_id AND x.employee_id = r.employee_id AND x.deleted = 0
            ) AS punches
            WHERE r.id = {id} AND r.employee_id = {employeeId} AND r.deleted = 0 AND t.type_code = N'EXPLAIN'
              AND r.explain_check_type IS NOT NULL AND r.explain_check_time_utc IS NOT NULL
            """).SingleOrDefaultAsync(ct);

        if (request is null) return MissingRequest();
        return File(RequestTemplatePdf.RenderExplanation(request), "application/pdf", $"don-giai-trinh-{id}.pdf");
    }

    [Authorize(Roles = StaffSelfService.Roles)]
    [HttpPost("{id:long:min(1)}/cancel")]
    public async Task<ActionResult<ExplanationItem>> Cancel(long id, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();

        try
        {
            var owned = Items(employeeId, 0).Where(row => row.Id == id);
            var assignmentId = await owned.Select(row => (long?)row.AssignmentId).SingleOrDefaultAsync(ct);
            if (assignmentId is null) return MissingRequest();

            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            // Take the assignment lock before changing the request, as in approval.
            await LockShift(assignmentId.Value, employeeId, 0, ct);
            var request = await owned.SingleOrDefaultAsync(ct);
            if (request is null) return MissingRequest();
            if (request.Status != "Pending")
                return ConflictDetail("Chỉ có thể hủy đơn giải trình đang chờ duyệt.");

            var before = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            var updated = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.requests
                SET status = 'Cancelled', updated_user = {employeeId}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND employee_id = {employeeId} AND deleted = 0 AND status = 'Pending'
                """, ct);
            if (updated != 1) return Changed();

            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, employeeId, "CANCEL", AuditedTable.Requests, id, before, after, ct);
            await transaction.CommitAsync(ct);
            return AsUtc(request with { Status = "Cancelled" });
        }
        catch (SqlException error) when (error.Number is 1205 or 1222)
        {
            return Changed();
        }
    }

    [Authorize(Roles = StaffSelfService.Roles)]
    [HttpGet("review-notice")]
    public async Task<IActionResult> ReviewNotice(CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        var latest = await db.Database.SqlQuery<long>($"""
            SELECT COALESCE(MAX(id), 0) AS [Value]
            FROM dbo.notifications
            WHERE employee_id = {employeeId} AND ref_type = 'explanation-review' AND deleted = 0
            """).SingleAsync(ct);
        return Ok(new { id = latest });
    }

    [Authorize(Roles = StaffSelfService.Roles)]
    [HttpGet("pending-assignments")]
    public async Task<IActionResult> PendingAssignments(CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        var ids = await db.Database.SqlQuery<long>($"""
            SELECT DISTINCT shift_assignment_id AS [Value] FROM dbo.requests
            WHERE employee_id = {employeeId} AND deleted = 0 AND status = 'Pending'
              AND explain_check_type IS NOT NULL AND shift_assignment_id IS NOT NULL
            """).ToListAsync(ct);
        return Ok(ids);
    }

    [Authorize(Policy = WebPermissions.Explanations)]
    [HttpGet("/api/admin/explanations")]
    public async Task<ActionResult<WorkConfigurationPage<ExplanationItem>>> ReviewList(
        [FromQuery] ReviewRequestQuery query, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null || !scope.AllowsDepartment(query.DepartmentId)) return Forbid();
        return await List(query, 0, query.DepartmentId ?? scope.DepartmentId, ct);
    }

    private async Task<WorkConfigurationPage<ExplanationItem>> List(
        PagedRequestHistoryQuery query, long employeeId, long departmentId, CancellationToken ct)
    {
        var rows = Items(employeeId, departmentId);
        if (query.From is { } from) rows = rows.Where(row => row.WorkDate >= from);
        if (query.To is { } to) rows = rows.Where(row => row.WorkDate <= to);
        if (query.Status is { } status) rows = rows.Where(row => row.Status == status);
        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            rows = employeeId > 0
                ? rows.Where(row => (row.RequestCode.Contains(keyword) ||
                    (row.LegacyRequestCode != null && row.LegacyRequestCode.Contains(keyword))))
                : rows.Where(row => row.EmployeeCode.Contains(keyword) || row.EmployeeName.Contains(keyword)
                    || (row.RequestCode.Contains(keyword) ||
                    (row.LegacyRequestCode != null && row.LegacyRequestCode.Contains(keyword))));
        var total = await rows.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var page = offset >= total ? [] : await rows.OrderByDescending(row => row.Id)
            .Skip((int)offset).Take(query.PageSize).ToListAsync(ct);
        return new WorkConfigurationPage<ExplanationItem>(page.Select(AsUtc).ToList(), query.Page, query.PageSize, total);
    }

    [Authorize(Roles = StaffSelfService.Roles)]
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
            var requestedOut = input.RequestedOutTime is TimeOnly outTime
                ? ToUtc(shift.WorkDate, outTime) : (DateTime?)null;
            var needsIn = shift.CheckInUtc is null || (shift.CheckInStatus == "Late" && !shift.CheckInAdjusted);
            var needsOut = shift.CheckOutUtc is null || (shift.CheckOutStatus == "EarlyLeave" && !shift.CheckOutAdjusted);
            if (needsIn && needsOut && requestedOut is null)
                return ConflictDetail("Hãy gửi giờ vào và giờ ra trong cùng một đơn giải trình.");
            if (ValidateRequestedPunches(shift, input.CheckType, requested, requestedOut) is { } error)
                return ConflictDetail(error);

            var typeId = await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.request_types WHERE type_code = N'EXPLAIN' AND deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (typeId == 0) return ConflictDetail("Loại đơn giải trình EXPLAIN chưa được cấu hình.");

            var pending = await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.requests
                WHERE shift_assignment_id = {input.AssignmentId} AND explain_check_type IS NOT NULL
                  AND status = 'Pending' AND deleted = 0
                """).AnyAsync(ct);
            if (pending) return ConflictDetail("Ca này đã có đơn giải trình đang chờ duyệt.");

            var (code, createdUtc) = await RequestDisplayCodes.CreateAsync(db, "GT", ct);
            var ids = await db.Database.SqlQuery<long>($"""
                INSERT INTO dbo.requests (request_code, employee_id, request_type_id, from_date, to_date,
                    shift_assignment_id, explain_check_type, explain_check_time_utc, explain_out_time_utc,
                    explain_evidence_type, explain_evidence_bytes, reason, created_date, created_user, updated_user)
                OUTPUT INSERTED.id AS [Value]
                VALUES ({code}, {employeeId}, {typeId}, {shift.WorkDate}, {shift.WorkDate}, {input.AssignmentId},
                    {input.CheckType}, {requested}, {requestedOut}, {contentType},
                    {new SqlParameter("@evidence", SqlDbType.VarBinary, -1) { Value = evidence }},
                    {input.Reason.Trim()}, {createdUtc}, {employeeId}, {employeeId})
                """).ToListAsync(ct);
            var id = ids.Single();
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

    [Authorize(Policy = WebPermissions.Explanations)]
    [HttpGet("/api/admin/explanations/{id:long:min(1)}/evidence")]
    public async Task<IActionResult> Evidence(long id, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        var image = await db.Database.SqlQuery<EvidenceRow>($"""
            SELECT r.explain_evidence_type AS ContentType, r.explain_evidence_bytes AS ImageBytes
            FROM dbo.requests AS r
            JOIN dbo.request_types AS t ON t.id = r.request_type_id
            JOIN dbo.employees AS e ON e.id = r.employee_id
            WHERE r.id = {id} AND r.deleted = 0 AND t.type_code = N'EXPLAIN'
              AND r.explain_check_type IS NOT NULL AND r.explain_check_time_utc IS NOT NULL
              AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
            """).SingleOrDefaultAsync(ct);
        if (image is null) return MissingRequest();
        if (image.ContentType is null || image.ImageBytes is null) return Problem(statusCode: 404, detail: "Đơn cũ chưa có ảnh minh chứng.");
        Response.Headers["Cache-Control"] = "private, no-store";
        Response.Headers["X-Content-Type-Options"] = "nosniff";
        return File(image.ImageBytes, image.ContentType);
    }

    private sealed record EvidenceRow(string? ContentType, byte[]? ImageBytes);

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

    [Authorize(Policy = WebPermissions.ReviewExplanations)]
    [HttpPost("/api/admin/explanations/{id:long:min(1)}/approve")]
    public Task<IActionResult> Approve(long id, CancellationToken ct) => Review(id, null, ct);

    [Authorize(Policy = WebPermissions.ReviewExplanations)]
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
            if (request.RequiresHr && !User.IsInRole("HR"))
                return Problem(statusCode: 403, detail: "Đơn của trưởng phòng hoặc giám đốc do HR có quyền xử lý.");
            if (request.Status != "Pending") return Changed();

            var before = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            var status = rejection is null ? "Approved" : "Rejected";
            if (rejection is null)
            {
                if (shift is null || shift.WorkDate != request.WorkDate || shift.EmployeeId != request.EmployeeId ||
                    request.AssignmentId != item.AssignmentId) return MissingShift();

                if (ValidateRequestedPunches(shift, request.CheckType, request.RequestedUtc, request.RequestedOutUtc) is { } error)
                    return ConflictDetail(error);
                if (await ApplyPunch(request, shift, request.CheckType, request.RequestedUtc, scope.Actor, ct) != 1)
                    return Changed();
                if (request.RequestedOutUtc is DateTime outUtc &&
                    await ApplyPunch(request, shift, "OUT", outUtc, scope.Actor, ct) != 1)
                    return Changed();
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

            // Persist the notification in the same transaction as the review and adjustment.
            var notificationBody = rejection is null
                ? "Đơn giải trình chấm công của bạn đã được duyệt."
                : "Đơn giải trình chấm công của bạn đã bị từ chối.";
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO dbo.notifications (employee_id, title, content, ref_type, ref_id, created_user, updated_user)
                VALUES ({request.EmployeeId}, N'Đơn giải trình', {notificationBody}, 'explanation-review', {id}, {scope.Actor}, {scope.Actor})
                """, ct);

            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number is 1205 or 1222 or 2601 or 2627)
        {
            return Changed();
        }
    }

    private async Task<int> ApplyPunch(ExplanationItem request, ExplanationShift shift, string checkType,
        DateTime utc, long actor, CancellationToken ct)
    {
        var local = TimeOnly.FromDateTime(utc + VietnamOffset);
        var (punchStatus, late) = AttendanceRules.Classify(
            checkType == "IN", local, shift.StartTime, shift.EndTime, shift.LateGrace, shift.EarlyGrace);
        var existingId = checkType == "IN" ? shift.CheckInId : shift.CheckOutId;
        if (existingId is long punchId)
        {
            var before = await db.AuditSnapshotAsync(AuditedTable.AttendanceLogs, punchId, ct);
            if (before is null) return 0;
            var expectedStatus = checkType == "IN" ? "Late" : "EarlyLeave";
            var updated = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.attendance_logs
                SET check_time = {utc}, status = {punchStatus}, late_minutes = {late},
                    method = 'EXPLAIN', source_request_id = {request.Id},
                    updated_user = {actor}, updated_date = SYSUTCDATETIME()
                WHERE id = {punchId} AND status = {expectedStatus} AND source_request_id IS NULL AND deleted = 0
                """, ct);
            if (updated != 1) return updated;
            var after = await db.AuditSnapshotAsync(AuditedTable.AttendanceLogs, punchId, ct);
            await db.WriteAuditAsync(HttpContext, actor, "UPDATE", AuditedTable.AttendanceLogs, punchId, before, after, ct);
            return updated;
        }
        return await db.Database.ExecuteSqlAsync($"""
            INSERT INTO dbo.attendance_logs (employee_id, shift_assignment_id, check_type, check_time, method,
                status, late_minutes, source_request_id, created_user, updated_user)
            VALUES ({request.EmployeeId}, {request.AssignmentId}, {checkType}, {utc}, 'EXPLAIN',
                {punchStatus}, {late}, {request.Id}, {actor}, {actor})
            """, ct);
    }

    private static string? ValidateRequestedPunches(ExplanationShift shift, string checkType,
        DateTime requested, DateTime? requestedOut)
    {
        if (requestedOut is not DateTime outUtc) return PunchConflict(shift, checkType, requested);
        if (checkType != "IN" || outUtc <= requested)
            return "Giờ ra phải sau giờ vào.";
        if (PunchConflict(shift with { CheckOutUtc = outUtc }, "IN", requested) is { } firstError)
            return firstError;
        return PunchConflict(shift with { CheckInUtc = requested }, "OUT", outUtc);
    }

    private IQueryable<ExplanationItem> Items(long employeeId, long departmentId)
    {
        const string sql = $$"""
            SELECT r.id AS Id, r.request_code AS RequestCode, r.employee_id AS EmployeeId,
                   CAST(CASE WHEN {{RequestReviewRouting.RequiresHr}} THEN 1 ELSE 0 END AS bit) AS RequiresHr,
                   e.employee_code AS EmployeeCode, e.full_name AS EmployeeName,
                   d.department_name AS DepartmentName, reviewer.full_name AS ReviewerName,
                   r.shift_assignment_id AS AssignmentId, r.from_date AS WorkDate,
                   s.shift_name AS ShiftName, s.start_time AS StartTime, s.end_time AS EndTime,
                   r.explain_check_type AS CheckType, r.explain_check_time_utc AS RequestedUtc,
                   r.explain_out_time_utc AS RequestedOutUtc,
                   r.reason AS Reason, r.status AS Status, r.reject_reason AS RejectReason,
                   ci.check_time AS CheckInUtc, co.check_time AS CheckOutUtc, r.created_date AS CreatedUtc, r.legacy_request_code AS LegacyRequestCode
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
              AND ({0} = 0 OR r.employee_id = {0})
              AND ({1} = 0 OR e.department_id = {1})
            """;
        return db.Database.SqlQueryRaw<ExplanationItem>(sql, employeeId, departmentId);
    }

    private Task<ExplanationShift?> LockShift(long assignmentId, long employeeId, long departmentId, CancellationToken ct)
    {
        const string sql = $$"""
            SELECT a.employee_id AS EmployeeId, a.work_date AS WorkDate, s.start_time AS StartTime, s.end_time AS EndTime,
                   s.late_grace_min AS LateGrace, s.early_leave_grace_min AS EarlyGrace,
                   ci.check_time AS CheckInUtc, co.check_time AS CheckOutUtc,
                   ci.id AS CheckInId, co.id AS CheckOutId,
                   ci.status AS CheckInStatus, co.status AS CheckOutStatus,
                   CAST(CASE WHEN ci.source_request_id IS NULL THEN 0 ELSE 1 END AS bit) AS CheckInAdjusted,
                   CAST(CASE WHEN co.source_request_id IS NULL THEN 0 ELSE 1 END AS bit) AS CheckOutAdjusted,
                   {{ApprovedLeaveCalendar.IsOnLeave}}
            FROM dbo.shift_assignments AS a WITH (UPDLOCK, HOLDLOCK)
            JOIN dbo.shifts AS s ON s.id = a.shift_id
            JOIN dbo.employees AS e ON e.id = a.employee_id
            OUTER APPLY (SELECT TOP (1) l.id, l.check_time, l.status, l.source_request_id FROM dbo.attendance_logs AS l
                         WHERE l.shift_assignment_id = a.id AND l.employee_id = a.employee_id
                           AND l.check_type = 'IN' AND l.deleted = 0 ORDER BY l.check_time, l.id) AS ci
            OUTER APPLY (SELECT TOP (1) l.id, l.check_time, l.status, l.source_request_id FROM dbo.attendance_logs AS l
                         WHERE l.shift_assignment_id = a.id AND l.employee_id = a.employee_id
                           AND l.check_type = 'OUT' AND l.deleted = 0 ORDER BY l.check_time, l.id) AS co
            WHERE a.id = {0} AND a.deleted = 0 AND e.deleted = 0
              AND ({1} = 0 OR a.employee_id = {1}) AND ({2} = 0 OR e.department_id = {2})
            """;
        return db.Database.SqlQueryRaw<ExplanationShift>(sql, assignmentId, employeeId, departmentId).SingleOrDefaultAsync(ct);
    }

    private static ExplanationItem AsUtc(ExplanationItem row) => row with
    {
        CreatedUtc = DateTime.SpecifyKind(row.CreatedUtc, DateTimeKind.Utc),
        RequestedUtc = DateTime.SpecifyKind(row.RequestedUtc, DateTimeKind.Utc),
        RequestedOutUtc = row.RequestedOutUtc is DateTime requestedOut ? DateTime.SpecifyKind(requestedOut, DateTimeKind.Utc) : null,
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
            if (shift.CheckInUtc is not null && (shift.CheckInStatus != "Late" || shift.CheckInAdjusted))
                return "Lượt vào đã hợp lệ hoặc đã được giải trình.";
            if (TimeOnly.FromDateTime(local) >= shift.EndTime || shift.CheckOutUtc < proposedUtc)
                return "Giờ vào phải trước khi ca kết thúc và không được sau giờ ra.";
        }
        else
        {
            if (shift.CheckOutUtc is not null && (shift.CheckOutStatus != "EarlyLeave" || shift.CheckOutAdjusted))
                return "Lượt ra đã hợp lệ hoặc đã được giải trình.";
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
        int LateGrace, int EarlyGrace, DateTime? CheckInUtc, DateTime? CheckOutUtc, bool IsOnLeave,
        string? CheckInStatus, string? CheckOutStatus, bool CheckInAdjusted, bool CheckOutAdjusted,
        long? CheckInId, long? CheckOutId);
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed class ExplanationInput
{
    [Range(typeof(long), "1", "9223372036854775807")] public long AssignmentId { get; init; }
    [Required, AllowedValues("IN", "OUT")] public string CheckType { get; init; } = "";
    [Required] public TimeOnly? RequestedTime { get; init; }
    public TimeOnly? RequestedOutTime { get; init; }
    [Required, StringLength(500)] public string Reason { get; init; } = "";
    [Required, StringLength(2796204)] public string EvidenceBase64 { get; init; } = "";
}

public sealed record ExplanationItem(long Id, string RequestCode, long EmployeeId,
    string EmployeeCode, string EmployeeName, string? DepartmentName, string? ReviewerName, long AssignmentId, DateOnly WorkDate, string? ShiftName,
    TimeOnly? StartTime, TimeOnly? EndTime, string CheckType, DateTime RequestedUtc, DateTime? RequestedOutUtc,
    string Reason, string Status, string? RejectReason, DateTime? CheckInUtc, DateTime? CheckOutUtc, DateTime CreatedUtc, string? LegacyRequestCode, bool RequiresHr);
