using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/me/leave-balance")]
public sealed class MyLeaveBalanceController(AttendanceDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> Get([FromQuery] int? year, [FromQuery] int? month, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();
        var period = year ?? DateTime.UtcNow.AddHours(7).Year;
        if (period is < 1 or > 9999) return BadRequest("Năm không hợp lệ.");
        var vietnamNow = DateTime.UtcNow.AddHours(7);
        var effectiveMonth = month ?? (period < vietnamNow.Year ? 12 : period == vietnamNow.Year ? vietnamNow.Month : 1);
        if (effectiveMonth is < 1 or > 12) return BadRequest("Tháng không hợp lệ.");
        var ledger = await LeaveQuotaLedger.LoadAsync(db, employeeId, period, ct);
        var total = ledger?.GrantedThrough(effectiveMonth) ?? 0m;
        var used = ledger?.UsedThrough(effectiveMonth) ?? 0m;
        return Ok(new { year = period, month = effectiveMonth, allocated = ledger is not null,
            totalDays = total, usedDays = used, pendingDays = ledger?.PendingThrough(effectiveMonth) ?? 0m,
            remainingDays = Math.Max(0m, total - used),
            availableDays = Math.Max(0m, ledger?.AvailableFrom(effectiveMonth) ?? 0m) });
    }
}
