using System.Buffers;
using System.ComponentModel.DataAnnotations;
using System.Data;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Serialization;
using AttendanceApp.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AttendanceApp.Controllers;

[ApiController]
[Authorize(Roles = "EMPLOYEE")]
[Route("api/me/attendance")]
public sealed class MyAttendanceController(AttendanceDbContext db, IConfiguration configuration) : ControllerBase
{
    private bool RequiresQr => configuration.GetValue<bool>("Attendance:RequireQr");

    [HttpGet]
    public async Task<ActionResult<AttendanceToday>> Today(CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();

        var vietnamNow = DateTimeOffset.UtcNow.ToOffset(TimeSpan.FromHours(7));
        var workDate = DateOnly.FromDateTime(vietnamNow.DateTime);
        var rows = await db.Database.SqlQuery<AttendanceShift>($"""
            SELECT a.id AS Id, s.shift_name AS ShiftName, s.start_time AS StartTime, s.end_time AS EndTime,
                   l.location_name AS LocationName, l.address AS Address, l.latitude AS LocationLatitude,
                   l.longitude AS LocationLongitude, l.radius_m AS LocationRadiusMeters,
                   ci.check_time AS CheckInUtc, ci.status AS CheckInStatus, ci.late_minutes AS LateMinutes,
                   co.check_time AS CheckOutUtc, co.status AS CheckOutStatus
            FROM dbo.shift_assignments AS a
            JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
            JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
            OUTER APPLY (
                SELECT TOP (1) log.check_time, log.status, log.late_minutes
                FROM dbo.attendance_logs AS log
                WHERE log.shift_assignment_id = a.id AND log.employee_id = a.employee_id
                  AND log.check_type = 'IN' AND log.deleted = 0
                ORDER BY log.check_time, log.id
            ) AS ci
            OUTER APPLY (
                SELECT TOP (1) log.check_time, log.status
                FROM dbo.attendance_logs AS log
                WHERE log.shift_assignment_id = a.id AND log.employee_id = a.employee_id
                  AND log.check_type = 'OUT' AND log.deleted = 0
                ORDER BY log.check_time, log.id
            ) AS co
            WHERE a.employee_id = {employeeId} AND a.work_date = {workDate} AND a.deleted = 0
            """).OrderBy(row => row.StartTime).ThenBy(row => row.Id).ToListAsync(ct);

        return new AttendanceToday(workDate, RequiresQr, rows.Select(row => new AttendanceShiftStatus(
            row.Id, row.ShiftName, row.StartTime, row.EndTime, row.LocationName, row.Address,
            row.LocationLatitude, row.LocationLongitude, row.LocationRadiusMeters,
            row.CheckInUtc is DateTime checkIn && row.CheckInStatus is string inStatus
                ? new AttendancePunch(inStatus, AsUtc(checkIn), row.LateMinutes.GetValueOrDefault()) : null,
            row.CheckOutUtc is DateTime checkOut && row.CheckOutStatus is string outStatus
                ? new AttendancePunch(outStatus, AsUtc(checkOut), 0) : null,
            TimeOnly.FromDateTime(vietnamNow.DateTime) < row.EndTime)).ToList());
    }

