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
[Authorize(Policy = WebPermissions.ManagePermissions)]
[Route("api/admin/permissions")]
public sealed class WebPermissionsController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> List(CancellationToken ct)
    {
        var roles = await db.Database.SqlQueryRaw<RoleGrants>("""
            SELECT id AS Id, role_code AS Code, role_name AS Name, web_permissions AS GrantsJson
            FROM dbo.roles WHERE deleted = 0 ORDER BY role_code
            """).ToListAsync(ct);
        return Ok(new
        {
            grants = WebPermissions.CatalogEntries,
            roles = roles.Select(role => new
            {
                role.Id, role.Code, role.Name,
                permissions = WebPermissions.Resolve(role.Code, role.GrantsJson),
                editable = role.Code != "ADMIN"
            })
        });
    }

    [HttpPost("roles")]
    public async Task<IActionResult> Create(NewWebRole input, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actor) || actor <= 0) return Forbid();
        var code = input.Code.Trim().ToUpperInvariant();
        var name = input.Name.Trim();
        if (code is "ADMIN" or "HR" or "MANAGER" or "EMPLOYEE")
            return Problem(statusCode: 409, detail: "Mã này dành cho vai trò hệ thống.");

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(ct);
            var ids = await db.Database.SqlQuery<long>($"""
                INSERT dbo.roles (role_code, role_name, web_permissions, created_user, updated_user)
                OUTPUT INSERTED.id AS [Value]
                VALUES ({code}, {name}, N'[]', {actor}, {actor})
                """).ToListAsync(ct);
            var id = ids.Single();
            var after = await db.AuditSnapshotAsync(AuditedTable.Roles, id, ct);
            await db.WriteAuditAsync(HttpContext, actor, "CREATE", AuditedTable.Roles, id, null, after, ct);
            await transaction.CommitAsync(ct);
            return StatusCode(201, new { id });
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return Problem(statusCode: 409, detail: "Mã vai trò đã tồn tại.");
        }
    }

    [HttpPut("roles/{id:long:min(1)}")]
    public async Task<IActionResult> Update(long id, ChangeWebGrants input, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actor) || actor <= 0) return Forbid();
        var keys = input.Permissions.ToHashSet(StringComparer.Ordinal);
        var json = JsonSerializer.Serialize(keys.Order(StringComparer.Ordinal));
        var resolved = WebPermissions.Resolve("", json);
        if (!keys.SetEquals(resolved))
            return Problem(statusCode: 400, detail: "Có quyền không hợp lệ hoặc còn thiếu quyền đi kèm.");

        await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var before = await db.AuditSnapshotAsync(AuditedTable.Roles, id, ct);
        if (before is null) return NotFound();

        var affected = await db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.roles SET web_permissions = {json}, updated_user = {actor}, updated_date = SYSUTCDATETIME()
            WHERE id = {id} AND deleted = 0 AND role_code <> N'ADMIN'
            """, ct);
        if (affected != 1)
            return Problem(statusCode: 409, detail: "Vai trò quản trị hệ thống giữ quyền quản trị đầy đủ.");

        var after = await db.AuditSnapshotAsync(AuditedTable.Roles, id, ct);
        await db.WriteAuditAsync(HttpContext, actor, "UPDATE", AuditedTable.Roles, id, before, after, ct);
        await transaction.CommitAsync(ct);
        return NoContent();
    }

    private sealed record RoleGrants(long Id, string Code, string Name, string? GrantsJson);
}

public sealed class NewWebRole
{
    [Required, RegularExpression("^[A-Za-z][A-Za-z0-9_]{0,29}$")]
    public string Code { get; init; } = "";

    [Required, StringLength(100)]
    public string Name { get; init; } = "";
}

public sealed class ChangeWebGrants
{
    [Required, MaxLength(50)]
    public string[] Permissions { get; init; } = null!;
}
