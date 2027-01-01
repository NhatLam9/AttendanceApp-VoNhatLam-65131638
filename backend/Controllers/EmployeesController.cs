using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Data;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Route("api/employees")]
[Authorize(Policy = WebPermissions.Employees)]
public sealed partial class EmployeesController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet("filters")]
    public async Task<EmployeeFilterOptions> Filters(CancellationToken ct)
    {
        var departments = await db.Database.SqlQueryRaw<EmployeeReferenceOption>("""
            SELECT id AS Id, department_name AS Name
            FROM dbo.departments
            WHERE deleted = 0
            ORDER BY department_name, id
            """).ToListAsync(ct);

        var roles = await db.Database.SqlQueryRaw<RoleSummary>("""
            SELECT id AS Id, role_code AS Code, role_name AS Name
            FROM dbo.roles
            WHERE deleted = 0
            ORDER BY role_name, id
            """).ToListAsync(ct);

        var positions = await db.Database.SqlQueryRaw<EmployeePositionOption>("""
            SELECT id AS Id, position_code AS Code, position_name AS Name
            FROM dbo.positions
            WHERE deleted = 0
            ORDER BY position_name, id
            """).ToListAsync(ct);

        var roleOptions = roles.Select(role => new EmployeeRoleOption(
            role.Id, role.Code, role.Name, RequiredEmployeePosition.ForRole(role.Code))).ToArray();
        return new EmployeeFilterOptions(departments, roleOptions, positions);
    }

    [HttpPost]
    [ProducesResponseType(typeof(EmployeeCreated), StatusCodes.Status201Created)]
    public async Task<ActionResult<EmployeeCreated>> Create(CreateEmployeeRequest request, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actorId) || actorId <= 0)
        {
            return Forbid();
        }

        var employeeCode = OptionalText(request.EmployeeCode);
        var username = request.Username.Trim();
        var fullName = request.FullName.Trim();
        var email = OptionalText(request.Email);
        var phone = OptionalText(request.Phone);
        var passwordHash = new PasswordHasher<string>().HashPassword(username, request.Password);

        await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        if (!await IsActiveAdmin(actorId, ct))
        {
            return Forbid();
        }

        var (roleCode, positionId) = await ValidateReferences(request, ct);
        if (roleCode is null || !ModelState.IsValid)
        {
            return ValidationProblem(ModelState);
        }

        try
        {
            employeeCode ??= await NextEmployeeCode(roleCode, ct);
            var ids = await db.Database.SqlQuery<long>($"""
                INSERT INTO dbo.employees
                    (employee_code, username, password_hash, full_name, email, phone,
                     department_id, position_id, role_id, created_user, updated_user)
                OUTPUT INSERTED.id AS [Value]
                VALUES ({employeeCode}, {username}, {passwordHash}, {fullName}, {email}, {phone},
                        {request.DepartmentId}, {positionId}, {request.RoleId}, {actorId}, {actorId})
                """).ToListAsync(ct);

            var created = new EmployeeCreated(ids.Single(), employeeCode);
            var after = await db.AuditSnapshotAsync(AuditedTable.Employees, created.Id, ct);
            await db.WriteAuditAsync(HttpContext, actorId, "CREATE", AuditedTable.Employees, created.Id, null, after, ct);
            await transaction.CommitAsync(ct);
            return StatusCode(StatusCodes.Status201Created, created);
        }
        catch (SqlException error) when (error.Number is 2601 or 2627)
        {
            return Problem(statusCode: StatusCodes.Status409Conflict,
                detail: "Mã nhân viên hoặc tên đăng nhập đã tồn tại.");
        }
    }

    private async Task<string> NextEmployeeCode(string roleCode, CancellationToken ct)
    {
        var (prefix, sequenceSql) = roleCode switch
        {
            "ADMIN" => ("AD", "SELECT NEXT VALUE FOR dbo.AdminDisplayCodeSequence AS [Value]"),
            "MANAGER" => ("QL", "SELECT NEXT VALUE FOR dbo.ManagerDisplayCodeSequence AS [Value]"),
            "HR" => ("HR", "SELECT NEXT VALUE FOR dbo.HrDisplayCodeSequence AS [Value]"),
            _ => ("NV", "SELECT NEXT VALUE FOR dbo.EmployeeDisplayCodeSequence AS [Value]")
        };

        while (true)
        {
            var numbers = await db.Database.SqlQueryRaw<long>(sequenceSql).ToListAsync(ct);
            var code = string.Create(System.Globalization.CultureInfo.InvariantCulture, $"{prefix}{numbers.Single():D3}");
            if (!await db.Database.SqlQuery<long>($"""
                SELECT id AS [Value] FROM dbo.employees WHERE employee_code = {code}
                """).AnyAsync(ct)) return code;
        }
    }

    [HttpGet]
    public async Task<EmployeeListPage> List([FromQuery] EmployeeListQuery query, CancellationToken ct)
    {
        var employees = db.Database.SqlQueryRaw<EmployeeListItem>("""
            SELECT e.id AS Id, e.employee_code AS EmployeeCode, e.full_name AS FullName,
                   e.username AS Username, e.email AS Email, e.phone AS Phone,
                   d.id AS DepartmentId, d.department_name AS DepartmentName,
                   p.id AS PositionId, p.position_name AS PositionName, r.role_code AS RoleCode, r.role_name AS RoleName,
                   e.is_locked AS IsLocked
            FROM dbo.employees AS e
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id AND d.deleted = 0
            LEFT JOIN dbo.positions AS p ON p.id = e.position_id AND p.deleted = 0
            LEFT JOIN dbo.roles AS r ON r.id = e.role_id AND r.deleted = 0
            WHERE e.deleted = 0
            """);

        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
        {
            employees = employees.Where(e => e.EmployeeCode.Contains(keyword) || e.FullName.Contains(keyword));
        }

        if (query.DepartmentId is long departmentId)
        {
            employees = employees.Where(e => e.DepartmentId == departmentId);
        }

        if (query.PositionId is long positionId)
        {
            employees = employees.Where(e => e.PositionId == positionId);
        }

        if (query.RoleCode?.Trim() is { Length: > 0 } roleCode)
        {
            var normalizedRole = roleCode.ToUpperInvariant();
            employees = employees.Where(e => e.RoleCode == normalizedRole);
        }

        if (query.IsLocked is bool isLocked)
        {
            employees = employees.Where(e => e.IsLocked == isLocked);
        }

        var total = await employees.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        if (offset >= total)
        {
            return new EmployeeListPage([], query.Page, query.PageSize, total);
        }

        var descending = query.SortDirection == "desc";
        var ordered = (query.SortBy, descending) switch
        {
            ("fullName", false) => employees.OrderBy(e => e.FullName),
            ("fullName", true) => employees.OrderByDescending(e => e.FullName),
            ("departmentName", false) => employees.OrderBy(e => e.DepartmentName),
            ("departmentName", true) => employees.OrderByDescending(e => e.DepartmentName),
            (_, true) => employees.OrderByDescending(e => e.EmployeeCode),
            _ => employees.OrderBy(e => e.EmployeeCode)
        };

        var items = await ordered.ThenBy(e => e.Id)
            .Skip((int)offset)
            .Take(query.PageSize)
            .ToListAsync(ct);

        return new EmployeeListPage(items, query.Page, query.PageSize, total);
    }
}

