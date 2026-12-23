using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Policy = WebPermissions.Audit)]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
[Route("api/admin/audit-logs")]
public sealed class AuditLogsController(AttendanceDbContext db) : ControllerBase
{
    // Only these snapshot fields may leave the API. Never expose raw stored JSON
    // (including old records that might contain credentials or other sensitive fields).
    private static readonly Dictionary<string, HashSet<string>> AllowedFields = new(StringComparer.OrdinalIgnoreCase)
    {
        ["roles"] = Fields("role_code role_name web_permissions"),
        ["employees"] = Fields("employee_code full_name department_id position_id role_id is_locked"),
        ["departments"] = Fields("department_code department_name"),
        ["positions"] = Fields("position_code position_name"),
        ["request_types"] = Fields("type_code type_name deduct_leave"),
        ["shifts"] = Fields("shift_code shift_name start_time end_time late_grace_min early_leave_grace_min"),
        ["work_locations"] = Fields("location_name address latitude longitude radius_m"),
        ["shift_assignments"] = Fields("employee_id shift_id work_location_id work_date"),
        ["attendance_logs"] = Fields("check_type check_time status late_minutes method source_request_id"),
        ["requests"] = Fields("request_code employee_id request_type_id shift_assignment_id from_date to_date leave_days status approver_employee_id approved_date")
    };

    private static HashSet<string> Fields(string names) =>
        new(names.Split(' '), StringComparer.OrdinalIgnoreCase);

    [HttpGet]
    public async Task<IActionResult> List([FromQuery] AuditLogQuery query, CancellationToken ct)
    {
        if (query.From is DateOnly fromDay && (fromDay.Year < 1900 || fromDay.Year >= 9999) ||
            query.To is DateOnly toDay && (toDay.Year < 1900 || toDay.Year >= 9999) ||
            query.From.HasValue && query.To.HasValue && query.From.Value > query.To.Value)
            return Problem(statusCode: 400, detail: "Khoảng ngày không hợp lệ.");

        var rows = db.Database.SqlQueryRaw<AuditLogRow>("""
            SELECT a.id AS Id, a.actor_employee_id AS ActorEmployeeId,
                   e.employee_code AS ActorCode, e.full_name AS ActorName,
                   a.action AS Action, a.table_name AS TableName, a.record_id AS RecordId,
                   a.action_time AS ActionUtc, a.ip_address AS IpAddress
            FROM dbo.audit_logs AS a
            LEFT JOIN dbo.employees AS e ON e.id = a.actor_employee_id
            WHERE a.deleted = 0
            """);

        if (query.Keyword?.Trim() is { Length: > 0 } keyword)
            rows = rows.Where(row => (row.ActorCode != null && row.ActorCode.Contains(keyword)) ||
                (row.ActorName != null && row.ActorName.Contains(keyword)));
        if (query.Action?.Trim() is { Length: > 0 } action)
            rows = rows.Where(row => row.Action == action);
        if (query.TableName?.Trim() is { Length: > 0 } table)
            rows = rows.Where(row => row.TableName == table);
        if (query.RecordId is long recordId) rows = rows.Where(row => row.RecordId == recordId);
        // The UI selects calendar dates in Vietnam; data is stored in UTC.
        if (query.From is DateOnly from)
        {
            var start = VietnamMidnightUtc(from);
            rows = rows.Where(row => row.ActionUtc >= start);
        }
        if (query.To is DateOnly to)
        {
            var end = VietnamMidnightUtc(to.AddDays(1));
            rows = rows.Where(row => row.ActionUtc < end);
        }

        var total = await rows.CountAsync(ct);
        var offset = ((long)query.Page - 1) * query.PageSize;
        var page = offset >= total ? new List<AuditLogRow>() : await rows
            .OrderByDescending(row => row.ActionUtc).ThenByDescending(row => row.Id)
            .Skip((int)offset).Take(query.PageSize).ToListAsync(ct);
        return Ok(new { items = page.Select(row => row with {
            ActionUtc = DateTime.SpecifyKind(row.ActionUtc, DateTimeKind.Utc)
        }), query.Page, query.PageSize, total });
    }

    [HttpGet("{id:long:min(1)}")]
    public async Task<IActionResult> Detail(long id, CancellationToken ct)
    {
        var row = await db.Database.SqlQuery<AuditSnapshotRow>($"""
            SELECT a.id AS Id, a.table_name AS TableName,
                   a.old_value AS OldValue, a.new_value AS NewValue
            FROM dbo.audit_logs AS a WHERE a.id = {id} AND a.deleted = 0
            """).SingleOrDefaultAsync(ct);
        if (row is null)
            return Problem(statusCode: 404, detail: "Không tìm thấy nhật ký.");
        return Ok(new {
            row.Id,
            before = Snapshot(row.TableName, row.OldValue),
            after = Snapshot(row.TableName, row.NewValue)
        });
    }

    private static DateTime VietnamMidnightUtc(DateOnly day) =>
        new DateTimeOffset(day.ToDateTime(TimeOnly.MinValue), TimeSpan.FromHours(7)).UtcDateTime;

    private static Dictionary<string, JsonElement>? Snapshot(string table, string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        var safe = new Dictionary<string, JsonElement>();
        if (!AllowedFields.TryGetValue(table, out var allowed)) return safe;
        try
        {
            using var doc = JsonDocument.Parse(value);
            if (doc.RootElement.ValueKind != JsonValueKind.Object) return safe;
            foreach (var property in doc.RootElement.EnumerateObject())
            {
                if (allowed.Contains(property.Name) && property.Value.ValueKind is
                    JsonValueKind.String or JsonValueKind.Number or JsonValueKind.True or JsonValueKind.False or JsonValueKind.Null)
                    safe[property.Name] = property.Value.Clone();
            }
        }
        catch (JsonException) { /* Malformed legacy snapshots must not leak raw data. */ }
        return safe;
    }

    private sealed record AuditLogRow(long Id, long? ActorEmployeeId, string? ActorCode, string? ActorName,
        string Action, string TableName, long? RecordId, DateTime ActionUtc, string? IpAddress);
    private sealed record AuditSnapshotRow(long Id, string TableName, string? OldValue, string? NewValue);
}

public sealed class AuditLogQuery
{
    [Range(1, 100000)] public int Page { get; init; } = 1;
    [Range(1, 100)] public int PageSize { get; init; } = 20;
    [StringLength(150)] public string? Keyword { get; init; }
    [StringLength(50)] public string? Action { get; init; }
    [StringLength(100)] public string? TableName { get; init; }
    [Range(typeof(long), "1", "9223372036854775807")] public long? RecordId { get; init; }
    public DateOnly? From { get; init; }
    public DateOnly? To { get; init; }
}
