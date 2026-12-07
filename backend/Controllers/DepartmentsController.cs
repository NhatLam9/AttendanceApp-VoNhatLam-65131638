using System.ComponentModel.DataAnnotations;
using System.Data;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = "ADMIN")]
[Route("api/departments")]
public sealed class DepartmentsController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<DepartmentPage> List([FromQuery] DepartmentQuery query, CancellationToken ct)
    {
        var departments = db.Database.SqlQueryRaw<DepartmentListItem>("""
            SELECT d.id AS Id, d.department_code AS Code, d.department_name AS Name,
                   (SELECT COUNT(*) FROM dbo.employees AS e
                    WHERE e.department_id = d.id AND e.deleted = 0) AS EmployeeCount
            FROM dbo.departments AS d
            WHERE d.deleted = 0
            """);

        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
        {
            departments = departments.Where(d => d.Code.Contains(keyword) || d.Name.Contains(keyword));
        }

        var total = await departments.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var items = offset >= total
            ? []
            : await departments.OrderBy(d => d.Code).ThenBy(d => d.Id)
                .Skip((int)offset).Take(query.PageSize).ToListAsync(ct);

        return new DepartmentPage(items, query.Page, query.PageSize, total);
    }

    [HttpPost]
    [ProducesResponseType(StatusCodes.Status201Created)]
    public async Task<IActionResult> Create(DepartmentInput input, CancellationToken ct)
    {
        if (ActorId is not long actor)
        {
            return Forbid();
        }

        var code = input.Code.Trim();
        var name = input.Name.Trim();
        try
        {
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO dbo.departments (department_code, department_name, created_user, updated_user)
                VALUES ({code}, {name}, {actor}, {actor})
                """, ct);
            return StatusCode(StatusCodes.Status201Created);
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return DuplicateCode();
        }
    }

    [HttpPut("{id:long}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Update(long id, DepartmentInput input, CancellationToken ct)
    {
        if (ActorId is not long actor)
        {
            return Forbid();
        }

        var code = input.Code.Trim();
        var name = input.Name.Trim();
        try
        {
            var changed = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.departments
                SET department_code = {code}, department_name = {name},
                    updated_user = {actor}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND deleted = 0
                """, ct);
            return changed == 0 ? NotFound() : NoContent();
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return DuplicateCode();
        }
    }

    [HttpDelete("{id:long}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Remove(long id, CancellationToken ct)
    {
        if (ActorId is not long actor)
        {
            return Forbid();
        }

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var changed = await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.departments
                SET deleted = 1, updated_user = {actor}, updated_date = SYSUTCDATETIME()
                WHERE id = {id} AND deleted = 0
                  AND NOT EXISTS (
                      SELECT 1 FROM dbo.employees
                      WHERE department_id = {id} AND deleted = 0
                  )
                """, ct);

            if (changed == 0)
            {
                var exists = await db.Database.SqlQuery<long>($"""
                    SELECT id AS [Value] FROM dbo.departments WHERE id = {id} AND deleted = 0
                    """).AnyAsync(ct);

                return exists
                    ? Problem(statusCode: StatusCodes.Status409Conflict,
                        detail: "Phòng ban vẫn còn nhân viên. Hãy chuyển họ sang phòng ban khác trước khi xóa.")
                    : NotFound();
            }

            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number == 1205)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: "Dữ liệu phòng ban đang được cập nhật. Vui lòng thử lại.");
        }
    }

    private long? ActorId =>
        long.TryParse(User.FindFirst("sub")?.Value, out var actor) && actor > 0 ? actor : null;

    private ObjectResult DuplicateCode() =>
        Problem(statusCode: StatusCodes.Status409Conflict, detail: "Mã phòng ban đã tồn tại.");
}

public sealed class DepartmentQuery
{
    [Range(1, int.MaxValue)]
    public int Page { get; init; } = 1;

    [Range(1, 100)]
    public int PageSize { get; init; } = 20;

    [StringLength(150)]
    public string? Keyword { get; init; }
}

public sealed class DepartmentInput
{
    [Required(ErrorMessage = "Nhập mã phòng ban.")]
    [StringLength(30, ErrorMessage = "Mã phòng ban tối đa 30 ký tự.")]
    public string Code { get; init; } = "";

    [Required(ErrorMessage = "Nhập tên phòng ban.")]
    [StringLength(150, ErrorMessage = "Tên phòng ban tối đa 150 ký tự.")]
    public string Name { get; init; } = "";
}

public sealed record DepartmentListItem(long Id, string Code, string Name, int EmployeeCount);

public sealed record DepartmentPage(IReadOnlyList<DepartmentListItem> Items, int Page, int PageSize, int Total);
