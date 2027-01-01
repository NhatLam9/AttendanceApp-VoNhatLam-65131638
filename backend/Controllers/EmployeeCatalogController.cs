using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Text.Json.Serialization;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Policy = WebPermissions.Catalog)]
public abstract class EmployeeCatalogController(AttendanceDbContext db, EmployeeCatalogKind kind) : ControllerBase
{
    // SQL identifiers come from fixed catalog definitions. Request values use SQL parameters.
    private readonly CatalogStorage storage = kind switch
    {
        EmployeeCatalogKind.Departments => new(AuditedTable.Departments, "dbo.departments", "department_code", "department_name",
            "department_id", "phòng ban", "Phòng ban vẫn còn được gán cho nhân viên. Hãy đổi phòng ban của họ trước khi xóa."),
        EmployeeCatalogKind.Positions => new(AuditedTable.Positions, "dbo.positions", "position_code", "position_name",
            "position_id", "chức vụ", "Chức vụ vẫn còn được gán cho nhân viên. Hãy đổi chức vụ của họ trước khi xóa."),
        EmployeeCatalogKind.RequestTypes => new(AuditedTable.RequestTypes, "dbo.request_types", "type_code", "type_name",
            "request_type_id", "loại đơn", "Loại đơn đã được sử dụng trong hồ sơ đơn từ nên không thể xóa.", isRequestType: true),
        _ => throw new ArgumentOutOfRangeException(nameof(kind)),
    };

    [HttpGet]
    public async Task<EmployeeCatalogPage> List([FromQuery] EmployeeCatalogQuery query, CancellationToken ct)
    {
        var entries = db.Database.SqlQueryRaw<EmployeeCatalogItem>(storage.ListSql);

        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
        {
            entries = entries.Where(d => d.Code.Contains(keyword) || d.Name.Contains(keyword));
        }

        var total = await entries.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var items = offset >= total
            ? []
            : await entries.OrderBy(d => d.Code).ThenBy(d => d.Id)
                .Skip((int)offset).Take(query.PageSize).ToListAsync(ct);

        return new EmployeeCatalogPage(items, query.Page, query.PageSize, total);
    }

