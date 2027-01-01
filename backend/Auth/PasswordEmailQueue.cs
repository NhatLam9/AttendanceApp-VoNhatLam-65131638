using System.Threading.Channels;
using AttendanceApp.Data;
using MailKit.Net.Smtp;
using MailKit.Security;
using Microsoft.EntityFrameworkCore;
using MimeKit;

namespace AttendanceApp.Auth;

internal abstract record PasswordEmailJob;
internal sealed record RecoveryEmailJob(string Email, string? Username) : PasswordEmailJob;
internal sealed record ChangedPasswordEmailJob(string Username, string? Email) : PasswordEmailJob;

public sealed class PasswordEmailQueue
{
    private readonly Channel<PasswordEmailJob> channel = Channel.CreateBounded<PasswordEmailJob>(
        new BoundedChannelOptions(100) { SingleReader = true });

    internal bool TryQueue(PasswordEmailJob job) => channel.Writer.TryWrite(job);
    internal IAsyncEnumerable<PasswordEmailJob> Read(CancellationToken ct) => channel.Reader.ReadAllAsync(ct);
}

public sealed class PasswordEmailSender(IConfiguration configuration)
{
    private readonly string? host = configuration["PasswordEmail:Host"];
    private readonly string? username = configuration["PasswordEmail:Username"];
    private readonly string? password = configuration["PasswordEmail:Password"];
    private readonly string? from = configuration["PasswordEmail:From"] ?? configuration["PasswordEmail:Username"];
    private readonly int port = configuration.GetValue("PasswordEmail:Port", 587);
    private readonly bool implicitTls = configuration.GetValue("PasswordEmail:ImplicitTls", false);

    public string AdminAddress { get; } =
        configuration["PasswordEmail:AdminAddress"] ?? "vonhatlam1805@gmail.com";

    public bool Configured => !string.IsNullOrWhiteSpace(host) && port is > 0 and <= 65535 &&
        !string.IsNullOrWhiteSpace(username) && !string.IsNullOrWhiteSpace(password) &&
        MailboxAddress.TryParse(from, out _);

    public static bool ValidAddress(string? address) => MailboxAddress.TryParse(address, out _);

    public async Task SendAsync(string to, string subject, string message, CancellationToken ct)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(12));
        var token = timeout.Token;
        using var smtp = new SmtpClient();
        using var mail = new MimeMessage();
        mail.From.Add(MailboxAddress.Parse(from!));
        mail.To.Add(MailboxAddress.Parse(to));
        mail.Subject = subject;
        mail.Body = new TextPart("plain") { Text = message };
        await smtp.ConnectAsync(host!, port, implicitTls ? SecureSocketOptions.SslOnConnect : SecureSocketOptions.StartTls, token);
        await smtp.AuthenticateAsync(username!, password!, token);
        var result = await smtp.SendAsync(FormatOptions.Default, new MailKit.SendRequest(mail), token);
        if (!result.AcceptedRecipients.Any())
            throw new InvalidOperationException("The SMTP server rejected the recipient.");
    }
}

