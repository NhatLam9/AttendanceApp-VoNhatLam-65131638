using System.Globalization;
using System.Security.Claims;
using AttendanceApp.Auth;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using System.Security.Cryptography;
using System.Text;

namespace AttendanceApp.Controllers;

[ApiController]
[Route("api/auth")]
public sealed class AuthController(
    AttendanceDbContext db,
    TokenValidationParameters jwt,
    LoginAttemptTracker loginAttempts) : ControllerBase
{
    public const string LoginRateLimitPolicy = "auth-login";

    [HttpPost("login")]
    [EnableRateLimiting(LoginRateLimitPolicy)]
    [ProducesResponseType(StatusCodes.Status429TooManyRequests)]
    [ProducesResponseType(StatusCodes.Status423Locked)]
    [AllowAnonymous]
    public async Task<IActionResult> Login(LoginRequest request, CancellationToken ct)
    {
        var identifier = request.Username?.Trim();
        var lookupEmail = identifier?.Contains('@') == true;
        if (identifier is not { Length: > 0 and <= 150 } ||
            (!lookupEmail && identifier.Length > 50) ||
            request.Password is not { Length: > 0 and <= 128 } password)
        {
            return BadRequest();
        }

        var matches = await db.Database.SqlQuery<LoginEmployee>($"""
            SELECT TOP (2) e.id AS Id, e.username AS Username,
                   e.password_hash AS PasswordHash, r.role_code AS RoleCode,
                   e.is_locked AS IsLocked,
                   CAST(CASE WHEN e.username = {identifier} THEN 1 ELSE 0 END AS bit) AS UsernameMatched
            FROM dbo.employees AS e
            LEFT JOIN dbo.roles AS r ON r.id = e.role_id AND r.deleted = 0
            WHERE e.deleted = 0 AND (e.username = {identifier}
                OR ({lookupEmail} = 1 AND e.email COLLATE Latin1_General_100_CI_AS = {identifier}))
            ORDER BY UsernameMatched DESC, e.id
            """).ToListAsync(ct);

        var firstMatch = matches.FirstOrDefault();
        var employee = firstMatch is { RoleCode: not null } &&
            (firstMatch.UsernameMatched || matches.Count == 1) ? firstMatch : null;
        var attemptKey = employee is null ? $"unknown:{identifier.ToUpperInvariant()}"
            : $"employee:{employee.Id.ToString(CultureInfo.InvariantCulture)}";
        if (loginAttempts.RetryAfter(attemptKey) is { } remaining)
            return TemporarilyLocked(remaining);

        var verified = employee is not null && VerifyPassword(employee, password);
        if (loginAttempts.RecordResult(attemptKey, verified) is { } retryAfter)
            return TemporarilyLocked(retryAfter);

        if (!verified || employee?.RoleCode is not string roleCode)
            return Unauthorized();

        if (employee.IsLocked)
        {
            return Problem(statusCode: StatusCodes.Status423Locked,
                title: "Tài khoản đang bị khóa.");
        }

        var refreshToken = NewRefreshToken();
        var refreshHash = HashRefreshToken(refreshToken);

        var sessionIds = await db.Database.SqlQuery<long>($"""
            INSERT INTO dbo.refresh_tokens
                (employee_id, token_hash, expires_date, created_user, updated_user)
            OUTPUT INSERTED.id AS [Value]
            SELECT e.id, {refreshHash}, DATEADD(day, 7, SYSUTCDATETIME()), e.id, e.id
            FROM dbo.employees AS e WITH (HOLDLOCK)
            JOIN dbo.roles AS r WITH (HOLDLOCK) ON r.id = e.role_id
            WHERE e.id = {employee.Id} AND e.deleted = 0 AND e.is_locked = 0
              AND r.deleted = 0 AND r.role_code = {roleCode}
              AND (e.username = {identifier}
                OR ({lookupEmail} = 1 AND e.email COLLATE Latin1_General_100_CI_AS = {identifier}))
              AND e.password_hash COLLATE Latin1_General_100_BIN2 = {employee.PasswordHash}
            """).ToListAsync(ct);

        if (sessionIds.Count == 0)
        {
            return Unauthorized();
        }

        return Ok(CreateTokenPair(
            employee.Id, employee.Username, roleCode, refreshToken, sessionIds.Single()));
    }

    private static bool VerifyPassword(LoginEmployee employee, string password)
    {
        if (employee.PasswordHash == "DEV_PLACEHOLDER_SET_BY_BACKEND")
            return false;

        try
        {
            return new PasswordHasher<string>().VerifyHashedPassword(
                employee.Username, employee.PasswordHash, password) != PasswordVerificationResult.Failed;
        }
        catch (FormatException)
        {
            return false;
        }
    }

    private ObjectResult TemporarilyLocked(TimeSpan retryAfter)
    {
        Response.Headers.RetryAfter = Math.Max(1, (int)Math.Ceiling(retryAfter.TotalSeconds))
            .ToString(CultureInfo.InvariantCulture);
        return Problem(statusCode: StatusCodes.Status423Locked,
            title: "Tài khoản đang tạm khóa đăng nhập.",
            detail: "Vui lòng chờ hết thời gian khóa rồi thử lại.");
    }

    [HttpGet("me")]
    [Authorize]
    public async Task<IActionResult> Me(CancellationToken ct)
    {
        var employeeId = User.FindFirst("sub")?.Value;
        if (!long.TryParse(employeeId, out var id) || id <= 0) return Forbid();

        var profile = await db.Database.SqlQuery<EmployeeProfileDetails>($"""
            SELECT e.full_name AS FullName, e.employee_code AS EmployeeCode,
                   d.department_name AS DepartmentName, p.position_name AS PositionName
            FROM dbo.employees AS e
            LEFT JOIN dbo.departments AS d ON d.id = e.department_id AND d.deleted = 0
            LEFT JOIN dbo.positions AS p ON p.id = e.position_id AND p.deleted = 0
            WHERE e.id = {id} AND e.deleted = 0 AND e.is_locked = 0
            """).SingleOrDefaultAsync(ct);
        if (profile is null) return Unauthorized();

        return Ok(new
        {
            employeeId,
            username = User.Identity?.Name,
            role = User.FindFirst("role")?.Value,
            permissions = User.FindAll(WebPermissions.Claim).Select(claim => claim.Value),
            profile.FullName,
            profile.EmployeeCode,
            profile.DepartmentName,
            profile.PositionName
        });
    }

    private sealed record EmployeeProfileDetails(
        string FullName, string EmployeeCode, string? DepartmentName, string? PositionName);

    [HttpPost("refresh")]
[AllowAnonymous]
public async Task<IActionResult> Refresh(RefreshRequest request, CancellationToken ct)
{
    if (request.RefreshToken is not { Length: 64 } oldToken)
    {
        return Unauthorized();
    }

    var oldHash = HashRefreshToken(oldToken);

    var session = await db.Database.SqlQuery<RefreshSession>($"""
        SELECT t.id AS SessionId, e.id AS EmployeeId,
               e.username AS Username, r.role_code AS RoleCode
        FROM dbo.refresh_tokens AS t
        JOIN dbo.employees AS e ON e.id = t.employee_id
        JOIN dbo.roles AS r ON r.id = e.role_id
        WHERE t.token_hash = {oldHash}
          AND t.revoked_date IS NULL
          AND t.expires_date > SYSUTCDATETIME()
          AND t.deleted = 0
          AND e.deleted = 0
          AND e.is_locked = 0
          AND r.deleted = 0
        """).SingleOrDefaultAsync(ct);

    if (session is null)
    {
        return Unauthorized();
    }

    var newToken = NewRefreshToken();
    var newHash = HashRefreshToken(newToken);
    var tokens = CreateTokenPair(
        session.EmployeeId, session.Username, session.RoleCode, newToken, session.SessionId);

    var updated = await db.Database.ExecuteSqlAsync($"""
        UPDATE dbo.refresh_tokens
        SET token_hash = {newHash},
            updated_date = SYSUTCDATETIME(),
            updated_user = employee_id
        WHERE id = {session.SessionId}
          AND token_hash = {oldHash}
          AND revoked_date IS NULL
          AND expires_date > SYSUTCDATETIME()
          AND deleted = 0
        """, ct);

    if (updated != 1)
    {
        return Unauthorized();
    }

    return Ok(tokens);
}

[HttpPost("logout")]
[AllowAnonymous]
public async Task<IActionResult> Logout(RefreshRequest request, CancellationToken ct)
{
    if (request.RefreshToken is not { Length: 64 } refreshToken)
    {
        return BadRequest();
    }

    var hash = HashRefreshToken(refreshToken);

    await db.Database.ExecuteSqlAsync($"""
        UPDATE dbo.refresh_tokens
        SET revoked_date = SYSUTCDATETIME(),
            updated_date = SYSUTCDATETIME(),
            updated_user = employee_id
        WHERE token_hash = {hash}
          AND revoked_date IS NULL
          AND deleted = 0
        """, ct);

    return NoContent();
}

private static string NewRefreshToken() =>
    Convert.ToHexString(RandomNumberGenerator.GetBytes(32));

private static string HashRefreshToken(string token) =>
    Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(token)));

