using System.Globalization;
using AttendanceApp.Data;
using FirebaseAdmin.Messaging;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Notifications;

internal sealed class LeavePushWorker(IServiceScopeFactory scopes, FirebaseMessaging messaging,
    ILogger<LeavePushWorker> logger) : BackgroundService
{
    private const int MaxAttempts = 4;
    private const string PushTitle = "Đã xử lí";

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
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
                logger.LogWarning("Không thể xử lý hàng đợi thông báo ({ErrorType}).", error.GetType().Name);
            }
            await Task.Delay(TimeSpan.FromSeconds(10), stoppingToken);
        }
    }

    private async Task<bool> Dispatch(AttendanceDbContext db, CancellationToken ct)
    {
        var lease = Guid.NewGuid();
        var claimed = await db.Database.SqlQuery<PendingPush>($"""
            ;WITH candidate AS (
                SELECT TOP (1) id, employee_id, ref_type, title, shift_starts_utc, shift_ends_utc,
                       push_attempts, push_next_attempt, push_lease_id
                FROM dbo.notifications WITH (UPDLOCK, READPAST, READCOMMITTEDLOCK)
                WHERE deleted = 0 AND push_completed_date IS NULL
                  AND (ref_type IN ('leave-review', 'explanation-review')
                    OR (ref_type IN ('shift-reminder', 'shift-checkout-reminder')
                        AND COALESCE(shift_ends_utc, shift_starts_utc) > SYSUTCDATETIME()))
                  AND COALESCE(push_next_attempt, created_date) <= SYSUTCDATETIME()
                  AND created_date >= DATEADD(DAY, -1, SYSUTCDATETIME())
                ORDER BY id
            )
            UPDATE candidate SET push_lease_id = {lease},
                push_attempts = push_attempts + 1, push_next_attempt = DATEADD(MINUTE, 5, SYSUTCDATETIME())
            OUTPUT INSERTED.id AS Id, INSERTED.employee_id AS EmployeeId, INSERTED.ref_type AS RefType,
                   INSERTED.push_attempts AS Attempts, INSERTED.title AS Title,
                   COALESCE(INSERTED.shift_ends_utc, INSERTED.shift_starts_utc) AS ShiftReminderDueUtc
            """).ToListAsync(ct);
        var item = claimed.SingleOrDefault();
        if (item is null) return false;
        var pushBody = item.RefType switch
        {
            "explanation-review" => "Đơn giải trình đã được xử lý. Mở ứng dụng để xem kết quả.",
            _ => "Đơn nghỉ phép đã được xử lý. Mở ứng dụng để xem kết quả."
        };
        var pushTitle = item.ShiftReminderDueUtc.HasValue ? item.Title : PushTitle;
        var tag = item.ShiftReminderDueUtc.HasValue ? $"shift-{item.Id}" : $"leave-{item.Id}";

        var devices = await db.Database.SqlQuery<Device>($"""
            SELECT d.id AS Id, d.fcm_token AS Fid, d.updated_date AS UpdatedDate
            FROM dbo.device_tokens AS d
            JOIN dbo.refresh_tokens AS s ON s.id = d.session_id AND s.employee_id = d.employee_id
            JOIN dbo.employees AS e ON e.id = d.employee_id
            JOIN dbo.roles AS r ON r.id = e.role_id
            WHERE d.employee_id = {item.EmployeeId} AND d.deleted = 0 AND s.deleted = 0
              AND s.revoked_date IS NULL AND s.expires_date > SYSUTCDATETIME()
              AND e.deleted = 0 AND e.is_locked = 0 AND r.deleted = 0 AND r.role_code IN ('EMPLOYEE', 'MANAGER', 'HR')
            """).ToListAsync(ct);

        // A processed queue entry is not proof of delivery. Retry if no active device is registered.
        var retry = devices.Count == 0;
        if (retry)
            logger.LogWarning("Thông báo {NotificationId} chưa có thiết bị đăng ký đang hoạt động.", item.Id);
        using var sendTimeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        sendTimeout.CancelAfter(TimeSpan.FromSeconds(40));
        foreach (var device in devices)
        {
            var body = pushBody;
            TimeSpan? timeToLive = null;
            var apnsHeaders = new Dictionary<string, string> { ["apns-collapse-id"] = tag };
            if (item.ShiftReminderDueUtc is { } dueUtc)
            {
                // Recheck after claiming so changes made in Web Admin take effect before delivery.
                var currentBody = await db.Database.SqlQuery<string>($"""
                    SELECT s.notice_content AS Value
                    FROM dbo.notifications AS n
                    JOIN dbo.shift_reminder_events AS s ON s.assignment_id = n.ref_id
                        AND s.employee_id = n.employee_id AND s.ref_type = n.ref_type
                        AND s.due_utc = COALESCE(n.shift_ends_utc, n.shift_starts_utc)
                    WHERE n.id = {item.Id} AND n.deleted = 0 AND n.push_lease_id = {lease}
                      AND s.due_utc > SYSUTCDATETIME() AND s.can_send = 1
                    """).SingleOrDefaultAsync(ct);
                var expires = new DateTimeOffset(DateTime.SpecifyKind(dueUtc, DateTimeKind.Utc));
                timeToLive = expires - DateTimeOffset.UtcNow;
                if (currentBody is null || timeToLive <= TimeSpan.Zero)
                {
                    retry = false;
                    break;
                }
                body = currentBody;
                apnsHeaders["apns-expiration"] = expires.ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture);
            }

            try
            {
                await messaging.SendAsync(new Message
                {
                    Fid = device.Fid,
                    Notification = new Notification { Title = pushTitle, Body = body },
                    Data = new Dictionary<string, string> { ["type"] = item.RefType },
                    Android = new AndroidConfig
                    {
                        Notification = new AndroidNotification { Tag = tag },
                        TimeToLive = timeToLive
                    },
                    Apns = new ApnsConfig { Headers = apnsHeaders }
                }, sendTimeout.Token);
                logger.LogInformation("FCM đã tiếp nhận gửi thông báo {NotificationId}.", item.Id);
            }
            catch (FirebaseMessagingException error) when (error.MessagingErrorCode == MessagingErrorCode.Unregistered)
            {
                await db.Database.ExecuteSqlAsync($"""
                    UPDATE dbo.device_tokens SET deleted = 1, updated_date = SYSUTCDATETIME()
                    WHERE id = {device.Id} AND updated_date = {device.UpdatedDate}
                    """, ct);
            }
            catch (Exception error) when (!ct.IsCancellationRequested)
            {
                retry = true;
                logger.LogWarning("Gửi thông báo {NotificationId} thất bại ({ErrorType}).", item.Id, error.GetType().Name);
                if (sendTimeout.IsCancellationRequested) break;
            }
        }

        if (retry && item.Attempts < MaxAttempts)
        {
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.notifications
                SET push_lease_id = NULL, push_next_attempt = DATEADD(SECOND, {60 * item.Attempts}, SYSUTCDATETIME())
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

    private sealed record Device(long Id, string Fid, DateTime UpdatedDate);
    private sealed record PendingPush(long Id, long EmployeeId, string RefType, int Attempts,
        string Title, DateTime? ShiftReminderDueUtc);
}
