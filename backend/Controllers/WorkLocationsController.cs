using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Security.Cryptography;
using AttendanceApp.Data;
using AttendanceApp.Rules;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[Route("api/work-locations")]
public sealed class WorkLocationsController(AttendanceDbContext db, IConfiguration configuration)
    : WorkConfigurationController<WorkLocationInput, WorkLocationItem>(db)
{
    private protected override AuditedTable AuditTable => AuditedTable.WorkLocations;
    protected override string DuplicateMessage => "Tên điểm chấm công đã tồn tại.";
    protected override string InUseMessage => "Điểm chấm công đã được dùng để phân ca nên không thể xóa.";

    [HttpGet("{id:long:min(1)}/qr")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Qr(long id, CancellationToken ct)
    {
        var point = await FindQrLocation(id, ct);
        if (point is null) return NotFound();

        var now = DateTimeOffset.UtcNow;
        var code = AttendanceRules.CreateQr(id, point.Secret, now.ToUnixTimeMilliseconds());
        if (code is null)
            return Problem(statusCode: 409, detail: "Điểm chấm công chưa có khóa phát QR hợp lệ.");

        return Ok(new { point.Name, Code = code, ValidForSeconds = AttendanceRules.QrLifetimeSeconds });
    }

    [HttpPost("{id:long:min(1)}/qr/notify")]
    public async Task<IActionResult> NotifyQr(long id, CancellationToken ct)
    {
        if (!long.TryParse(User.FindFirst("sub")?.Value, out var actor) || actor <= 0) return Forbid();
        if (string.IsNullOrWhiteSpace(configuration["Firebase:ProjectId"]))
            return Problem(statusCode: 503, detail: "Backend chưa cấu hình Firebase để gửi thông báo đẩy.");

        var point = await FindQrLocation(id, ct);
        if (point is null) return NotFound();
        if (AttendanceRules.CreateQr(id, point.Secret, DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()) is null)
            return Problem(statusCode: 409, detail: "Điểm chấm công chưa có khóa phát QR hợp lệ.");

        var body = $"Mã QR đang hiển thị tại {point.Name}. Mở Chấm công để thực hiện.";
        const string sql = $$"""
            ;WITH eligible AS ({{QrAttendanceRecipients.ActiveShifts}})
            INSERT INTO dbo.notifications (employee_id, title, content, ref_type, ref_id, created_user, updated_user)
            SELECT eligible.employee_id, N'QR chấm công đã được phát', {0}, 'qr-attendance', {1}, {2}, {2}
            FROM eligible
            WHERE eligible.work_location_id = {1}
              AND NOT EXISTS (
                  SELECT 1 FROM dbo.notifications AS n WITH (UPDLOCK, HOLDLOCK)
                  WHERE n.employee_id = eligible.employee_id AND n.ref_type = 'qr-attendance'
                    AND n.ref_id = {1} AND n.deleted = 0
                    AND n.created_date > DATEADD(SECOND, -30, SYSUTCDATETIME())
              );
            SELECT @@ROWCOUNT AS [Value];
            """;
        var counts = await Db.Database.SqlQueryRaw<int>(sql, body, id, actor).ToListAsync(ct);
        return Ok(new { Queued = counts.Single() });
    }

    private Task<QrLocation?> FindQrLocation(long id, CancellationToken ct) =>
        Db.Database.SqlQuery<QrLocation>($"""
            SELECT location_name AS Name, qr_secret AS Secret
            FROM dbo.work_locations WHERE id = {id} AND deleted = 0
            """).SingleOrDefaultAsync(ct);

    private sealed record QrLocation(string Name, string? Secret);

    protected override IOrderedQueryable<WorkLocationItem> Search(string? keyword)
    {
        var locations = Db.Database.SqlQueryRaw<WorkLocationItem>("""
            SELECT l.id AS Id, l.location_name AS Name, l.address AS Address, l.latitude AS Latitude,
                   l.longitude AS Longitude, l.radius_m AS RadiusM, l.wifi_ssid AS WifiSsid, l.wifi_bssid AS WifiBssid,
                   (SELECT COUNT(*) FROM dbo.shift_assignments AS a WHERE a.work_location_id = l.id AND a.deleted = 0) AS AssignmentCount
            FROM dbo.work_locations AS l WHERE l.deleted = 0
            """);
        if (!string.IsNullOrEmpty(keyword))
            locations = locations.Where(l => l.Name.Contains(keyword) || (l.Address != null && l.Address.Contains(keyword)));
        return locations.OrderBy(l => l.Name).ThenBy(l => l.Id);
    }

    protected override FormattableString Insert(WorkLocationInput input, long actor)
    {
        var secret = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
        return $"""
            INSERT INTO dbo.work_locations (location_name, address, latitude, longitude, radius_m,
                                            wifi_ssid, wifi_bssid, qr_secret, created_user, updated_user)
            OUTPUT INSERTED.id AS [Value]
            VALUES ({input.Name.Trim()}, {OptionalText(input.Address)}, {Coordinate("@latitude", input.Latitude)}, {Coordinate("@longitude", input.Longitude)},
                    {input.RadiusM}, {OptionalText(input.WifiSsid)}, {OptionalText(input.WifiBssid)}, {secret}, {actor}, {actor})
            """;
    }

    protected override FormattableString Edit(long id, WorkLocationInput input, long actor) => $"""
        UPDATE dbo.work_locations
        SET location_name = {input.Name.Trim()}, address = {OptionalText(input.Address)},
            latitude = {Coordinate("@latitude", input.Latitude)}, longitude = {Coordinate("@longitude", input.Longitude)}, radius_m = {input.RadiusM},
            wifi_ssid = {OptionalText(input.WifiSsid)}, wifi_bssid = {OptionalText(input.WifiBssid)},
            updated_user = {actor}, updated_date = SYSUTCDATETIME()
        WHERE id = {id} AND deleted = 0
        """;

    protected override FormattableString DeleteUnused(long id, long actor) => $"""
        UPDATE dbo.work_locations SET deleted = 1, updated_user = {actor}, updated_date = SYSUTCDATETIME()
        WHERE id = {id} AND deleted = 0
          AND NOT EXISTS (SELECT 1 FROM dbo.shift_assignments WHERE work_location_id = {id})
        """;

    protected override FormattableString FindActive(long id) =>
        $"SELECT id AS [Value] FROM dbo.work_locations WHERE id = {id} AND deleted = 0";

    private static SqlParameter Coordinate(string name, decimal? coordinate) =>
        new(name, SqlDbType.Decimal)
        {
            Precision = 9,
            Scale = 6,
            Value = Math.Round(coordinate.GetValueOrDefault(), 6, MidpointRounding.AwayFromZero)
        };

    private static string? OptionalText(string? value) =>
        value?.Trim() is { Length: > 0 } text ? text : null;
}

public sealed class WorkLocationInput
{
    [Required, StringLength(150)] public string Name { get; init; } = "";
    [StringLength(300)] public string? Address { get; init; }
    [Required, Range(typeof(decimal), "-90", "90")] public decimal? Latitude { get; init; }
    [Required, Range(typeof(decimal), "-180", "180")] public decimal? Longitude { get; init; }
    [Range(1, int.MaxValue)] public int RadiusM { get; init; }
    [StringLength(100)] public string? WifiSsid { get; init; }
    [StringLength(50)] public string? WifiBssid { get; init; }
}

public sealed record WorkLocationItem(long Id, string Name, string? Address, decimal Latitude, decimal Longitude,
    int RadiusM, string? WifiSsid, string? WifiBssid, int AssignmentCount);
