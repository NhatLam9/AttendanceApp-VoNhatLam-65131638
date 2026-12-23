using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/me/push-device")]
public sealed class MyPushDevicesController(AttendanceDbContext db) : ControllerBase
{
    [HttpPut]
    public async Task<IActionResult> Register(PushDeviceInput input, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0 ||
            !long.TryParse(User.FindFirst("sid")?.Value, out var sessionId) || sessionId <= 0)
            return Forbid();

        await using var transaction = await db.Database.BeginTransactionAsync(ct);
        var updated = await db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.device_tokens WITH (UPDLOCK, HOLDLOCK)
            SET employee_id = {employeeId}, session_id = {sessionId}, platform = {input.Platform},
                updated_user = {employeeId}, updated_date = SYSUTCDATETIME()
            WHERE fcm_token = {input.InstallationId} AND deleted = 0 AND session_id IS NOT NULL
            """, ct);
        if (updated == 0)
        {
            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO dbo.device_tokens (employee_id, fcm_token, platform, session_id, created_user, updated_user)
                VALUES ({employeeId}, {input.InstallationId}, {input.Platform}, {sessionId}, {employeeId}, {employeeId})
                """, ct);
        }

        await transaction.CommitAsync(ct);
        return NoContent();
    }
}

public sealed class PushDeviceInput
{
    [Required, RegularExpression("^[A-Za-z0-9_-]{22}$")]
    public string InstallationId { get; init; } = "";

    [Required, AllowedValues("Android", "iOS")]
    public string Platform { get; init; } = "";
}
