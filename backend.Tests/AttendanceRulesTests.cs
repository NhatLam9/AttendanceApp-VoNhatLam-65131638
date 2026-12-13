using System.Security.Cryptography;
using System.Text;
using AttendanceApp.Rules;
using Xunit;

namespace backend.Tests;

public class DistanceMetersTests
{
    [Fact]
    public void SamePoint_IsZero() =>
        Assert.Equal(0, AttendanceRules.DistanceMeters(10.7769, 106.7009, 10.7769, 106.7009), 6);

    [Fact]
    public void OneDegreeOfLatitude_IsAbout111Km()
    {
        var meters = AttendanceRules.DistanceMeters(10, 106, 11, 106);
        Assert.InRange(meters, 111_194, 111_196);
    }

    [Fact]
    public void FiftyMetersNorth_IsAboutFiftyMeters()
    {
        var meters = AttendanceRules.DistanceMeters(10.7769, 106.7009, 10.7769 + 0.00045, 106.7009);
        Assert.InRange(meters, 49, 51);
    }

    [Fact]
    public void IsSymmetric()
    {
        var ab = AttendanceRules.DistanceMeters(10.7769, 106.7009, 21.0285, 105.8542);
        var ba = AttendanceRules.DistanceMeters(21.0285, 105.8542, 10.7769, 106.7009);
        Assert.Equal(ab, ba, 6);
    }

    [Fact]
    public void AntipodalPoints_DoNotProduceNaN()
    {
        var meters = AttendanceRules.DistanceMeters(0, 0, 0, 180);
        Assert.False(double.IsNaN(meters));
        Assert.InRange(meters, 20_000_000, 20_040_000);
    }
}

public class ClassifyPunchTests
{
    private static readonly TimeOnly Start = new(8, 0);
    private static readonly TimeOnly End = new(17, 0);

    [Fact]
    public void CheckInAtStart_IsOnTime() =>
        Assert.Equal(new PunchClassification("OnTime", 0), AttendanceRules.Classify(true, Start, Start, End, 5, 5));

    [Fact]
    public void CheckInEarly_IsOnTime() =>
        Assert.Equal(new PunchClassification("OnTime", 0),
            AttendanceRules.Classify(true, new TimeOnly(7, 30), Start, End, 5, 5));

    [Fact]
    public void CheckInExactlyAtGrace_IsOnTime() =>
        Assert.Equal(new PunchClassification("OnTime", 0),
            AttendanceRules.Classify(true, new TimeOnly(8, 5), Start, End, 5, 5));

    [Fact]
    public void CheckInOneMinuteAfterGrace_IsLateWithTotalMinutesFromStart() =>
        Assert.Equal(new PunchClassification("Late", 6),
            AttendanceRules.Classify(true, new TimeOnly(8, 6), Start, End, 5, 5));

    [Fact]
    public void LateMinutes_AreRoundedUp() =>
        Assert.Equal(new PunchClassification("Late", 6),
            AttendanceRules.Classify(true, new TimeOnly(8, 5, 30), Start, End, 5, 5));

    [Fact]
    public void ZeroGrace_OneSecondLate_IsLateByOneMinute() =>
        Assert.Equal(new PunchClassification("Late", 1),
            AttendanceRules.Classify(true, new TimeOnly(8, 0, 1), Start, End, 0, 0));

    [Fact]
    public void CheckOutAtEnd_IsOnTime() =>
        Assert.Equal(new PunchClassification("OnTime", 0), AttendanceRules.Classify(false, End, Start, End, 5, 5));

    [Fact]
    public void CheckOutAfterEnd_IsOnTime() =>
        Assert.Equal(new PunchClassification("OnTime", 0),
            AttendanceRules.Classify(false, new TimeOnly(17, 30), Start, End, 5, 5));

    [Fact]
    public void CheckOutExactlyAtGrace_IsOnTime() =>
        Assert.Equal(new PunchClassification("OnTime", 0),
            AttendanceRules.Classify(false, new TimeOnly(16, 55), Start, End, 5, 5));

    [Fact]
    public void CheckOutBeyondGrace_IsEarlyLeaveWithZeroLateMinutes() =>
        Assert.Equal(new PunchClassification("EarlyLeave", 0),
            AttendanceRules.Classify(false, new TimeOnly(16, 54), Start, End, 5, 5));

