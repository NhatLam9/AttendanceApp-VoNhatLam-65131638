using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/me/leave-balance")]
public sealed class MyLeaveBalanceController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> Get([FromQuery] int? year, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();
        var period = year ?? DateTime.UtcNow.AddHours(7).Year;
        if (period is < 1 or > 9999) return BadRequest("Năm không hợp lệ.");
        var start = new DateOnly(period, 1, 1);
        var end = new DateOnly(period, 12, 31);
        var row = await db.Database.SqlQuery<BalanceRow>($"""
            SELECT b.total_days AS TotalDays, b.used_days AS UsedDays,
                   COALESCE((SELECT SUM(r.leave_days) FROM dbo.requests AS r
                             JOIN dbo.request_types AS t ON t.id=r.request_type_id
                             WHERE r.employee_id=b.employee_id AND t.type_code=N'LEAVE'
                               AND r.deleted=0 AND r.status='Pending'
                               AND r.from_date BETWEEN {start} AND {end}
                               AND t.deduct_leave=1), 0) AS PendingDays
            FROM dbo.leave_balances AS b
            WHERE b.employee_id={employeeId} AND b.balance_year={period} AND b.deleted=0
            """).SingleOrDefaultAsync(ct);
        if (row is null) return Ok(new { year = period, allocated = false, totalDays = 0m,
            usedDays = 0m, pendingDays = 0m, remainingDays = 0m, availableDays = 0m });
        return Ok(new { year = period, allocated = true, row.TotalDays, row.UsedDays, row.PendingDays,
            remainingDays = Math.Max(0m, row.TotalDays-row.UsedDays),
            availableDays = Math.Max(0m, row.TotalDays-row.UsedDays-row.PendingDays) });
    }
    private sealed record BalanceRow(decimal TotalDays, decimal UsedDays, decimal PendingDays);
}
