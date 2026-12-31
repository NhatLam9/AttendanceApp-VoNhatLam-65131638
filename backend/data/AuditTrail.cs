using System.Net;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Data;

internal enum AuditedTable { Employees, Departments, Positions, RequestTypes, Shifts, WorkLocations, ShiftAssignments, Requests, AttendanceLogs, Roles, LeaveBalances }

internal static class AuditTrail
{
    private static (string Name, string Columns) Definition(AuditedTable table) => table switch
    {
        AuditedTable.Roles => ("roles", "role_code, role_name, web_permissions"),
        AuditedTable.Employees => ("employees", "employee_code, full_name, department_id, position_id, role_id, is_locked"),
        AuditedTable.Departments => ("departments", "department_code, department_name"),
        AuditedTable.Positions => ("positions", "position_code, position_name"),
        AuditedTable.RequestTypes => ("request_types", "type_code, type_name, deduct_leave"),
        AuditedTable.Shifts => ("shifts", "shift_code, shift_name, start_time, end_time, late_grace_min, early_leave_grace_min"),
        AuditedTable.WorkLocations => ("work_locations", "location_name, address, latitude, longitude, radius_m"),
        AuditedTable.ShiftAssignments => ("shift_assignments", "employee_id, shift_id, work_location_id, work_date"),
        AuditedTable.Requests => ("requests", "request_code, employee_id, request_type_id, shift_assignment_id, from_date, to_date, leave_days, status, approver_employee_id, approved_date"),
        AuditedTable.AttendanceLogs => ("attendance_logs", "check_type, check_time, status, late_minutes, method, source_request_id"),
        AuditedTable.LeaveBalances => ("leave_balances", "employee_id, balance_year, total_days, used_days, monthly_grants"),
        _ => throw new ArgumentOutOfRangeException(nameof(table))
    };

    public static async Task<string?> AuditSnapshotAsync(this AttendanceDbContext db, AuditedTable table,
        long id, CancellationToken ct)
    {
        RequireTransaction(db);
        var (name, columns) = Definition(table);
        // Identifiers are from the allowlist above. The record ID is a SQL parameter.
        var sql = $$"""
            SELECT COALESCE((
                SELECT {{columns}} FROM dbo.{{name}} WITH (UPDLOCK, HOLDLOCK)
                WHERE id = {0} AND deleted = 0
                FOR JSON PATH, INCLUDE_NULL_VALUES, WITHOUT_ARRAY_WRAPPER
            ), N'') AS [Value]
            """;
        var snapshot = (await db.Database.SqlQueryRaw<string>(sql, id).ToListAsync(ct)).Single();
        return snapshot.Length == 0 ? null : snapshot;
    }

    public static Task<int> WriteAuditAsync(this AttendanceDbContext db, HttpContext context, long actor,
        string action, AuditedTable table, long recordId, string? before, string? after, CancellationToken ct)
    {
        RequireTransaction(db);
        var (name, _) = Definition(table);
        return db.Database.ExecuteSqlAsync($"""
            INSERT INTO dbo.audit_logs
                (actor_employee_id, action, table_name, record_id, old_value, new_value, ip_address,
                 created_user, updated_user)
            VALUES ({actor}, {action}, {name}, {recordId}, {before}, {after}, {ClientAddress(context)},
                    {actor}, {actor})
            """, ct);
    }

    public static string? ClientAddress(HttpContext context)
    {
        var address = context.Connection.RemoteIpAddress;
        if (address is null) return null;
        if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
        return new IPAddress(address.GetAddressBytes()).ToString();
    }

    private static void RequireTransaction(AttendanceDbContext db)
    {
        if (db.Database.CurrentTransaction is null)
            throw new InvalidOperationException("Audit entries require the transaction of the original write.");
    }
}
