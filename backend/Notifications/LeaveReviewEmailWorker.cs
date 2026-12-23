using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Notifications;

internal sealed class LeaveReviewEmailWorker(IServiceScopeFactory scopes, PasswordEmailSender email,
    ILogger<LeaveReviewEmailWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!email.Configured) return;
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                var db = scope.ServiceProvider.GetRequiredService<AttendanceDbContext>();
                if (await Dispatch(db, stoppingToken)) continue;
            }
            catch (Exception error) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogWarning("Không thể xử lý email kết quả nghỉ phép ({ErrorType}).", error.GetType().Name);
            }

            await Task.Delay(TimeSpan.FromSeconds(10), stoppingToken);
        }
    }

    private async Task<bool> Dispatch(AttendanceDbContext db, CancellationToken ct)
    {
        var lease = Guid.NewGuid();
        var claimed = await db.Database.SqlQuery<PendingEmail>($"""
            ;WITH candidate AS (
                SELECT TOP (1) id, employee_id, title, content, push_attempts, push_next_attempt, push_lease_id
                FROM dbo.notifications WITH (UPDLOCK, READPAST, READCOMMITTEDLOCK)
                WHERE ref_type = 'leave-review-email' AND deleted = 0 AND push_completed_date IS NULL
                  AND COALESCE(push_next_attempt, created_date) <= SYSUTCDATETIME()
                ORDER BY id
            )
            UPDATE candidate SET push_lease_id = {lease}, push_attempts = push_attempts + 1,
                push_next_attempt = DATEADD(MINUTE, 5, SYSUTCDATETIME())
            OUTPUT INSERTED.id AS Id, INSERTED.employee_id AS EmployeeId, INSERTED.title AS Title,
                   INSERTED.content AS Content, INSERTED.push_attempts AS Attempts
            """).ToListAsync(ct);
        var item = claimed.SingleOrDefault();
        if (item is null) return false;

        var recipient = await db.Database.SqlQuery<string>($"""
            SELECT email AS [Value] FROM dbo.employees
            WHERE id = {item.EmployeeId} AND deleted = 0 AND email IS NOT NULL
            """).SingleOrDefaultAsync(ct);
        var retry = false;
        if (item.Attempts <= 4 && recipient is not null && PasswordEmailSender.ValidAddress(recipient))
        {
            try
            {
                await email.SendAsync(recipient, item.Title, item.Content, ct);
            }
            catch (Exception error) when (!ct.IsCancellationRequested)
            {
                retry = item.Attempts < 4;
                logger.LogWarning("Không gửi được email kết quả nghỉ phép {NotificationId} ({ErrorType}).",
                    item.Id, error.GetType().Name);
            }
        }

        if (retry)
        {
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.notifications SET push_lease_id = NULL,
                    push_next_attempt = DATEADD(MINUTE, {item.Attempts}, SYSUTCDATETIME())
                WHERE id = {item.Id} AND push_lease_id = {lease}
                """, ct);
        }
        else
        {
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.notifications SET push_lease_id = NULL, push_next_attempt = NULL,
                    push_completed_date = SYSUTCDATETIME()
                WHERE id = {item.Id} AND push_lease_id = {lease}
                """, ct);
        }
        return true;
    }

    private sealed record PendingEmail(long Id, long EmployeeId, string Title, string Content, int Attempts);
}
