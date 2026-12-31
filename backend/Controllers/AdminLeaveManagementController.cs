using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Text.Json;
using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Policy = WebPermissions.ManageLeave)]
[Route("api/admin/leave-management")]
public sealed class AdminLeaveManagementController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet("employees")]
    public async Task<ActionResult<IReadOnlyList<EmployeeChoice>>> Employees(
        [FromQuery, StringLength(150)] string? keyword, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        var search = keyword?.Trim() ?? "";
        return await db.Database.SqlQuery<EmployeeChoice>($"""
            SELECT e.id AS Id, e.employee_code AS Code, e.full_name AS Name
            FROM dbo.employees AS e JOIN dbo.roles AS role ON role.id = e.role_id AND role.deleted = 0
            WHERE e.deleted = 0 AND e.is_locked = 0 AND role.role_code IN ('EMPLOYEE', 'MANAGER', 'HR')
              AND ({scope.DepartmentId} = 0 OR e.department_id = {scope.DepartmentId})
            """).Where(e => e.Code.Contains(search) || e.Name.Contains(search))
            .OrderBy(e => e.Code).ThenBy(e => e.Id).Take(40).ToListAsync(ct);
    }

    [HttpGet("{employeeId:long:min(1)}/quota")]
    public async Task<IActionResult> Quota(
        long employeeId, [FromQuery, Range(1, 9999)] int year, CancellationToken ct)
    {
        var scope = await AssignmentScope.ResolveAsync(db, User, ct);
        if (scope is null) return Forbid();
        if (await FindEmployee(employeeId, scope, false, ct) is null) return NotFound();
        var ledger = await LeaveQuotaLedger.LoadAsync(db, employeeId, year, ct);
        return Ok(new { year, allocated = ledger is not null,
            grants = ledger?.Grants ?? new decimal[LeaveQuotaLedger.MonthsInYear] });
    }

    [HttpPut("{employeeId:long:min(1)}/quota")]
    public async Task<IActionResult> SetQuota(long employeeId, MonthlyLeaveGrant input, CancellationToken ct)
    {
        if (decimal.Round(input.Days, 1) != input.Days)
            return Problem(statusCode: 400, detail: "Số ngày cấp chỉ có tối đa một chữ số thập phân.");
        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();
            if (await FindEmployee(employeeId, scope, true, ct) is null) return NotFound();

            var ledger = await LeaveQuotaLedger.LoadAsync(db, employeeId, input.Year, ct);
            var grants = ledger is null ? new decimal[LeaveQuotaLedger.MonthsInYear] : (decimal[])ledger.Grants.Clone();
            grants[input.Month - 1] = input.Days;
            if (ledger is not null && (ledger with { Grants = grants }).AvailableFrom(1) < 0)
                return LeaveConflict("Không thể giảm quỹ dưới số ngày đã dùng hoặc đang chờ duyệt.");

            var total = grants.Sum();
            var json = JsonSerializer.Serialize(grants);
            long id;
            var before = ledger is null ? null : await db.AuditSnapshotAsync(AuditedTable.LeaveBalances, ledger.Id, ct);
            if (ledger is null)
            {
                var ids = await db.Database.SqlQuery<long>($"""
                    INSERT dbo.leave_balances
                        (employee_id, balance_year, total_days, monthly_grants, created_user, updated_user)
                    OUTPUT INSERTED.id AS [Value]
                    VALUES ({employeeId}, {input.Year}, {total}, {json}, {scope.Actor}, {scope.Actor})
                    """).ToListAsync(ct);
                id = ids.Single();
            }
            else
            {
                id = ledger.Id;
                await db.Database.ExecuteSqlAsync($"""
                    UPDATE dbo.leave_balances
                    SET monthly_grants = {json}, total_days = {total},
                        updated_user = {scope.Actor}, updated_date = SYSUTCDATETIME()
                    WHERE id = {id}
                    """, ct);
            }
            var after = await db.AuditSnapshotAsync(AuditedTable.LeaveBalances, id, ct);
            await db.WriteAuditAsync(HttpContext, scope.Actor, ledger is null ? "CREATE" : "UPDATE",
                AuditedTable.LeaveBalances, id, before, after, ct);
            await tx.CommitAsync(ct);
            return Ok(new { input.Year, allocated = true, grants });
        }
        catch (SqlException error) when (error.Number is 1205 or 1222 or 2601 or 2627)
        {
            return LeaveConflict("Quỹ phép đang thay đổi. Hãy thử lại.");
        }
    }

    [HttpPost("{employeeId:long:min(1)}/approved-leave")]
    public async Task<IActionResult> ApproveDirectly(long employeeId, CreateLeaveRequest input, CancellationToken ct)
    {
        var from = input.FromDate!.Value;
        var to = input.ToDate!.Value;
        try
        {
            await using var tx = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var scope = await AssignmentScope.ResolveAsync(db, User, ct);
            if (scope is null) return Forbid();
            var employee = await FindEmployee(employeeId, scope, true, ct);
            if (employee is null) return NotFound();
            if (scope.Actor == employeeId) return LeaveConflict("Bạn không thể tự duyệt nghỉ phép.");
            if (employee.RequiresHr && !User.IsInRole("HR"))
                return Problem(statusCode: 403, detail: "Nghỉ phép của trưởng phòng hoặc giám đốc do HR xử lý.");

            var type = await LeaveScheduling.FindTypeAsync(db, ct);
            if (type is null) return LeaveConflict("Loại đơn xin nghỉ phép chưa được cấu hình.");
            if (await LeaveScheduling.HasOverlapAsync(db, employeeId, type.Id, from, to, ct))
                return LeaveConflict("Khoảng nghỉ trùng với đơn đang chờ hoặc đã duyệt.");
            if (await LeaveScheduling.HasPunchesAsync(db, employeeId, from, to, ct))
                return LeaveConflict("Khoảng nghỉ đã có chấm công. Hãy đối chiếu dữ liệu trước.");

            var days = await LeaveScheduling.CountDaysAsync(db, employeeId, from, to, ct);
            if (days == 0) return LeaveConflict("Khoảng nghỉ chưa có ngày làm việc đã phân ca.");
            if (type.DeductLeave)
            {
                var ledger = await LeaveQuotaLedger.LoadAsync(db, employeeId, from.Year, ct);
                if (ledger is null || ledger.AvailableFrom(from.Month) < days)
                    return LeaveConflict("Quỹ phép có thể đăng ký từ tháng bắt đầu nghỉ không đủ.");
                var changed = await db.Database.ExecuteSqlAsync($"""
                    UPDATE dbo.leave_balances SET used_days = used_days + {days},
                        updated_user = {scope.Actor}, updated_date = SYSUTCDATETIME()
                    WHERE id = {ledger.Id} AND total_days - used_days >= {days}
                    """, ct);
                if (changed != 1) return LeaveConflict("Quỹ phép không còn đủ.");
            }

            var (code, createdUtc) = await RequestDisplayCodes.CreateAsync(db, "NP", ct);
            var reason = input.Reason.Trim();
            var ids = await db.Database.SqlQuery<long>($"""
                INSERT dbo.requests (request_code, employee_id, request_type_id, from_date, to_date,
                    leave_days, reason, status, approver_employee_id, approved_date, created_date, created_user, updated_user)
                OUTPUT INSERTED.id AS [Value]
                VALUES ({code}, {employeeId}, {type.Id}, {from}, {to}, {days}, {reason}, 'Approved',
                    {scope.Actor}, {createdUtc}, {createdUtc}, {scope.Actor}, {scope.Actor})
                """).ToListAsync(ct);
            var id = ids.Single();
            var after = await db.AuditSnapshotAsync(AuditedTable.Requests, id, ct);
            await db.WriteAuditAsync(HttpContext, scope.Actor, "APPROVE", AuditedTable.Requests, id, null, after, ct);
            await db.Database.ExecuteSqlAsync($"""
                INSERT dbo.notifications (employee_id, title, content, ref_type, ref_id, created_user, updated_user)
                VALUES ({employeeId}, N'Đơn nghỉ phép', N'Đơn nghỉ phép của bạn đã được duyệt.',
                        'leave-review', {id}, {scope.Actor}, {scope.Actor}),
                       ({employeeId}, N'Kết quả đơn nghỉ phép',
                        CONCAT(N'Đơn nghỉ phép của bạn đã được duyệt. Mã đơn: ', {code}, N'.'),
                        'leave-review-email', {id}, {scope.Actor}, {scope.Actor})
                """, ct);
            await tx.CommitAsync(ct);
            return StatusCode(201, new { requestCode = code, leaveDays = days });
        }
        catch (SqlException error) when (error.Number is 1205 or 1222 or 2601 or 2627)
        {
            return LeaveConflict("Dữ liệu nghỉ phép đang thay đổi. Hãy thử lại.");
        }
    }

    private Task<EligibleEmployee?> FindEmployee(long id, AssignmentScope scope, bool takeLock, CancellationToken ct)
    {
        var lockHint = takeLock ? "WITH (UPDLOCK, HOLDLOCK)" : "";
        var sql = $$"""
            SELECT CAST(CASE WHEN {{RequestReviewRouting.RequiresHr}} THEN 1 ELSE 0 END AS bit) AS RequiresHr
            FROM dbo.employees AS e {{lockHint}}
            JOIN dbo.roles AS role ON role.id = e.role_id AND role.deleted = 0
            WHERE e.id = {0} AND e.deleted = 0 AND e.is_locked = 0 AND role.role_code IN ('EMPLOYEE', 'MANAGER', 'HR')
              AND ({1} = 0 OR e.department_id = {1})
            """;
        return db.Database.SqlQueryRaw<EligibleEmployee>(sql, id, scope.DepartmentId).SingleOrDefaultAsync(ct);
    }

    private ObjectResult LeaveConflict(string detail) => Problem(statusCode: 409, detail: detail);

    public sealed record EmployeeChoice(long Id, string Code, string Name);
    private sealed record EligibleEmployee(bool RequiresHr);
}

public sealed class MonthlyLeaveGrant
{
    [Range(1, 9999)] public int Year { get; init; }
    [Range(1, 12)] public int Month { get; init; }
    [Required, Range(typeof(decimal), "0", "366")] public decimal? GrantedDays { get; init; }
    public decimal Days => GrantedDays.GetValueOrDefault();
}