    [Fact]
    public void CheckOutMidShift_IsNeverMarkedLate() =>
        Assert.Equal(new PunchClassification("EarlyLeave", 0),
            AttendanceRules.Classify(false, new TimeOnly(12, 0), Start, End, 5, 5));
}

public class IsValidQrTests
{
    // 32 byte (64 ký tự hex) là khóa bí mật của điểm chấm công.
    private const string Secret = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f";
    private const string OtherSecret = "ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100";
    private const long Location = 7;
    private const long Now = 1_800_000_000_000;

    private static string Sign(string payload, string secret = Secret) =>
        Convert.ToHexString(HMACSHA256.HashData(Convert.FromHexString(secret), Encoding.ASCII.GetBytes(payload)));

    private static string MakeCode(long locationId, long issuedMs, string secret = Secret)
    {
        var payload = $"v1.{locationId}.{issuedMs}";
        return $"{payload}.{Sign(payload, secret)}";
    }

    [Fact]
    public void FreshCode_IsValid() =>
        Assert.True(AttendanceRules.IsValidQr(MakeCode(Location, Now - 1_000), Location, Secret, Now));

    [Fact]
    public void CodeIssuedNow_IsValid() =>
        Assert.True(AttendanceRules.IsValidQr(MakeCode(Location, Now), Location, Secret, Now));

    [Fact]
    public void LowercaseSignature_IsValid()
    {
        var payload = $"v1.{Location}.{Now - 1_000}";
        var code = $"{payload}.{Sign(payload).ToLowerInvariant()}";
        Assert.True(AttendanceRules.IsValidQr(code, Location, Secret, Now));
    }

    [Fact]
    public void CodeAt29_999Ms_IsStillValid() =>
        Assert.True(AttendanceRules.IsValidQr(MakeCode(Location, Now - 29_999), Location, Secret, Now));

    [Fact]
    public void CodeAt30_000Ms_IsExpired() =>
        Assert.False(AttendanceRules.IsValidQr(MakeCode(Location, Now - 30_000), Location, Secret, Now));

    [Fact]
    public void CodeIssuedInTheFuture_IsRejected() =>
        Assert.False(AttendanceRules.IsValidQr(MakeCode(Location, Now + 1), Location, Secret, Now));

    [Fact]
    public void CodeOfAnotherLocation_IsRejected() =>
        Assert.False(AttendanceRules.IsValidQr(MakeCode(8, Now - 1_000), Location, Secret, Now));

    [Fact]
    public void CodeSignedWithAnotherSecret_IsRejected() =>
        Assert.False(AttendanceRules.IsValidQr(MakeCode(Location, Now - 1_000, OtherSecret), Location, Secret, Now));

    [Fact]
    public void TamperedSignature_IsRejected()
    {
        var code = MakeCode(Location, Now - 1_000);
        var last = code[^1] == '0' ? '1' : '0';
        Assert.False(AttendanceRules.IsValidQr(code[..^1] + last, Location, Secret, Now));
    }

    [Fact]
    public void TamperedTimestamp_IsRejected()
    {
        // Giữ chữ ký cũ nhưng dời mốc phát hành để "gia hạn" mã đã hết hạn.
        var expired = MakeCode(Location, Now - 60_000);
        var signature = expired[(expired.LastIndexOf('.') + 1)..];
        Assert.False(AttendanceRules.IsValidQr($"v1.{Location}.{Now - 1_000}.{signature}", Location, Secret, Now));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("v1")]
    [InlineData("v1.7.1800000000000")]
    [InlineData("v2.7.1799999999000.0000000000000000000000000000000000000000000000000000000000000000")]
    [InlineData("v1.7.abc.0000000000000000000000000000000000000000000000000000000000000000")]
    [InlineData("v1.7.-5.0000000000000000000000000000000000000000000000000000000000000000")]
    [InlineData("v1.7.1799999999000.ABCD")]
    [InlineData("v1.7.1799999999000.ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ")]
    [InlineData("v1.7.1799999999000.00.0000000000000000000000000000000000000000000000000000000000000000")]
    public void MalformedCode_IsRejected(string? code) =>
        Assert.False(AttendanceRules.IsValidQr(code, Location, Secret, Now));

    [Theory]
    [InlineData("")]
    [InlineData("0001")]
    [InlineData("ZZ0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")]
    public void InvalidSecret_IsRejected(string secret) =>
        Assert.False(AttendanceRules.IsValidQr(MakeCode(Location, Now - 1_000), Location, secret, Now));
}
