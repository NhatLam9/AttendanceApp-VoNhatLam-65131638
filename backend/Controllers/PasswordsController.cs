using System.ComponentModel.DataAnnotations;
using System.Data;
using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Route("api/auth/password")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
[EnableRateLimiting(RateLimitPolicy)]
public sealed class PasswordsController(
    AttendanceDbContext db, PasswordEmailQueue queue, PasswordEmailSender email) : ControllerBase
{
    public const string RateLimitPolicy = "account-password";
    private static readonly PasswordHasher<string> Hasher = new();

    private const int MaxCodeAttempts = 5;
    private static readonly System.Collections.Concurrent.ConcurrentDictionary<string, int> FailedCodes = new();

    [HttpPost("change")]
    [Authorize]
    public async Task<IActionResult> Change(ChangePasswordInput input, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0)
            return Forbid();

        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.ReadCommitted, ct);
            var employee = await FindActive(employeeId, null, null, ct);
            if (employee is null) return Unauthorized();
            if (!VerifyPassword(employee, input.CurrentPassword))
                return Problem(statusCode: 400, detail: "Mật khẩu hiện tại không đúng.");
            if (input.CurrentPassword == input.NewPassword)
                return Problem(statusCode: 400, detail: "Mật khẩu mới phải khác mật khẩu hiện tại.");

            await SavePassword(employee, input.NewPassword, "CHANGE_PASSWORD", ct);
            await transaction.CommitAsync(ct);
            return Changed(employee);
        }
        catch (SqlException error) when (error.Number is 1205 or 1222)
        {
            return Problem(statusCode: 409, detail: "Tài khoản đang được cập nhật. Vui lòng thử lại.");
        }
    }

    [HttpPost("forgot")]
    [AllowAnonymous]
    public IActionResult Forgot(ForgotPasswordInput input)
    {
        if (!email.Configured || !queue.TryQueue(new RecoveryEmailJob(input.Email.Trim(), input.Username?.Trim())))
            return Problem(statusCode: 503, detail: "Tạm thời không thể gửi email đặt lại mật khẩu.");
        return Accepted();
    }

    [HttpPost("reset")]
    [AllowAnonymous]
    public async Task<IActionResult> Reset(ResetPasswordInput input, CancellationToken ct)
    {
        try
        {
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.ReadCommitted, ct);
            var employee = await FindActive(null, input.Username?.Trim(), input.Email?.Trim(), ct);
            if (employee?.ActiveResetHash is not string hash || !PasswordRecoveryToken.Verify(input.Code, hash))
            {
                // Sai 5 lần thì hủy mã; phải chờ 15 phút mới xin được mã mới.
                if (employee?.ActiveResetHash is string active &&
                    FailedCodes.AddOrUpdate(active, 1, (_, count) => count + 1) >= MaxCodeAttempts)
                {
                    await db.Database.ExecuteSqlAsync($"""
                        UPDATE dbo.employees
                        SET password_reset_hash = NULL,
                            password_reset_expires_date = DATEADD(minute, 29, SYSUTCDATETIME()),
                            updated_date = SYSUTCDATETIME(), updated_user = 0
                        WHERE id = {employee.Id}
                        """, ct);
                    await transaction.CommitAsync(ct);
                }
                return Problem(statusCode: 400, detail: "Mã đặt lại không hợp lệ hoặc đã hết hạn.");
            }

            if (VerifyPassword(employee, input.NewPassword))
                return Problem(statusCode: 400, detail: "Mật khẩu mới phải khác mật khẩu hiện tại.");

            await SavePassword(employee, input.NewPassword, "RESET_PASSWORD", ct);
            await transaction.CommitAsync(ct);
            return Changed(employee);
        }
        catch (SqlException error) when (error.Number is 1205 or 1222)
        {
            return Problem(statusCode: 409, detail: "Tài khoản đang được cập nhật. Vui lòng thử lại.");
        }
    }

    private Task<PasswordAccount?> FindActive(long? employeeId, string? username, string? registeredEmail,
        CancellationToken ct) =>
        db.Database.SqlQuery<PasswordAccount>($"""
            SELECT e.id AS Id, e.username AS Username, e.email AS Email, e.password_hash AS PasswordHash,
                   CASE WHEN e.password_reset_expires_date > SYSUTCDATETIME() THEN e.password_reset_hash END AS ActiveResetHash
            FROM dbo.employees AS e WITH (UPDLOCK)
            JOIN dbo.roles AS r ON r.id = e.role_id AND r.deleted = 0
            WHERE e.deleted = 0 AND e.is_locked = 0
              AND (e.id = {employeeId}
                OR ({registeredEmail} IS NULL AND e.username = {username})
                OR (e.email COLLATE Latin1_General_100_CI_AS = {registeredEmail}
                    AND ({username} IS NULL OR e.username = {username})
                    AND NOT EXISTS (
                        SELECT 1 FROM dbo.employees AS duplicate
                        WHERE duplicate.deleted = 0 AND duplicate.id <> e.id
                          AND duplicate.email COLLATE Latin1_General_100_CI_AS = {registeredEmail}
                    )))
            """).SingleOrDefaultAsync(ct);

    private async Task SavePassword(PasswordAccount employee, string password, string action, CancellationToken ct)
    {
        var hash = Hasher.HashPassword(employee.Username, password);
        await db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.employees
            SET password_hash = {hash}, password_reset_hash = NULL, password_reset_expires_date = NULL,
                updated_user = {employee.Id}, updated_date = SYSUTCDATETIME()
            WHERE id = {employee.Id}
            """, ct);
        await db.Database.ExecuteSqlAsync($"""
            UPDATE dbo.refresh_tokens
            SET revoked_date = SYSUTCDATETIME(), updated_date = SYSUTCDATETIME(), updated_user = {employee.Id}
            WHERE employee_id = {employee.Id} AND deleted = 0 AND revoked_date IS NULL
            """, ct);
        await db.WriteAuditAsync(HttpContext, employee.Id, action, AuditedTable.Employees, employee.Id, null, null, ct);
    }

    private IActionResult Changed(PasswordAccount employee) =>
        Ok(new { emailQueued = email.Configured && queue.TryQueue(new ChangedPasswordEmailJob(employee.Username, employee.Email)) });

    private static bool VerifyPassword(PasswordAccount employee, string password)
    {
        if (employee.PasswordHash == "DEV_PLACEHOLDER_SET_BY_BACKEND") return false;
        try
        {
            return Hasher.VerifyHashedPassword(employee.Username, employee.PasswordHash, password)
                != PasswordVerificationResult.Failed;
        }
        catch (FormatException)
        {
            return false;
        }
    }

    private sealed record PasswordAccount(long Id, string Username, string? Email, string PasswordHash, string? ActiveResetHash);
}

public abstract class NewPasswordInput
{
    [Required(ErrorMessage = "Nhập mật khẩu mới.")]
    [StringLength(128, MinimumLength = 8, ErrorMessage = "Mật khẩu mới phải có từ 8 đến 128 ký tự.")]
    public string NewPassword { get; init; } = "";

    [Required(ErrorMessage = "Xác nhận mật khẩu mới.")]
    [Compare(nameof(NewPassword), ErrorMessage = "Xác nhận mật khẩu không khớp.")]
    public string ConfirmPassword { get; init; } = "";
}

public sealed class ChangePasswordInput : NewPasswordInput
{
    [Required(ErrorMessage = "Nhập mật khẩu hiện tại."), StringLength(128)]
    public string CurrentPassword { get; init; } = "";
}

public sealed class ForgotPasswordInput
{
    [Required, EmailAddress, StringLength(150)] public string Email { get; init; } = "";
    [StringLength(50)] public string? Username { get; init; }
}

public sealed class ResetPasswordInput : NewPasswordInput, IValidatableObject
{
    [EmailAddress, StringLength(150)] public string? Email { get; init; }
    [StringLength(50)] public string? Username { get; init; }
    [Required, RegularExpression("^[0-9]{6}$", ErrorMessage = "Mã đặt lại gồm 6 chữ số.")]
    public string Code { get; init; } = "";

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (string.IsNullOrWhiteSpace(Email) && string.IsNullOrWhiteSpace(Username))
            yield return new ValidationResult("Nhập email đăng ký.", [nameof(Email)]);
    }
}
