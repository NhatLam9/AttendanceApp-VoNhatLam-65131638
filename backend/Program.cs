using System.Security.Claims;
using System.Globalization;
using System.Threading.RateLimiting;
using AttendanceApp.Auth;
using AttendanceApp.Controllers;
using AttendanceApp.Data;
using AttendanceApp.Notifications;
using FirebaseAdmin;
using FirebaseAdmin.Messaging;
using Google.Apis.Auth.OAuth2;
using Microsoft.EntityFrameworkCore;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

QuestPDF.Settings.License = QuestPDF.Infrastructure.LicenseType.Community;

var builder = WebApplication.CreateBuilder(args);

// Add services to the container.
builder.Services.AddControllers();
// Learn more about configuring OpenAPI at https://aka.ms/aspnet/openapi
builder.Services.AddOpenApi();
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddSingleton<LoginAttemptTracker>();
builder.Services.AddSingleton<PasswordEmailQueue>();
builder.Services.AddSingleton<PasswordEmailSender>();
builder.Services.AddHostedService<PasswordEmailWorker>();
builder.Services.AddHostedService<LeaveReviewEmailWorker>();
builder.Services.AddHostedService<ShiftReminderWorker>();

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy(AuthController.LoginRateLimitPolicy, context => AccountRateLimit(context, 10));
    options.AddPolicy(PasswordsController.RateLimitPolicy, context => AccountRateLimit(context, 8));

    static RateLimitPartition<string> AccountRateLimit(HttpContext context, int limit)
    {
        var address = context.Connection.RemoteIpAddress;
        if (address?.IsIPv4MappedToIPv6 == true) address = address.MapToIPv4();

        return RateLimitPartition.GetFixedWindowLimiter(address?.ToString() ?? "unknown", _ =>
            new FixedWindowRateLimiterOptions
            {
                PermitLimit = limit,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            });
    }

    options.OnRejected = async (context, _) =>
    {
        if (context.Lease.TryGetMetadata(MetadataName.RetryAfter, out var retryAfter))
        {
            context.HttpContext.Response.Headers.RetryAfter =
                Math.Max(1, (int)Math.Ceiling(retryAfter.TotalSeconds)).ToString(CultureInfo.InvariantCulture);
        }

        await Results.Problem(statusCode: StatusCodes.Status429TooManyRequests,
            title: "Quá nhiều yêu cầu.",
            detail: "Vui lòng chờ một lúc rồi thử lại.").ExecuteAsync(context.HttpContext);
    };
});

var connectionString = builder.Configuration.GetConnectionString("AttendanceDb")
    ?? throw new InvalidOperationException("Thiếu cấu hình ConnectionStrings:AttendanceDb.");

builder.Services.AddDbContext<AttendanceDbContext>(options =>
    options.UseSqlServer(connectionString));

var signingKey = builder.Configuration["Jwt:SigningKey"]
    ?? throw new InvalidOperationException("Thiếu cấu hình Jwt:SigningKey.");

var jwtValidation = new TokenValidationParameters
{
    IssuerSigningKey = new SymmetricSecurityKey(Convert.FromBase64String(signingKey)),
    ValidAlgorithms = [SecurityAlgorithms.HmacSha256],
    ValidIssuer = "AttendanceApp",
    ValidAudience = "AttendanceApp.Api",
    ValidateIssuerSigningKey = true,
    ValidateIssuer = true,
    ValidateAudience = true,
    ValidateLifetime = true,
    ClockSkew = TimeSpan.FromSeconds(30),
    NameClaimType = "preferred_username",
    RoleClaimType = "role"
};

builder.Services.AddSingleton(jwtValidation);
builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.TokenValidationParameters = jwtValidation;
        options.Events = new JwtBearerEvents
        {
            OnTokenValidated = async context =>
            {
                var principal = context.Principal;
                var role = principal?.FindFirst("role")?.Value;
                if (!long.TryParse(principal?.FindFirst("sid")?.Value, out var sessionId) || sessionId <= 0 ||
                    !long.TryParse(principal?.FindFirst("sub")?.Value, out var employeeId) || employeeId <= 0 ||
                    string.IsNullOrEmpty(role))
                {
                    context.Fail("Invalid session claims");
                    return;
                }

                var db = context.HttpContext.RequestServices.GetRequiredService<AttendanceDbContext>();
                var active = await db.Database.SqlQuery<SessionWebAccess>($"""
                    SELECT t.id AS Id, r.web_permissions AS WebPermissions
                    FROM dbo.refresh_tokens AS t
                    JOIN dbo.employees AS e ON e.id = t.employee_id
                    JOIN dbo.roles AS r ON r.id = e.role_id
                    WHERE t.id = {sessionId} AND t.employee_id = {employeeId}
                      AND t.deleted = 0 AND t.revoked_date IS NULL AND t.expires_date > SYSUTCDATETIME()
                      AND e.deleted = 0 AND e.is_locked = 0 AND r.deleted = 0 AND r.role_code = {role}
                    """).SingleOrDefaultAsync(context.HttpContext.RequestAborted);
                if (active is null || principal?.Identity is not ClaimsIdentity)
                {
                    context.Fail("Session is no longer active");
                    return;
                }

                var grants = WebPermissions.Resolve(role, active.WebPermissions);
                principal.AddIdentity(new ClaimsIdentity(grants.Select(key => new Claim(WebPermissions.Claim, key))));
            }
        };
    });

builder.Services.AddAuthorization(WebPermissions.AddPolicies);

if (builder.Configuration["Firebase:ProjectId"]?.Trim() is { Length: > 0 } firebaseProject)
{
    builder.Services.AddSingleton(_ => FirebaseApp.Create(new AppOptions
    {
        ProjectId = firebaseProject,
        Credential = GoogleCredential.GetApplicationDefault()
    }));
    builder.Services.AddSingleton(services => FirebaseMessaging.GetMessaging(services.GetRequiredService<FirebaseApp>()));
    builder.Services.AddHostedService<LeavePushWorker>();
}

var app = builder.Build();

// Configure the HTTP request pipeline.
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();

    app.MapGet("/health/db", async (AttendanceDbContext db, CancellationToken ct) => {
    if (!await db.Database.CanConnectAsync(ct))
    {
        return Results.StatusCode(503);
    }

    return Results.Ok(new { status = "connected" });
    });

    app.MapGet("/dev/roles", async (AttendanceDbContext db, CancellationToken ct) => {
        var roles = await db.Database.SqlQueryRaw<RoleSummary>(
            """
            SELECT id AS Id, role_code AS Code, role_name AS Name
            FROM dbo.roles
            WHERE deleted = 0
            ORDER BY id
            """)
            .ToListAsync(ct);

        return Results.Ok(roles);
    }).RequireAuthorization(policy => policy.RequireRole("ADMIN"));
}

app.UseHttpsRedirection();

app.UseRouting();
app.UseRateLimiter();

app.UseAuthentication();

app.UseAuthorization();

app.MapControllers();

app.Run();
