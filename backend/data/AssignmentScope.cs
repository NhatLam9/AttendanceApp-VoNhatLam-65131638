using System.Security.Claims;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Data;

internal sealed record AssignmentScope(long Actor, long DepartmentId)
{
    public bool AllowsDepartment(long? departmentId) =>
        departmentId is null || DepartmentId == 0 || DepartmentId == departmentId;

    public static async Task<AssignmentScope?> ResolveAsync(
        AttendanceDbContext db, ClaimsPrincipal user, CancellationToken ct)
    {
        if (!long.TryParse(user.FindFirst("sub")?.Value, out var actor) || actor <= 0) return null;
        if (user.IsInRole("ADMIN") || user.IsInRole("HR")) return new AssignmentScope(actor, 0);
        if (!user.IsInRole("MANAGER")) return null;

        var departmentId = await db.Database.SqlQuery<long>($"""
            SELECT d.id AS [Value]
            FROM dbo.employees AS e JOIN dbo.departments AS d ON d.id = e.department_id
            WHERE e.id = {actor} AND e.deleted = 0 AND e.is_locked = 0 AND d.deleted = 0
            """).SingleOrDefaultAsync(ct);
        return departmentId == 0 ? null : new AssignmentScope(actor, departmentId);
    }
}
