using System.Globalization;
using System.Security.Claims;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

namespace AttendanceApp.Controllers;

[ApiController]
[Route("api/auth")]
public sealed class AuthController(
    AttendanceDbContext db,
    TokenValidationParameters jwt) : ControllerBase
{
    [HttpPost("login")]
    [AllowAnonymous]
    public async Task<IActionResult> Login(LoginRequest request, CancellationToken ct)
    {
        var username = request.Username?.Trim();
        if (username is not { Length: > 0 and <= 50 } ||
            request.Password is not { Length: > 0 and <= 128 } password)
        {
            return BadRequest();
        }

        var employee = await db.Database.SqlQuery<LoginEmployee>($"""
            SELECT e.id AS Id, e.username AS Username,
                   e.password_hash AS PasswordHash, r.role_code AS RoleCode
            FROM dbo.employees AS e
            JOIN dbo.roles AS r ON r.id = e.role_id AND r.deleted = 0
            WHERE e.username = {username}
              AND e.deleted = 0
              AND e.is_locked = 0
            """).SingleOrDefaultAsync(ct);

        if (employee is null ||
            employee.PasswordHash == "DEV_PLACEHOLDER_SET_BY_BACKEND")
        {
            return Unauthorized();
        }

        var hasher = new PasswordHasher<string>();
        PasswordVerificationResult verification;

        try
        {
            verification = hasher.VerifyHashedPassword(
                employee.Username, employee.PasswordHash, password);
        }
        catch (FormatException)
        {
            return Unauthorized();
        }

        if (verification == PasswordVerificationResult.Failed)
        {
            return Unauthorized();
        }

        var now = DateTime.UtcNow;
        var expires = now.AddMinutes(15);

        var token = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = jwt.ValidIssuer,
            Audience = jwt.ValidAudience,
            IssuedAt = now,
            NotBefore = now,
            Expires = expires,
            SigningCredentials = new SigningCredentials(
                jwt.IssuerSigningKey, SecurityAlgorithms.HmacSha256),
            Subject = new ClaimsIdentity(
            [
                new Claim("sub", employee.Id.ToString(CultureInfo.InvariantCulture)),
                new Claim("preferred_username", employee.Username),
                new Claim("role", employee.RoleCode),
                new Claim("jti", Guid.NewGuid().ToString("N"))
            ])
        });

        return Ok(new { accessToken = token, expiresIn = 900 });
    }

    [HttpGet("me")]
    [Authorize]
    public IActionResult Me() => Ok(new
    {
        employeeId = User.FindFirst("sub")?.Value,
        username = User.Identity?.Name,
        role = User.FindFirst("role")?.Value
    });
}

public sealed record LoginRequest(string? Username, string? Password);

public sealed record LoginEmployee(
    long Id, string Username, string PasswordHash, string RoleCode);