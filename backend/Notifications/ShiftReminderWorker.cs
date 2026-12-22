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
            LEFT JOIN dbo.shift_reminder_schedule AS s ON s.assignment_id = n.ref_id
                AND s.employee_id = n.employee_id AND s.starts_utc = n.shift_starts_utc
            WHERE n.ref_type = 'shift-reminder' AND n.deleted = 0 AND n.shift_starts_utc > @now
              AND (s.assignment_id IS NULL OR s.notice_content <> n.content);

            INSERT dbo.notifications (employee_id, title, content, ref_type, ref_id, shift_starts_utc)
            SELECT s.employee_id, N'Nhắc giờ vào ca', s.notice_content, 'shift-reminder', s.assignment_id, s.starts_utc
            FROM dbo.shift_reminder_schedule AS s
            WHERE s.work_date BETWEEN CAST(DATEADD(HOUR, 7, @now) AS date)
                                  AND CAST(DATEADD(HOUR, 7, @until) AS date)
              AND s.starts_utc > @now AND s.starts_utc <= @until AND s.checked_in = 0
              AND NOT EXISTS (
                  SELECT 1 FROM dbo.notifications AS n WITH (UPDLOCK, HOLDLOCK)
                  WHERE n.ref_type = 'shift-reminder' AND n.deleted = 0 AND n.ref_id = s.assignment_id
                    AND n.employee_id = s.employee_id AND n.shift_starts_utc = s.starts_utc
              );
            """, ct);
}