    [HttpPost("{assignmentId:long:min(1)}")]
    public async Task<ActionResult<AttendancePunch>> Punch(long assignmentId, AttendanceInput input, CancellationToken ct)
    {
        if (!TryEmployee(out var employeeId)) return Forbid();
        if (input.IsMockLocation != false)
            return Problem(statusCode: 400, detail: "Vị trí giả lập không được phép chấm công.");

        var now = DateTimeOffset.FromUnixTimeMilliseconds(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds());
        var vietnamNow = now.ToOffset(TimeSpan.FromHours(7));
        var workDate = DateOnly.FromDateTime(vietnamNow.DateTime);
        var time = TimeOnly.FromDateTime(vietnamNow.DateTime);
        var checkIn = input.CheckType == "IN";
        var latitude = input.Latitude.GetValueOrDefault();
        var longitude = input.Longitude.GetValueOrDefault();
        var qr = input.QrCode?.Trim();

        try
        {
            // Lock the assignment for the read/check/write sequence, including simultaneous IN and OUT requests.
            await using var transaction = await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
            var shift = await db.Database.SqlQuery<AttendanceLocation>($"""
                SELECT s.start_time AS StartTime, s.end_time AS EndTime, s.late_grace_min AS LateGrace,
                       s.early_leave_grace_min AS EarlyGrace, l.id AS LocationId, l.latitude AS Latitude,
                       l.longitude AS Longitude, l.radius_m AS RadiusM, l.qr_secret AS QrSecret
                FROM dbo.shift_assignments AS a WITH (UPDLOCK, HOLDLOCK)
                JOIN dbo.shifts AS s ON s.id = a.shift_id AND s.deleted = 0
                JOIN dbo.work_locations AS l ON l.id = a.work_location_id AND l.deleted = 0
                WHERE a.id = {assignmentId} AND a.employee_id = {employeeId}
                  AND a.work_date = {workDate} AND a.deleted = 0
                """).SingleOrDefaultAsync(ct);
            if (shift is null)
                return Problem(statusCode: 404, detail: "Không tìm thấy ca được phân cho bạn trong ngày hôm nay.");

            var punches = await db.Database.SqlQuery<RecordedPunch>($"""
                SELECT check_type AS CheckType, check_time AS CheckTime
                FROM dbo.attendance_logs
                WHERE shift_assignment_id = {assignmentId} AND employee_id = {employeeId} AND deleted = 0
                """).ToListAsync(ct);

            if (punches.Any(punch => punch.CheckType == input.CheckType))
                return Problem(statusCode: 409, detail: "Bạn đã chấm công thao tác này cho ca đã chọn. Hãy tải lại để xem kết quả.");
            if (!checkIn && !punches.Any(punch => punch.CheckType == "IN" && punch.CheckTime <= now.UtcDateTime))
                return Problem(statusCode: 409, detail: "Bạn cần chấm công vào trước khi chấm công ra.");
            if (checkIn && time >= shift.EndTime)
                return Problem(statusCode: 409, detail: "Ca đã kết thúc. Bạn không thể chấm công vào.");

            var distance = DistanceMeters((double)latitude, (double)longitude, (double)shift.Latitude, (double)shift.Longitude);
            if (distance > shift.RadiusM)
                return Problem(statusCode: 422, detail: $"Bạn đang ngoài vùng chấm công ({distance:F0} m, bán kính {shift.RadiusM} m).");

            if ((RequiresQr || !string.IsNullOrEmpty(qr)) &&
                !IsValidQr(qr, shift.LocationId, shift.QrSecret, now.ToUnixTimeMilliseconds()))
                return Problem(statusCode: 422, detail: "Mã QR không hợp lệ, đã hết hạn hoặc thuộc điểm chấm công khác.");

            var late = (time.ToTimeSpan() - shift.StartTime.ToTimeSpan()).TotalMinutes;
            var early = (shift.EndTime.ToTimeSpan() - time.ToTimeSpan()).TotalMinutes;
            var status = checkIn && late > shift.LateGrace ? "Late"
                : !checkIn && early > shift.EarlyGrace ? "EarlyLeave" : "OnTime";
            var lateMinutes = status == "Late" ? (int)Math.Ceiling(late) : 0;
            var method = string.IsNullOrEmpty(qr) ? "GPS" : "GPS_QR";
            var utc = now.UtcDateTime;

            await db.Database.ExecuteSqlAsync($"""
                INSERT INTO dbo.attendance_logs
                    (employee_id, shift_assignment_id, check_type, check_time, latitude, longitude, method,
                     status, late_minutes, is_mock_location, created_date, created_user, updated_date, updated_user)
                VALUES ({employeeId}, {assignmentId}, {input.CheckType}, {utc},
                        {Coordinate("@latitude", latitude)}, {Coordinate("@longitude", longitude)}, {method},
                        {status}, {lateMinutes}, 0, {utc}, {employeeId}, {utc}, {employeeId})
                """, ct);
            await transaction.CommitAsync(ct);
            return StatusCode(201, new AttendancePunch(status, now, lateMinutes));
        }
        catch (SqlException error) when (error.Number is 1205 or 2601 or 2627)
        {
            return Problem(statusCode: 409, detail: "Dữ liệu chấm công vừa thay đổi. Hãy tải lại và thử lại nếu cần.");
        }
    }