    [HttpPost]
    [ProducesResponseType(StatusCodes.Status201Created)]
    public async Task<IActionResult> Create(EmployeeCatalogInput input, CancellationToken ct)
    {
        if (ActorId is not long actor)
        {
            return Forbid();
        }

        if (!ValidateWriteInput(input))
        {
            return ValidationProblem(ModelState);
        }

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(ct);
            var ids = await db.Database.SqlQueryRaw<long>(storage.InsertSql, WriteParameters(input, actor).ToArray())
                .ToListAsync(ct);
            var id = ids.Single();
            var after = await db.AuditSnapshotAsync(storage.AuditTable, id, ct);
            await db.WriteAuditAsync(HttpContext, actor, "CREATE", storage.AuditTable, id, null, after, ct);
            await transaction.CommitAsync(ct);
            return StatusCode(StatusCodes.Status201Created);
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return DuplicateCode();
        }
    }

    [HttpPut("{id:long}")]
    [ProducesResponseType(StatusCodes.Status204NoContent)]
    public async Task<IActionResult> Update(long id, EmployeeCatalogInput input, CancellationToken ct)
    {
        if (ActorId is not long actor)
        {
            return Forbid();
        }

        if (!ValidateWriteInput(input))
        {
            return ValidationProblem(ModelState);
        }

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            if (await FindRequiredPosition(id, ct) is { } required &&
                !string.Equals(required.Code, input.Code.Trim(), StringComparison.OrdinalIgnoreCase))
            {
                return Problem(statusCode: StatusCodes.Status409Conflict,
                    detail: $"Không thể đổi mã chức vụ {required.Name} vì mã này được gắn với vai trò mặc định.");
            }

            var before = await db.AuditSnapshotAsync(storage.AuditTable, id, ct);
            var changed = await db.Database.ExecuteSqlRawAsync(storage.UpdateSql, WriteParameters(input, actor, id), ct);
            if (changed == 0) return NotFound();
            var after = await db.AuditSnapshotAsync(storage.AuditTable, id, ct);
            await db.WriteAuditAsync(HttpContext, actor, "UPDATE", storage.AuditTable, id, before, after, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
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
            if (await FindRequiredPosition(id, ct) is { } required)
            {
                return Problem(statusCode: StatusCodes.Status409Conflict,
                    detail: $"Không thể xóa chức vụ {required.Name} vì chức vụ này được gắn với vai trò mặc định.");
            }

            var before = await db.AuditSnapshotAsync(storage.AuditTable, id, ct);
            var changed = await db.Database.ExecuteSqlRawAsync(storage.RemoveSql, new object[] { actor, id }, ct);

            if (changed == 0)
            {
                var exists = await db.Database.SqlQueryRaw<long>(storage.ExistsSql, id).AnyAsync(ct);

                return exists
                    ? Problem(statusCode: StatusCodes.Status409Conflict,
                        detail: storage.InUseMessage)
                    : NotFound();
            }

            await db.WriteAuditAsync(HttpContext, actor, "DELETE", storage.AuditTable, id, before, null, ct);
            await transaction.CommitAsync(ct);
            return NoContent();
        }
        catch (SqlException error) when (error.Number == 1205)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: $"Dữ liệu {storage.Noun} đang được cập nhật. Vui lòng thử lại.");
        }
    }

    private long? ActorId =>
        long.TryParse(User.FindFirst("sub")?.Value, out var actor) && actor > 0 ? actor : null;

    private ObjectResult DuplicateCode() =>
        Problem(statusCode: StatusCodes.Status409Conflict, detail: $"Mã {storage.Noun} đã tồn tại.");

    private bool ValidateWriteInput(EmployeeCatalogInput input)
    {
        if (storage.IsRequestType && input.DeductLeave is null)
        {
            ModelState.AddModelError(nameof(input.DeductLeave), "Chọn có trừ quỹ phép hay không.");
        }
        if (storage.AuditTable == AuditedTable.Positions &&
            RequiredEmployeePosition.ForCode(input.Code.Trim()) is { } required &&
            !string.Equals(input.Name.Trim(), required.Name, StringComparison.Ordinal))
        {
            ModelState.AddModelError(nameof(input.Name), $"Mã {required.Code} yêu cầu tên chức vụ {required.Name}.");
        }
        return ModelState.IsValid;
    }

    private async Task<RequiredEmployeePosition?> FindRequiredPosition(long id, CancellationToken ct)
    {
        if (storage.AuditTable != AuditedTable.Positions) return null;

        var code = await db.Database.SqlQuery<string>($"""
            SELECT position_code AS [Value] FROM dbo.positions WHERE id = {id} AND deleted = 0
            """).SingleOrDefaultAsync(ct);
        return RequiredEmployeePosition.ForCode(code);
    }

    private List<object> WriteParameters(EmployeeCatalogInput input, long actor, long? id = null)
    {
        List<object> parameters = [input.Code.Trim(), input.Name.Trim(), actor];
        if (id is long entryId)
        {
            parameters.Add(entryId);
        }
        if (storage.IsRequestType)
        {
            parameters.Add(input.DeductLeave.GetValueOrDefault());
        }
        return parameters;
    }

    private sealed class CatalogStorage
    {
        public CatalogStorage(AuditedTable auditTable, string table, string codeColumn, string nameColumn, string referenceColumn,
            string noun, string inUseMessage, bool isRequestType = false)
        {
            AuditTable = auditTable;
            Noun = noun;
            InUseMessage = inUseMessage;
            IsRequestType = isRequestType;
            var referenceTable = isRequestType ? "dbo.requests" : "dbo.employees";
            // Even archived requests keep their original request type for historical records.
            var activeReferenceFilter = isRequestType ? "" : " AND r.deleted = 0";
            var usageCount = $"(SELECT COUNT(*) FROM {referenceTable} AS r WHERE r.{referenceColumn} = d.id{activeReferenceFilter})";
            const string missingCount = "CAST(NULL AS int)";
            var employeeCount = isRequestType ? missingCount : usageCount;
            var requestCount = isRequestType ? usageCount : missingCount;
            var deductLeave = isRequestType ? "d.deduct_leave" : "CAST(NULL AS bit)";

            ListSql = $$"""
                SELECT d.id AS Id, d.{{codeColumn}} AS Code, d.{{nameColumn}} AS Name,
                       {{employeeCount}} AS EmployeeCount, {{requestCount}} AS RequestCount,
                       {{deductLeave}} AS DeductLeave
                FROM {{table}} AS d
                WHERE d.deleted = 0
                """;

            var insertColumn = isRequestType ? ", deduct_leave" : "";
            var insertValue = isRequestType ? ", {3}" : "";
            var updateValue = isRequestType ? ", deduct_leave = {4}" : "";
            InsertSql = $$"""
                INSERT INTO {{table}} ({{codeColumn}}, {{nameColumn}}, created_user, updated_user{{insertColumn}})
                OUTPUT INSERTED.id AS [Value]
                VALUES ({0}, {1}, {2}, {2}{{insertValue}})
                """;

            UpdateSql = $$"""
                UPDATE {{table}}
                SET {{codeColumn}} = {0}, {{nameColumn}} = {1},
                    updated_user = {2}, updated_date = SYSUTCDATETIME(){{updateValue}}
                WHERE id = {3} AND deleted = 0
                """;

            RemoveSql = $$"""
                UPDATE {{table}}
                SET deleted = 1, updated_user = {0}, updated_date = SYSUTCDATETIME()
                WHERE id = {1} AND deleted = 0
                  AND NOT EXISTS (
                      SELECT 1 FROM {{referenceTable}} AS r
                      WHERE r.{{referenceColumn}} = {1}{{activeReferenceFilter}}
                  )
                """;

            ExistsSql = $$"""
                SELECT id AS [Value] FROM {{table}} WHERE id = {0} AND deleted = 0
                """;
        }

        public AuditedTable AuditTable { get; }
        public string Noun { get; }
        public string InUseMessage { get; }
        public bool IsRequestType { get; }
        public string ListSql { get; }
        public string InsertSql { get; }
        public string UpdateSql { get; }
        public string RemoveSql { get; }
        public string ExistsSql { get; }
    }
}

public enum EmployeeCatalogKind { Departments, Positions, RequestTypes }

public sealed class EmployeeCatalogQuery
{
    [Range(1, int.MaxValue)]
    public int Page { get; init; } = 1;

    [Range(1, 100)]
    public int PageSize { get; init; } = 20;

    [StringLength(150)]
    public string? Keyword { get; init; }
}

public sealed class EmployeeCatalogInput
{
    [Required(ErrorMessage = "Nhập mã danh mục.")]
    [StringLength(30, ErrorMessage = "Mã danh mục tối đa 30 ký tự.")]
    public string Code { get; init; } = "";

    [Required(ErrorMessage = "Nhập tên danh mục.")]
    [StringLength(150, ErrorMessage = "Tên danh mục tối đa 150 ký tự.")]
    public string Name { get; init; } = "";

    public bool? DeductLeave { get; init; }
}

public sealed record EmployeeCatalogItem(long Id, string Code, string Name,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] int? EmployeeCount,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] int? RequestCount,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] bool? DeductLeave);

public sealed record EmployeeCatalogPage(IReadOnlyList<EmployeeCatalogItem> Items, int Page, int PageSize, int Total);
