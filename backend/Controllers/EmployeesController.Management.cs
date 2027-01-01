using System.Data;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

public sealed partial class EmployeesController
{
    [HttpGet("{id:long}")]
    public async Task<ActionResult<ManagedEmployee>> Get(long id, CancellationToken ct)
    {
        var employee = await FindEmployee(id, ct);
        return employee is null ? NotFound() : employee;
    }

    [HttpPut("{id:long}")]
    public Task<IActionResult> Update(long id, EmployeeProfileRequest request, CancellationToken ct) =>
        Manage(id, async (employee, actorId) =>
        {
            if (id == actorId && request.RoleId != employee.RoleId)
            {
                return AccountConflict("Bạn không thể thay đổi vai trò của chính mình.");
            }

            var (_, positionId) = await ValidateReferences(request, ct);
            if (!ModelState.IsValid)
            {
                return ValidationProblem(ModelState);
            }

            var fullName = request.FullName.Trim();
            var email = OptionalText(request.Email);
            var phone = OptionalText(request.Phone);
            var before = await db.AuditSnapshotAsync(AuditedTable.Employees, id, ct);
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.employees
                SET full_name = {fullName}, email = {email}, phone = {phone},
                    department_id = {request.DepartmentId}, position_id = {positionId},
                    role_id = {request.RoleId},
                    password_reset_hash = CASE WHEN ISNULL(email, N'') <> ISNULL({email}, N'') THEN NULL ELSE password_reset_hash END,
                    password_reset_expires_date = CASE WHEN ISNULL(email, N'') <> ISNULL({email}, N'') THEN NULL ELSE password_reset_expires_date END,
                    updated_user = {actorId}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND deleted = 0
                """, ct);

            if (request.RoleId != employee.RoleId)
            {
                await RevokeSessions(id, actorId, ct);
            }

            var after = await db.AuditSnapshotAsync(AuditedTable.Employees, id, ct);
            await db.WriteAuditAsync(HttpContext, actorId, "UPDATE", AuditedTable.Employees, id, before, after, ct);
            return NoContent();
        }, ct);

    [HttpPatch("{id:long}/lock")]
    public Task<IActionResult> SetLock(long id, EmployeeLockRequest request, CancellationToken ct) =>
        Manage(id, async (employee, actorId) =>
        {
            var locked = request.IsLocked.GetValueOrDefault();
            if (locked && id == actorId)
            {
                return AccountConflict("Bạn không thể khóa tài khoản đang sử dụng.");
            }

            if (locked == employee.IsLocked)
            {
                return NoContent();
            }

            var before = await db.AuditSnapshotAsync(AuditedTable.Employees, id, ct);
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.employees
                SET is_locked = {locked}, password_reset_hash = NULL, password_reset_expires_date = NULL,
                    updated_user = {actorId}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND deleted = 0
                """, ct);

            if (locked)
            {
                await RevokeSessions(id, actorId, ct);
            }

            var after = await db.AuditSnapshotAsync(AuditedTable.Employees, id, ct);
            await db.WriteAuditAsync(HttpContext, actorId, locked ? "LOCK" : "UNLOCK", AuditedTable.Employees, id, before, after, ct);
            return NoContent();
        }, ct);

    [HttpPut("{id:long}/password")]
    public Task<IActionResult> ResetPassword(long id, EmployeePasswordRequest request, CancellationToken ct) =>
        Manage(id, async (employee, actorId) =>
        {
            var hash = new PasswordHasher<string>().HashPassword(employee.Username, request.Password);
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.employees
                SET password_hash = {hash}, password_reset_hash = NULL, password_reset_expires_date = NULL,
                    updated_user = {actorId}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND deleted = 0
                """, ct);
            await RevokeSessions(id, actorId, ct);
            await db.WriteAuditAsync(HttpContext, actorId, "RESET_PASSWORD", AuditedTable.Employees, id, null, null, ct);
            return NoContent();
        }, ct);

    [HttpDelete("{id:long}")]
    public Task<IActionResult> Remove(long id, CancellationToken ct) =>
        Manage(id, async (_, actorId) =>
        {
            if (id == actorId)
            {
                return AccountConflict("Bạn không thể xóa tài khoản đang sử dụng.");
            }

            var before = await db.AuditSnapshotAsync(AuditedTable.Employees, id, ct);
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.employees
                SET deleted = 1, updated_user = {actorId}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND deleted = 0
                """, ct);
            await RevokeSessions(id, actorId, ct);
            await db.WriteAuditAsync(HttpContext, actorId, "DELETE", AuditedTable.Employees, id, before, null, ct);
            return NoContent();
        }, ct);

    private async Task<IActionResult> Manage(
        long id, Func<ManagedEmployee, long, Task<IActionResult>> change, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actorId) || actorId <= 0)
        {
            return Forbid();
        }

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            if (!await IsActiveAdmin(actorId, ct))
            {
                return Forbid();
            }

            var employee = await FindEmployee(id, ct);
            if (employee is null)
            {
                return NotFound();
            }

            var result = await change(employee, actorId);
            if (result is NoContentResult)
            {
                await transaction.CommitAsync(ct);
            }

            return result;
        }
        catch (SqlException error) when (error.Number == 1205)
        {
            return AccountConflict("Hồ sơ đang được cập nhật. Vui lòng thử lại.");
        }
    }

    private Task<ManagedEmployee?> FindEmployee(long id, CancellationToken ct) =>
        db.Database.SqlQuery<ManagedEmployee>($"""
            SELECT id AS Id, employee_code AS EmployeeCode, username AS Username, full_name AS FullName,
                   email AS Email, phone AS Phone, department_id AS DepartmentId,
                   position_id AS PositionId, role_id AS RoleId, is_locked AS IsLocked
            FROM dbo.employees
            WHERE id = {id} AND deleted = 0
            """).SingleOrDefaultAsync(ct);

    private Task<bool> IsActiveAdmin(long actorId, CancellationToken ct) =>
        db.Database.SqlQuery<long>($"""
            SELECT e.id AS [Value]
            FROM dbo.employees AS e
            JOIN dbo.roles AS r ON r.id = e.role_id
            WHERE e.id = {actorId} AND e.deleted = 0 AND e.is_locked = 0
              AND r.role_code = N'ADMIN' AND r.deleted = 0
            """).AnyAsync(ct);

    private async Task<(string? RoleCode, long? PositionId)> ValidateReferences(
        EmployeeProfileRequest request, CancellationToken ct)
    {
        var roleCode = await db.Database.SqlQuery<string>($"""
            SELECT role_code AS [Value] FROM dbo.roles WHERE id = {request.RoleId} AND deleted = 0
            """).SingleOrDefaultAsync(ct);
        if (roleCode is null)
        {
            ModelState.AddModelError(nameof(request.RoleId), "Vai trò không còn hiệu lực.");
        }

        if (request.DepartmentId is long departmentId &&
            !await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.departments WHERE id = {departmentId} AND deleted = 0
                """).AnyAsync(ct))
        {
            ModelState.AddModelError(nameof(request.DepartmentId), "Phòng ban không còn hiệu lực.");
        }

        var positionId = request.PositionId;
        if (RequiredEmployeePosition.ForRole(roleCode) is { } required)
        {
            var requiredId = await db.Database.SqlQuery<long?>($"""
                SELECT id AS [Value] FROM dbo.positions WHERE position_code = {required.Code} AND deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (requiredId is null)
            {
                ModelState.AddModelError(nameof(request.PositionId),
                    $"Danh mục thiếu chức vụ {required.Name} (mã {required.Code}).");
            }
            else if (positionId is not null && positionId != requiredId)
            {
                ModelState.AddModelError(nameof(request.PositionId),
                    $"Vai trò đã chọn yêu cầu chức vụ {required.Name}.");
            }
            positionId = requiredId;
        }
        else if (positionId is long selectedId &&
            !await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.positions WHERE id = {selectedId} AND deleted = 0
                """).AnyAsync(ct))
        {
            ModelState.AddModelError(nameof(request.PositionId), "Chức vụ không còn hiệu lực.");
        }

        return (roleCode, positionId);
    }

    private Task<int> RevokeSessions(long id, long actorId, CancellationToken ct) =>
        db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.refresh_tokens
            SET revoked_date = SYSUTCDATETIME(), updated_user = {actorId}, updated_date = SYSUTCDATETIME()
            WHERE employee_id = {id} AND deleted = 0 AND revoked_date IS NULL
            """, ct);

    private ObjectResult AccountConflict(string detail) =>
        Problem(statusCode: StatusCodes.Status409Conflict, detail: detail);

    private static string? OptionalText(string? value) =>
        value?.Trim() is { Length: > 0 } text ? text : null;
}

public sealed record ManagedEmployee(long Id, string EmployeeCode, string Username, string FullName,
    string? Email, string? Phone, long? DepartmentId, long? PositionId, long RoleId, bool IsLocked);