private AuthTokens CreateTokenPair(
    long employeeId, string username, string roleCode, string refreshToken, long sessionId)
{
    const int expiresIn = 900;
    var now = DateTime.UtcNow;

    var accessToken = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
    {
        Issuer = jwt.ValidIssuer,
        Audience = jwt.ValidAudience,
        IssuedAt = now,
        NotBefore = now,
        Expires = now.AddSeconds(expiresIn),
        SigningCredentials = new SigningCredentials(
            jwt.IssuerSigningKey, SecurityAlgorithms.HmacSha256),
        Subject = new ClaimsIdentity(
        [
            new Claim("sub", employeeId.ToString(CultureInfo.InvariantCulture)),
            new Claim("sid", sessionId.ToString(CultureInfo.InvariantCulture)),
            new Claim("preferred_username", username),
            new Claim("role", roleCode),
            new Claim("jti", Guid.NewGuid().ToString("N"))
        ])
    });

    return new AuthTokens(accessToken, refreshToken, expiresIn);
    }
}

public sealed record LoginRequest(string? Username, string? Password);

public sealed record LoginEmployee(
    long Id, string Username, string PasswordHash, string? RoleCode, bool IsLocked, bool UsernameMatched);

public sealed record RefreshRequest(string? RefreshToken);

public sealed record RefreshSession(
    long SessionId,
    long EmployeeId,
    string Username,
    string RoleCode);

public sealed record AuthTokens(
    string AccessToken,
    string RefreshToken,
    int ExpiresIn);
