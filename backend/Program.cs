using AttendanceApp.Data;
using Microsoft.EntityFrameworkCore;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.IdentityModel.Tokens;

QuestPDF.Settings.License = QuestPDF.Infrastructure.LicenseType.Community;

var builder = WebApplication.CreateBuilder(args);

// Add services to the container.
builder.Services.AddControllers();
// Learn more about configuring OpenAPI at https://aka.ms/aspnet/openapi
builder.Services.AddOpenApi();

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
    });

builder.Services.AddAuthorization();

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
    });
}

app.UseHttpsRedirection();

app.UseAuthentication();

app.UseAuthorization();

app.MapControllers();

app.Run();
