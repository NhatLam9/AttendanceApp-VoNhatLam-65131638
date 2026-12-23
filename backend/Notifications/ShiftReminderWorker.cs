using AttendanceApp.Data;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Notifications;

internal sealed class ShiftReminderWorker(IServiceScopeFactory scopes, ILogger<ShiftReminderWorker> logger)
    : BackgroundService
{
    private const int LeadMinutes = 15;

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(10));
        do
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                var db = scope.ServiceProvider.GetRequiredService<AttendanceDbContext>();
                await RefreshReminders(db, stoppingToken);
            }
            catch (Exception error) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogWarning("Không thể cập nhật nhắc giờ ca ({ErrorType}).", error.GetType().Name);
            }
        }
        while (await timer.WaitForNextTickAsync(stoppingToken));
    }

    private static Task<int> RefreshReminders(AttendanceDbContext db, CancellationToken ct) =>
        db.Database.ExecuteSqlAsync($"""
            DECLARE @now datetime2(3) = SYSUTCDATETIME();
            DECLARE @until datetime2(3) = DATEADD(MINUTE, {LeadMinutes}, @now);

            UPDATE n
            SET deleted = CASE WHEN s.assignment_id IS NULL THEN 1 ELSE 0 END,
                content = COALESCE(s.notice_content, n.content), updated_date = @now
            FROM dbo.notifications AS n
            LEFT JOIN dbo.shift_reminder_events AS s ON s.assignment_id = n.ref_id
                AND s.employee_id = n.employee_id AND s.ref_type = n.ref_type
                AND s.due_utc = COALESCE(n.shift_ends_utc, n.shift_starts_utc)
            WHERE n.ref_type IN ('shift-reminder', 'shift-checkout-reminder') AND n.deleted = 0
              AND COALESCE(n.shift_ends_utc, n.shift_starts_utc) > @now
              AND (s.assignment_id IS NULL OR s.notice_content <> n.content);

            INSERT dbo.notifications (employee_id, title, content, ref_type, ref_id, shift_starts_utc, shift_ends_utc)
            SELECT s.employee_id, s.title, s.notice_content, s.ref_type, s.assignment_id,
                   CASE WHEN s.ref_type = 'shift-reminder' THEN s.due_utc END,
                   CASE WHEN s.ref_type = 'shift-checkout-reminder' THEN s.due_utc END
            FROM dbo.shift_reminder_events AS s
            WHERE s.work_date BETWEEN CAST(DATEADD(HOUR, 7, @now) AS date)
                                  AND CAST(DATEADD(HOUR, 7, @until) AS date)
              AND s.due_utc > @now AND s.due_utc <= @until AND s.can_send = 1
              AND NOT EXISTS (
                  SELECT 1 FROM dbo.notifications AS n WITH (UPDLOCK, HOLDLOCK)
                  WHERE n.ref_type = s.ref_type AND n.deleted = 0 AND n.ref_id = s.assignment_id
                    AND n.employee_id = s.employee_id AND COALESCE(n.shift_ends_utc, n.shift_starts_utc) = s.due_utc
              );
            """, ct);
}
