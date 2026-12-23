using AttendanceApp.Auth;
using System.ComponentModel.DataAnnotations;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = StaffSelfService.Roles)]
[Route("api/me/review-notifications")]
public sealed class MyReviewNotificationsController(AttendanceDbContext db) : ControllerBase
{
    private bool TryEmployee(out long employeeId) =>
        long.TryParse(User.FindFirst("sub")?.Value, out employeeId) && employeeId > 0;

    private IQueryable<NoticeItem> Items(long employeeId) => db.Database.SqlQuery<NoticeItem>($"""
        SELECT n.id AS Id, n.title AS Title, n.content AS Content, n.ref_type AS RefType,
               n.ref_id AS RefId, n.created_date AS CreatedUtc,
               CAST(CASE WHEN n.review_read_date IS NULL THEN 0 ELSE 1 END AS bit) AS IsRead,
               r.request_code AS RequestCode
        FROM dbo.notifications AS n
        LEFT JOIN dbo.requests AS r ON r.id = n.ref_id AND r.employee_id = n.employee_id
            AND n.ref_type IN ('leave-review', 'explanation-review')
        WHERE n.employee_id = {employeeId} AND n.deleted = 0
          AND n.ref_type IN ('leave-review', 'explanation-review', 'shift-reminder', 'shift-checkout-reminder')
        """);

    private static NoticeItem Utc(NoticeItem row) =>
        row with { CreatedUtc = DateTime.SpecifyKind(row.CreatedUtc, DateTimeKind.Utc) };

    [HttpGet]
    public async Task<IActionResult> List([FromQuery, Range(1, 10000)] int page = 1, CancellationToken ct = default)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        var rows = await Items(employeeId).OrderByDescending(row => row.Id)
            .Skip((page - 1) * 30).Take(31).ToListAsync(ct);
        return Ok(new { items = rows.Take(30).Select(Utc), hasMore = rows.Count > 30 });
    }

    [HttpGet("summary")]
    public async Task<IActionResult> Summary(CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        var rows = Items(employeeId);
        var unread = await rows.CountAsync(row => !row.IsRead, ct);
        var latest = await rows.OrderByDescending(row => row.Id).FirstOrDefaultAsync(ct);
        return Ok(new { unread, latest = latest is null ? null : Utc(latest) });
    }

    [HttpPost("{id:long:min(1)}/read")]
    public async Task<IActionResult> MarkRead(long id, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        var updated = await db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.notifications SET review_read_date = COALESCE(review_read_date, SYSUTCDATETIME())
            WHERE id = {id} AND employee_id = {employeeId} AND deleted = 0
              AND ref_type IN ('leave-review', 'explanation-review', 'shift-reminder', 'shift-checkout-reminder')
            """, ct);
        return updated == 0 ? NotFound() : Ok(new { read = true });
    }

    [HttpPost("read-all")]
    public async Task<IActionResult> MarkAllRead(CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        var updated = await db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.notifications SET review_read_date = SYSUTCDATETIME()
            WHERE employee_id = {employeeId} AND deleted = 0
              AND review_read_date IS NULL
              AND ref_type IN ('leave-review', 'explanation-review', 'shift-reminder', 'shift-checkout-reminder')
            """, ct);
        return Ok(new { updated });
    }

    private sealed record NoticeItem(long Id, string Title, string Content, string RefType,
        long? RefId, DateTime CreatedUtc, bool IsRead, string? RequestCode);
}