internal sealed class PasswordEmailWorker(
    PasswordEmailQueue queue, PasswordEmailSender email, IServiceScopeFactory scopes,
    ILogger<PasswordEmailWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await foreach (var job in queue.Read(stoppingToken))
        {
            try
            {
                if (job is RecoveryEmailJob recovery)
                    await SendRecovery(recovery, stoppingToken);
                else if (job is ChangedPasswordEmailJob change)
                    await SendNotice(change, stoppingToken);
            }
            catch (Exception error) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogWarning("Password email job failed ({ErrorType}).", error.GetType().Name);
            }
        }
    }

    private async Task SendRecovery(RecoveryEmailJob job, CancellationToken ct)
    {
        await using var scope = scopes.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AttendanceDbContext>();
        var token = PasswordRecoveryToken.Create();
        var hash = PasswordRecoveryToken.Hash(token);

        var recipients = await db.Database.SqlQuery<RecoveryRecipient>($"""
            UPDATE e
            SET password_reset_hash = {hash}, password_reset_expires_date = DATEADD(minute, 15, SYSUTCDATETIME()),
                updated_date = SYSUTCDATETIME(), updated_user = 0
            OUTPUT INSERTED.id AS Id, INSERTED.username AS Username, INSERTED.email AS Email
            FROM dbo.employees AS e
            JOIN dbo.roles AS r ON r.id = e.role_id AND r.deleted = 0
            WHERE e.email COLLATE Latin1_General_100_CI_AS = {job.Email}
              AND e.deleted = 0 AND e.is_locked = 0
              AND ({job.Username} IS NULL OR e.username = {job.Username})
              AND NOT EXISTS (
                  SELECT 1 FROM dbo.employees AS duplicate
                  WHERE duplicate.deleted = 0 AND duplicate.id <> e.id
                    AND duplicate.email COLLATE Latin1_General_100_CI_AS = {job.Email}
              )
              AND (e.password_reset_expires_date IS NULL
                OR e.password_reset_expires_date <= DATEADD(minute, 14, SYSUTCDATETIME()))
            """).ToListAsync(ct);

        var recipient = recipients.SingleOrDefault();
        if (recipient is null || !PasswordEmailSender.ValidAddress(recipient.Email)) return;
        try
        {
            await email.SendAsync(recipient.Email, "Mã đặt lại mật khẩu Chấm công",
                $"Mã đặt lại mật khẩu:\n\n{token}\n\nMã có hiệu lực 15 phút và chỉ dùng một lần. " +
                "Nếu bạn không yêu cầu, hãy bỏ qua email này.", ct);
        }
        catch when (!ct.IsCancellationRequested)
        {
            await db.Database.ExecuteSqlAsync($"""
                UPDATE dbo.employees
                SET password_reset_hash = NULL, password_reset_expires_date = NULL,
                    updated_date = SYSUTCDATETIME(), updated_user = 0
                WHERE id = {recipient.Id} AND password_reset_hash = {hash}
                """, ct);
            throw;
        }

        var adminAddress = email.AdminAddress;
        if (PasswordEmailSender.ValidAddress(adminAddress))
        {
            await TrySendNotice(
                adminAddress,
                "Yêu cầu đặt lại mật khẩu tài khoản Chấm công",
                $"Tài khoản {recipient.Username} đã gửi yêu cầu đặt lại mật khẩu. " +
                "Mã đặt lại đã được gửi đến email đăng ký của tài khoản. " +
                "Mật khẩu sẽ chỉ thay đổi khi người dùng hoàn tất đặt lại.",
                ct);
        }
    }

    private async Task SendNotice(ChangedPasswordEmailJob job, CancellationToken ct)
    {
        var recipients = new[] { job.Email, email.AdminAddress }
            .Where(PasswordEmailSender.ValidAddress)
            .Distinct(StringComparer.OrdinalIgnoreCase);
        foreach (var address in recipients)
        {
            await TrySendNotice(address!, "Thông báo mật khẩu tài khoản Chấm công đã thay đổi",
                $"Mật khẩu của tài khoản {job.Username} đã được thay đổi. Các phiên đăng nhập cũ đã bị thu hồi. " +
                "Nếu thay đổi này ngoài dự kiến, hãy liên hệ quản trị hệ thống.", ct);
        }
    }

    private async Task TrySendNotice(string address, string subject, string message, CancellationToken ct)
    {
        try
        {
            await email.SendAsync(address, subject, message, ct);
        }
        catch (Exception error) when (!ct.IsCancellationRequested)
        {
            logger.LogWarning("Password notice delivery failed ({ErrorType}).", error.GetType().Name);
        }
    }

    private sealed record RecoveryRecipient(long Id, string Username, string Email);
}