public sealed class EmployeeListQuery
{
    [Range(1, int.MaxValue)]
    public int Page { get; init; } = 1;

    [Range(1, 100)]
    public int PageSize { get; init; } = 20;

    [StringLength(150)]
    public string? Keyword { get; init; }

    [Range(typeof(long), "1", "9223372036854775807")]
    public long? DepartmentId { get; init; }

    [Range(typeof(long), "1", "9223372036854775807")]
    public long? PositionId { get; init; }

    [StringLength(30)]
    public string? RoleCode { get; init; }

    public bool? IsLocked { get; init; }

    [RegularExpression("^(employeeCode|fullName|departmentName)$")]
    public string SortBy { get; init; } = "employeeCode";

    [RegularExpression("^(asc|desc)$")]
    public string SortDirection { get; init; } = "asc";
}

public sealed record EmployeeListItem(
    long Id,
    string EmployeeCode,
    string FullName,
    string Username,
    string? Email,
    string? Phone,
    long? DepartmentId,
    string? DepartmentName,
    long? PositionId,
    string? PositionName,
    string? RoleCode,
    string? RoleName,
    bool IsLocked);

public sealed record EmployeeListPage(
    IReadOnlyList<EmployeeListItem> Items,
    int Page,
    int PageSize,
    int Total);

public sealed record EmployeeReferenceOption(long Id, string Name);
public sealed record EmployeePositionOption(long Id, string Code, string Name);
public sealed record EmployeeRoleOption(long Id, string Code, string Name, RequiredEmployeePosition? RequiredPosition);

public sealed record EmployeeFilterOptions(
    IReadOnlyList<EmployeeReferenceOption> Departments,
    IReadOnlyList<EmployeeRoleOption> Roles,
    IReadOnlyList<EmployeePositionOption> Positions);