    private bool TryEmployee(out long employeeId) =>
        long.TryParse(User.FindFirst("sub")?.Value, out employeeId) && employeeId > 0;

    private static SqlParameter Coordinate(string name, decimal value) =>
        new(name, SqlDbType.Decimal) { Precision = 9, Scale = 6, Value = Math.Round(value, 6) };

    private static DateTimeOffset AsUtc(DateTime value) => new(value, TimeSpan.Zero);

    private static double DistanceMeters(double lat1, double lon1, double lat2, double lon2)
    {
        const double radians = Math.PI / 180;
        var lat = Math.Sin((lat2 - lat1) * radians / 2);
        var lon = Math.Sin((lon2 - lon1) * radians / 2);
        var a = lat * lat + Math.Cos(lat1 * radians) * Math.Cos(lat2 * radians) * lon * lon;
        return 2 * 6_371_000 * Math.Asin(Math.Sqrt(Math.Clamp(a, 0, 1)));
    }

    // v1.<location ID>.<issued Unix milliseconds>.<lower or upper case hex HMAC-SHA256>.
    // The HMAC takes the first three fields, signed with the 32 bytes of the location's hex secret.
    private static bool IsValidQr(string? code, long locationId, string secret, long nowMs)
    {
        if (code?.Split('.') is not ["v1", var location, var issued, var signature] ||
            location != locationId.ToString(CultureInfo.InvariantCulture) ||
            !long.TryParse(issued, NumberStyles.None, CultureInfo.InvariantCulture, out var issuedMs) ||
            issuedMs > nowMs || nowMs - issuedMs >= 30_000 ||
            signature.Length != 64 || secret.Length != 64)
            return false;

        Span<byte> key = stackalloc byte[32];
        Span<byte> actual = stackalloc byte[32];
        if (Convert.FromHexString(secret, key, out _, out _) != OperationStatus.Done ||
            Convert.FromHexString(signature, actual, out _, out _) != OperationStatus.Done)
            return false;

        var expected = HMACSHA256.HashData(key, Encoding.ASCII.GetBytes($"v1.{location}.{issued}"));
        return CryptographicOperations.FixedTimeEquals(actual, expected);
    }

    private sealed record AttendanceShift(long Id, string ShiftName, TimeOnly StartTime, TimeOnly EndTime,
        string LocationName, string? Address, decimal LocationLatitude, decimal LocationLongitude,
        int LocationRadiusMeters, DateTime? CheckInUtc, string? CheckInStatus, int? LateMinutes,
        DateTime? CheckOutUtc, string? CheckOutStatus);

    private sealed record AttendanceLocation(TimeOnly StartTime, TimeOnly EndTime, int LateGrace, int EarlyGrace,
        long LocationId, decimal Latitude, decimal Longitude, int RadiusM, string QrSecret);

    private sealed record RecordedPunch(string CheckType, DateTime CheckTime);
}

[JsonUnmappedMemberHandling(JsonUnmappedMemberHandling.Disallow)]
public sealed class AttendanceInput
{
    [Required, RegularExpression("^(IN|OUT)$")] public string CheckType { get; init; } = "";
    [Required, Range(typeof(decimal), "-90", "90")] public decimal? Latitude { get; init; }
    [Required, Range(typeof(decimal), "-180", "180")] public decimal? Longitude { get; init; }
    [Required] public bool? IsMockLocation { get; init; }
    [StringLength(120)] public string? QrCode { get; init; }
}

public sealed record AttendanceToday(DateOnly WorkDate, bool RequiresQr, IReadOnlyList<AttendanceShiftStatus> Shifts);

public sealed record AttendanceShiftStatus(long Id, string ShiftName, TimeOnly StartTime, TimeOnly EndTime,
    string LocationName, string? Address, decimal LocationLatitude, decimal LocationLongitude,
    int LocationRadiusMeters, AttendancePunch? CheckIn, AttendancePunch? CheckOut, bool CheckInOpen);

public sealed record AttendancePunch(string Status, DateTimeOffset CheckTime, int LateMinutes);
