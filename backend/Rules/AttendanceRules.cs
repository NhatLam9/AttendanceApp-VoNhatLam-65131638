using System.Buffers;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace AttendanceApp.Rules;

public readonly record struct PunchClassification(string Status, int LateMinutes);

/// <summary>Quy tắc chấm công thuần (không truy cập CSDL) để dùng chung và kiểm thử.</summary>
public static class AttendanceRules
{
    public static double DistanceMeters(double lat1, double lon1, double lat2, double lon2)
    {
        const double radians = Math.PI / 180;
        var lat = Math.Sin((lat2 - lat1) * radians / 2);
        var lon = Math.Sin((lon2 - lon1) * radians / 2);
        var a = lat * lat + Math.Cos(lat1 * radians) * Math.Cos(lat2 * radians) * lon * lon;
        return 2 * 6_371_000 * Math.Asin(Math.Sqrt(Math.Clamp(a, 0, 1)));
    }

    /// <summary>Phân loại lượt chấm công: vào trễ quá ngưỡng là Late, ra sớm quá ngưỡng là EarlyLeave.</summary>
    public static PunchClassification Classify(bool checkIn, TimeOnly time, TimeOnly shiftStart, TimeOnly shiftEnd,
        int lateGraceMinutes, int earlyLeaveGraceMinutes)
    {
        var late = (time.ToTimeSpan() - shiftStart.ToTimeSpan()).TotalMinutes;
        var early = (shiftEnd.ToTimeSpan() - time.ToTimeSpan()).TotalMinutes;
        var status = checkIn && late > lateGraceMinutes ? "Late"
            : !checkIn && early > earlyLeaveGraceMinutes ? "EarlyLeave" : "OnTime";
        return new PunchClassification(status, status == "Late" ? (int)Math.Ceiling(late) : 0);
    }

    // v1.<location ID>.<issued Unix milliseconds>.<lower or upper case hex HMAC-SHA256>.
    // The HMAC takes the first three fields, signed with the 32 bytes of the location's hex secret.
    public const int QrLifetimeSeconds = 30;

    public static string? CreateQr(long locationId, string? secret, long issuedMs)
    {
        Span<byte> key = stackalloc byte[32];
        if (!TryReadQrKey(secret, key)) return null;

        var payload = FormattableString.Invariant($"v1.{locationId}.{issuedMs}");
        var signature = HMACSHA256.HashData(key, Encoding.ASCII.GetBytes(payload));
        return $"{payload}.{Convert.ToHexString(signature)}";
    }

    private static bool TryReadQrKey(string? secret, Span<byte> key) =>
        secret?.Length == 64 &&
        Convert.FromHexString(secret, key, out _, out _) == OperationStatus.Done;

    public static bool IsValidQr(string? code, long locationId, string secret, long nowMs)
    {
        if (code?.Split('.') is not ["v1", var location, var issued, var signature] ||
            location != locationId.ToString(CultureInfo.InvariantCulture) ||
            !long.TryParse(issued, NumberStyles.None, CultureInfo.InvariantCulture, out var issuedMs) ||
            issuedMs > nowMs || nowMs - issuedMs >= QrLifetimeSeconds * 1_000L ||
            signature.Length != 64)
            return false;

        Span<byte> key = stackalloc byte[32];
        Span<byte> actual = stackalloc byte[32];
        if (!TryReadQrKey(secret, key) ||
            Convert.FromHexString(signature, actual, out _, out _) != OperationStatus.Done)
            return false;

        var expected = HMACSHA256.HashData(key, Encoding.ASCII.GetBytes($"v1.{location}.{issued}"));
        return CryptographicOperations.FixedTimeEquals(actual, expected);
    }
}
