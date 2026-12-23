using AttendanceApp.Auth;
using System.Data;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Policy = WebPermissions.Configuration)]
public abstract class WorkConfigurationController<TInput, TItem>(AttendanceDbContext db) : ControllerBase
    where TInput : class where TItem : class
{
    protected AttendanceDbContext Db { get; } = db;
    private protected abstract AuditedTable AuditTable { get; }
    protected abstract string DuplicateMessage { get; }
    protected abstract string InUseMessage { get; }
    protected abstract IOrderedQueryable<TItem> Search(string? keyword);
    protected abstract FormattableString Insert(TInput input, long actor);
    protected abstract FormattableString Edit(long id, TInput input, long actor);
    protected abstract FormattableString DeleteUnused(long id, long actor);
    protected abstract FormattableString FindActive(long id);

    [HttpGet]
    public async Task<WorkConfigurationPage<TItem>> List([FromQuery] EmployeeCatalogQuery query, CancellationToken ct)
    {
        var entries = Search(query.Keyword?.Trim());
        var total = await entries.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var items = offset >= total ? [] : await entries.Skip((int)offset).Take(query.PageSize).ToListAsync(ct);
        return new WorkConfigurationPage<TItem>(items, query.Page, query.PageSize, total);
    }

    [HttpPost]
    [ProducesResponseType(StatusCodes.Status201Created)]
    public async Task<IActionResult> Create(TInput input, CancellationToken ct)
    {
        if (Actor is not long actor) return Forbid();
        try
        {
            await using var transaction = await Db.Database.BeginTransactionAsync(ct);
            var ids = await Db.Database.SqlQuery<long>(Insert(input, actor)).ToListAsync(ct);
            var id = ids.Single();
            var after = await Db.AuditSnapshotAsync(AuditTable, id, ct);
            await Db.WriteAuditAsync(HttpContext, actor, "CREATE", AuditTable, id, null, after, ct);
            await transaction.CommitAsync(ct);
            return StatusCode(StatusCodes.Status201Created);
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict, detail: DuplicateMessage);
        }
    }

    [HttpPut("{id:long}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Update(long id, TInput input, CancellationToken ct)
    {
        if (Actor is not long actor) return Forbid();
        try
        {
            await using var transaction = await Db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var before = await Db.AuditSnapshotAsync(AuditTable, id, ct);
            var changed = await Db.Database.ExecuteSqlAsync(Edit(id, input, actor), ct);
            if (changed == 0) return NotFound();
            var after = await Db.AuditSnapshotAsync(AuditTable, id, ct);
            await Db.WriteAuditAsync(HttpContext, actor, "UPDATE", AuditTable, id, before, after, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict, detail: DuplicateMessage);
        }
    }

    [HttpDelete("{id:long}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Remove(long id, CancellationToken ct)
    {
        if (Actor is not long actor) return Forbid();
        try
        {
            await using var transaction = await Db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var before = await Db.AuditSnapshotAsync(AuditTable, id, ct);
            var changed = await Db.Database.ExecuteSqlAsync(DeleteUnused(id, actor), ct);
            if (changed == 0)
            {
                return await Db.Database.SqlQuery<long>(FindActive(id)).AnyAsync(ct)
                    ? Problem(statusCode: StatusCodes.Status409Conflict, detail: InUseMessage)
                    : NotFound();
            }
            await Db.WriteAuditAsync(HttpContext, actor, "DELETE", AuditTable, id, before, null, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number == 1205)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict, detail: "Dữ liệu đang được cập nhật. Vui lòng thử lại.");
        }
    }

    private long? Actor => long.TryParse(User.FindFirst("sub")?.Value, out var actor) && actor > 0 ? actor : null;
}

public sealed record WorkConfigurationPage<TItem>(IReadOnlyList<TItem> Items, int Page, int PageSize, int Total);
